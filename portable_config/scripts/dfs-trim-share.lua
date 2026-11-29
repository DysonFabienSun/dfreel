local mp = require 'mp'
local utils = require 'mp.utils'
local common = dofile(mp.find_config_file('script-modules/dfs_common.lua'))
local color = dofile(mp.find_config_file('script-modules/dfs_color.lua'))
local options = {output_dir='', clipboard=true, nvenc_cq=19, web_max_mib=10}
require('mp.options').read_options(options, 'dfs_share')
local mark_in, mark_out, looping, chapters, job

local function valid_range()
    return mark_in and mark_out and mark_in < mark_out
end

local function time_label(time)
    if not time then return 'unset' end
    return string.format('%02d:%06.3f', math.floor(time / 60), time % 60)
end

local function update_marks()
    local items = {}
    for _, chapter in ipairs(chapters or {}) do items[#items+1] = chapter end
    if not looping then
        if mark_in then items[#items+1] = {time=mark_in, title='Trim In'} end
        if mark_out then items[#items+1] = {time=mark_out, title='Trim Out'} end
        table.sort(items, function(a, b) return a.time < b.time end)
    end
    mp.set_property_native('chapter-list', items)
    mp.set_property('ab-loop-a', looping and tostring(mark_in) or 'no')
    mp.set_property('ab-loop-b', looping and tostring(mark_out) or 'no')
end

local function mark(which)
    local time = mp.get_property_number('time-pos')
    if not time or not common.local_file() then mp.osd_message('Open a local file to mark a range'); return end
    if not (mark_in or mark_out) then chapters = mp.get_property_native('chapter-list', {}) end
    if which == 'In' then mark_in = time else mark_out = time end
    looping = looping and valid_range()
    update_marks()
    mp.commandv('script-message-to', 'dfs_feedback', 'mark', 'mark-' .. which:lower())
end

mp.add_key_binding(nil, 'mark-in', function() mark('In') end)
mp.add_key_binding(nil, 'mark-out', function() mark('Out') end)
mp.add_key_binding(nil, 'clear', function()
    if not (mark_in or mark_out) then return end
    mark_in, mark_out, looping = nil, nil, false
    update_marks()
    chapters = nil
    mp.osd_message('Range cleared')
end)
mp.add_key_binding(nil, 'loop', function()
    if not valid_range() then mp.osd_message('Set In before Out to loop'); return end
    looping = not looping
    update_marks()
    local time = mp.get_property_number('time-pos', 0)
    if looping and (time < mark_in or time >= mark_out) then
        mp.commandv('seek', mark_in, 'absolute+exact')
    end
    mp.osd_message(looping and 'Range loop on' or 'Range loop off')
end)
mp.register_event('end-file', function()
    if looping then
        mp.set_property('ab-loop-a', 'no')
        mp.set_property('ab-loop-b', 'no')
    end
    mark_in, mark_out, looping, chapters = nil, nil, false, nil
end)

local function button()
    common.button('dfs-share', {icon='content_cut', hide=not common.local_file(),
        tooltip='Trim and share', command=common.binding('menu')})
end
mp.register_event('file-loaded', button)
mp.observe_property('idle-active', 'bool', function(_, idle)
    if idle then common.button('dfs-share', {icon='content_cut', hide=true}) end
end)
button()

local function append(target, values)
    for _, value in ipairs(values) do target[#target+1] = tostring(value) end
end

local function fraction(text)
    local a, b = (text or ''):match('^(%d+)[/:](%d+)$')
    if a and tonumber(b) > 0 then return tonumber(a) / tonumber(b) end
    return 0
end

local function web_filters(video)
    local native_width, native_height = video.width, video.height
    local sar = fraction(video.sample_aspect_ratio)
    local width, height = native_width * (sar > 0 and sar or 1), native_height
    for _, data in ipairs(video.side_data_list or {}) do
        if data.rotation and math.abs(tonumber(data.rotation)) % 180 == 90 then
            width, height = height, width
            native_width, native_height = native_height, native_width
            break
        end
    end
    local landscape = width >= height
    local factor = math.min(1, native_width/width, native_height/height,
        (landscape and 1920 or 1080)/width, (landscape and 1080 or 1920)/height)
    local rate = fraction(video.r_frame_rate)
    if rate == 0 then rate = fraction(video.avg_frame_rate) end
    local fps = rate > 60 and (math.abs(rate-120000/1001) < 0.001 and '60000/1001' or '60')
    local filter = string.format('scale=%d:%d:flags=lanczos,setsar=1,',
        math.max(2, math.floor(width*factor/2)*2), math.max(2, math.floor(height*factor/2)*2))
    return filter .. (fps and ('fps=' .. fps .. ',') or ''), rate > 0 and rate <= 30 and 8 or 12
end

local function probe(path, callback)
    common.run({common.tool('ffprobe.exe'), '-v', 'error', '-show_streams', '-show_format', '-of', 'json', path},
        function(ok, output, err)
            local data = ok and utils.parse_json(output)
            callback(data, err or 'Invalid ffprobe response')
        end)
end

local function remove_scratch(path)
    if path and utils.file_info(path) and not os.remove(path) then
        common.windows('delete', path, function(ok, _, err)
            if not ok then mp.msg.warn('Could not remove ' .. path .. ': ' .. tostring(err)) end
        end)
    end
end

local function failure(state, label, detail)
    if state.timer then state.timer:kill() end
    remove_scratch(state.progress)
    remove_scratch(state.partial)
    job = nil
    common.notify_failure(label, detail)
end

local function finish(state)
    if state.timer then state.timer:kill() end
    remove_scratch(state.progress)
    common.windows('publish', state.partial, function(moved, _, err)
        if not moved then failure(state, 'Could not publish export', err); return end
        job = nil
        mp.osd_message('Saved · ' .. state.destination, 5)
        if options.clipboard then
            common.windows('file', state.destination, function(ok, _, detail)
                if ok then
                    mp.osd_message('Copied to clipboard · ' .. state.destination, 5)
                else
                    common.notify_failure('Export saved. File clipboard failed', detail)
                end
            end)
        end
    end, state.destination)
end

local function validate(state, had_audio, hdr, expected_duration)
    probe(state.partial, function(info, err)
        local video, audio = nil, 0
        for _, stream in ipairs(info and info.streams or {}) do
            if stream.codec_type == 'video' and (stream.disposition or {}).attached_pic ~= 1 then
                video = video or stream
            elseif stream.codec_type == 'audio' then
                if state.kind ~= 'copy' and (stream.codec_name ~= 'aac' or stream.channels ~= 2) then
                    failure(state, 'Export validation failed', 'Expected stereo AAC'); return
                end
                audio = audio + 1
            end
        end
        local size = info and tonumber((info.format or {}).size)
        if not video or not size or size <= 0 then failure(state, 'Export validation failed', err); return end
        if state.kind ~= 'copy' then
            local duration = tonumber(info.format.duration)
            if video.codec_name ~= 'h264' or audio ~= (had_audio and 1 or 0)
                or not duration or math.abs(duration - expected_duration) > 0.25
                or (hdr and (video.color_transfer ~= 'bt709' or video.color_primaries ~= 'bt709'
                    or video.color_space ~= 'bt709' or video.color_range ~= 'tv')) then
                failure(state, 'Export validation failed', 'Unexpected video, color, audio or duration'); return
            end
        end
        if state.kind == 'web' and options.web_max_mib > 0 and size > options.web_max_mib * 1048576 then
            failure(state, 'Web export exceeds the size limit', 'Shorten the range or raise web_max_mib'); return
        end
        local source = utils.file_info(state.source)
        if not source or source.size ~= state.source_info.size or source.mtime ~= state.source_info.mtime then
            failure(state, 'Source changed during export', state.source); return
        end
        finish(state)
    end)
end

local function encode(state, info)
    local video, sounds = nil, {}
    for _, stream in ipairs(info.streams or {}) do
        if stream.codec_type == 'video' and (stream.disposition or {}).attached_pic ~= 1 then
            video = video or stream
        elseif stream.codec_type == 'audio' and state.audio[stream.index] then
            sounds[#sounds+1] = stream
        end
    end
    local duration = tonumber((info.format or {}).duration) or state.duration
    local start, ending = state.first or 0, state.last or duration
    if not video or not ending or ending <= start or ending > duration + 0.15 then
        failure(state, 'Invalid export source or range', 'Expected local video and In before Out'); return
    end
    local length = ending - start
    local args = {common.tool('ffmpeg.exe'), '-hide_banner', '-loglevel', 'error', '-nostdin', '-y'}
    local hdr = video.color_transfer == 'smpte2084' or video.color_transfer == 'arib-std-b67'
    local encoders
    if state.kind == 'copy' then
        append(args, {'-ss', start, '-i', state.source, '-map', '0', '-map_chapters', '-1',
            '-c', 'copy', '-avoid_negative_ts', 'make_zero'})
        encoders = {{}}
    else
        local seeking = start > 0
        if seeking then append(args, {'-copyts', '-start_at_zero', '-ss', start, '-accurate_seek'}) end
        local mapping = state.color.mapping or 'bt2390'
        local range = color.range(state.color.input_range or 'automatic', state.source, state.color.nvidia ~= false)
        if hdr then append(args, color.device(mapping)) end
        append(args, {'-i', state.source, '-map_chapters', '-1'})
        local filters, inputs = {}, {}
        local origin = tonumber(info.format.start_time) or 0
        for index, stream in ipairs(sounds) do
            inputs[index] = '[a' .. index .. ']'
            local offset = (tonumber(stream.start_time) or origin) - origin
            local pts = seeking and ('PTS-' .. start .. '/TB') or ('PTS-STARTPTS+(' .. offset .. ')/TB')
            filters[#filters+1] = string.format('[0:%d]asetpts=%s,aresample=48000:async=1:first_pts=0,aformat=channel_layouts=stereo%s',
                stream.index, pts, inputs[index])
        end
        if #sounds > 0 then
            filters[#filters+1] = table.concat(inputs) .. 'amix=inputs=' .. #sounds
                .. ':duration=longest:dropout_transition=0:normalize=' .. (state.normalize and '1' or '0')
                .. ',apad,atrim=end=' .. length .. ',asetpts=PTS-STARTPTS[mixed]'
        end
        local scale, bitrate = '', 0
        if state.kind == 'web' then
            scale, bitrate = web_filters(video)
            if options.web_max_mib > 0 then
                bitrate = math.min(bitrate, options.web_max_mib * 1048576 * 8 / length / 1000000 * 0.90 - 0.192)
                if bitrate < 0.15 then
                    failure(state, 'Range too long for web export', 'Shorten the range or raise web_max_mib'); return
                end
            end
        end
        local reencode = state.kind == 'web' or state.first or video.codec_name ~= 'h264' or hdr
        if reencode then
            local treatment = hdr and (color.sdr_filter(mapping, range) .. ',') or ''
            filters[#filters+1] = '[0:' .. video.index .. ']' .. (seeking and '' or 'setpts=PTS-STARTPTS,')
                .. 'trim=start=' .. start .. ':end=' .. ending .. ',setpts=PTS-STARTPTS,' .. treatment .. scale
                .. 'pad=ceil(iw/2)*2:ceil(ih/2)*2,format=yuv420p[video]'
        end
        if #filters > 0 then append(args, {'-filter_complex', table.concat(filters, ';')}) end
        append(args, {'-map', reencode and '[video]' or ('0:' .. video.index)})
        if #sounds > 0 then append(args, {'-map', '[mixed]', '-c:a', 'aac', '-b:a', '192k'}) end
        if hdr then
            append(args, {'-color_primaries','bt709','-color_trc','bt709','-colorspace','bt709','-color_range','tv'})
        end
        append(args, {'-fps_mode', 'passthrough', '-movflags', '+faststart'})
        local nvenc = {'-c:v', 'h264_nvenc', '-preset', 'p5', '-rc', 'vbr'}
        local x264 = {'-c:v', 'libx264', '-preset', 'medium'}
        if state.kind == 'web' then
            local target = string.format('%.3fM', bitrate)
            local rate = {'-profile:v', 'high', '-b:v', target,
                '-maxrate', string.format('%.3fM', bitrate * 1.5), '-bufsize', string.format('%.3fM', bitrate * 2)}
            append(nvenc, rate); append(x264, rate)
        else
            append(nvenc, {'-cq', options.nvenc_cq, '-b:v', '0'})
            append(x264, {'-crf', '18'})
        end
        encoders = reencode and {nvenc, x264} or {{'-c:v', 'copy'}}
    end
    state.progress = common.scratch('txt')
    local last_percent
    state.timer = mp.add_periodic_timer(1, function()
        local file = io.open(state.progress, 'rb')
        if not file then return end
        local us
        for line in file:lines() do
            local value = line:match('^out_time_us=(%d+)')
            if value then us = tonumber(value) end
        end
        file:close()
        if us then
            local percent = math.min(99, math.floor(us / (length * 10000)))
            if percent ~= last_percent then mp.osd_message('Exporting · ' .. percent .. '%'); last_percent = percent end
        end
    end)
    local function attempt(index)
        local command = {}
        append(command, args)
        append(command, encoders[index])
        append(command, {'-t', length, '-progress', state.progress, state.partial})
        common.run(command, function(ok, _, err)
            if ok then
                validate(state, #sounds > 0, hdr, length)
            elseif encoders[index+1] then
                mp.msg.warn('NVENC export failed, retrying with x264: ' .. tostring(err))
                mp.osd_message('Retrying export with x264')
                attempt(index+1)
            else
                failure(state, 'Export failed', err)
            end
        end)
    end
    mp.osd_message('Export started')
    attempt(1)
end

local function start_export(kind)
    if job then mp.osd_message('An export is already running'); return end
    local source = common.local_file()
    if not source then mp.osd_message('Open a local video to export'); return end
    if (mark_in or mark_out) and not valid_range() then mp.osd_message('Set In before Out to export'); return end
    if kind == 'copy' and not valid_range() then mp.osd_message('Set In and Out for a fast cut'); return end
    local selection = mp.get_property_native('user-data/dfreel/audio', {})
    local ids, audio = {}, {}
    for _, id in ipairs(selection.ids or {}) do ids[id] = true end
    for _, track in ipairs(mp.get_property_native('track-list', {})) do
        if track.type == 'audio' and not track.external and track['ff-index']
            and (ids[track.id] or (not next(ids) and track.selected)) then
            audio[track['ff-index']] = true
        end
    end
    local state = {kind=kind, source=source, source_info=utils.file_info(source),
        first=mark_in, last=mark_out, duration=mp.get_property_number('duration'),
        color=mp.get_property_native('user-data/dfreel/color', {}), audio=audio,
        normalize=selection.normalize ~= false}
    job = state
    local output = options.output_dir ~= '' and mp.command_native({'expand-path', options.output_dir}) or ''
    common.windows('videos', output, function(ok, stdout, err)
        if not ok then failure(state, 'Share folder unavailable', err); return end
        local dir = stdout:gsub('%s+$', '')
        local _, leaf = utils.split_path(source)
        local stem, extension = leaf:match('^(.*)%.([%w]+)$')
        stem = stem or leaf
        if #stem > 180 then
            local boundary = 181
            while stem:byte(boundary) >= 128 and stem:byte(boundary) < 192 do boundary = boundary - 1 end
            stem = stem:sub(1, boundary - 1)
        end
        extension = kind ~= 'copy' and 'mp4' or (extension or 'mkv'):lower()
        local name = stem .. '-' .. kind .. '-' .. common.unique()
        state.destination = utils.join_path(dir, name .. '.' .. extension)
        state.partial = utils.join_path(dir, name .. '.partial.' .. extension)
        probe(source, function(info, detail)
            if info then encode(state, info) else failure(state, 'Could not inspect source', detail) end
        end)
    end)
end

mp.add_key_binding(nil, 'menu', function()
    common.menu({type='dfs-share', title='Trim and share',
        hint=(mark_in or mark_out) and (time_label(mark_in) .. ' – ' .. time_label(mark_out)) or 'Whole clip',
        items={
            {title='Native resolution · MP4', value=common.binding('export-native')},
            {title='Web · 1080p MP4', value=common.binding('export-web')},
            {title='Lossless fast cut', hint='Keyframe cut', value=common.binding('export-copy')},
            {title=looping and 'Stop looping' or 'Loop the marked range', value=common.binding('loop')},
            {title='Clear range', value=common.binding('clear')},
        }})
end)
for _, kind in ipairs({'native', 'web', 'copy'}) do
    mp.add_key_binding(nil, 'export-' .. kind, function() start_export(kind) end)
end
