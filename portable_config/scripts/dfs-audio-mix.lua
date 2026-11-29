local mp = require 'mp'
local utils = require 'mp.utils'
local common = dofile(mp.find_config_file('script-modules/dfs_common.lua'))
local options = {automix=true, normalize=true, max_channels=2,
    recorder_titles='game,game audio,mic,microphone,discord,system,system sounds,desktop audio,all pc audio'}
require('mp.options').read_options(options, 'dfs_audio')
local tracks, active, loaded, last_aid = {}, nil, false, nil
local revision, user_selected = 0, false
local labels = {}
for label in options.recorder_titles:gmatch('[^,]+') do
    labels[label:lower():match('^%s*(.-)%s*$')] = true
end

local function audio_tracks()
    local result = {}
    for _, track in ipairs(mp.get_property_native('track-list', {})) do
        if track.type == 'audio' then result[#result+1] = track end
    end
    return result
end

local function safe_to_mix(metadata)
    local extension = (mp.get_property('path', ''):match('%.(%w+)$') or ''):lower()
    if extension ~= 'mp4' and extension ~= 'mov' and extension ~= 'mkv' then return false end
    local language, known_recorder = nil, false
    for _, track in ipairs(tracks) do
        local stream = metadata[track['ff-index']]
        if not stream then return false end
        local flags, tags = stream.disposition or {}, stream.tags or {}
        local channels = track['demux-channel-count']
        if track.external or not channels or channels < 1 or channels > options.max_channels then return false end
        local lang = (track.lang or ''):lower()
        if lang ~= '' and lang ~= 'und' and lang ~= 'zxx' then
            if language and language ~= lang then return false end
            language = lang
        end
        local title = (track.title ~= '' and track.title or tags.title or tags.name or tags.handler_name or '')
            :lower():match('^%s*(.-)%s*$')
        if title == 'soundhandler' or title == 'soundhandle' then title = '' end
        if labels[title] then known_recorder = true end
        if flags.visual_impaired == 1 or flags.comment == 1 or flags.hearing_impaired == 1
            or title:find('commentary', 1, true) or title:find('description', 1, true) then return false end
        if title ~= '' and title ~= 'untitled' and not title:match('^track%s+%d+$') and not labels[title] then
            return false
        end
    end
    -- Untitled MKV tracks are also common in films. Require a recorder label there.
    return known_recorder or (extension ~= 'mkv' and not language)
end

local function current_ids()
    if active then return active end
    local aid = mp.get_property_number('aid')
    return aid and {aid} or {}
end

local function refresh()
    local ids = current_ids()
    mp.set_property_native('user-data/dfreel/audio', {ids=ids, normalize=options.normalize})
    common.button('dfs-audio', {icon='graphic_eq', badge=#ids > 1 and ('×' .. #ids) or tostring(ids[1] or ''),
        hide=#tracks < 2, active=#ids > 1, tooltip='Capture audio mixer', command=common.binding('menu')})
end

local function select_ids(ids)
    if #ids == 0 then return false end
    if #ids == 1 then
        if active then mp.set_property('lavfi-complex', '') end
        active = nil
        mp.set_property_number('aid', ids[1])
    else
        local filters, inputs = {}, {}
        for index, id in ipairs(ids) do
            inputs[index] = '[a' .. index .. ']'
            filters[index] = '[aid' .. id .. ']aresample=48000:async=1:first_pts=0,'
                .. 'aformat=channel_layouts=stereo' .. inputs[index]
        end
        filters[#filters+1] = table.concat(inputs) .. 'amix=inputs=' .. #ids
            .. ':duration=longest:dropout_transition=0:normalize=' .. (options.normalize and '1' or '0') .. '[ao]'
        local old = active
        if not old then last_aid = mp.get_property_number('aid') end
        local ok, err = mp.set_property('lavfi-complex', table.concat(filters, ';'))
        if not ok then common.notify_failure('Audio mixer failed', err); return false end
        active = ids
    end
    refresh()
    return true
end

local function all_ids()
    local ids = {}
    for _, track in ipairs(tracks) do ids[#ids+1] = track.id end
    return ids
end

local function label(track)
    local title = track.title and track.title ~= '' and track.title or ('Track ' .. track.id)
    return title .. (track.lang and track.lang ~= 'und' and (' · ' .. track.lang) or '')
end

local function choose_all()
    user_selected = true
    if #tracks > 1 and select_ids(all_ids()) then mp.osd_message('Audio · Mix all') end
end

local function solo(id, announce)
    user_selected = true
    for _, t in ipairs(tracks) do
        if t.id == id and select_ids({id}) and announce then mp.osd_message('Audio · ' .. label(t)) end
    end
end

local function message(action, id)
    return {'script-message-to', mp.get_script_name(), action, tostring(id or '')}
end

local function menu(update)
    local items = {}
    local ids = {}
    for _, id in ipairs(current_ids()) do ids[id] = true end
    if #tracks > 1 then
        items[#items+1] = {title='Mix all tracks', active=active and #active == #tracks, value=message('all')}
    end
    local subset = {}
    for _, track in ipairs(tracks) do
        items[#items+1] = {title='Solo · ' .. label(track), active=not active and ids[track.id],
            value=message('solo', track.id)}
        subset[#subset+1] = {title=label(track), active=ids[track.id], keep_open=true,
            icon=ids[track.id] and 'check_box' or 'check_box_outline_blank', value=message('toggle', track.id)}
    end
    if #subset > 1 then items[#items+1] = {title='Choose tracks to mix', items=subset} end
    if #items == 0 then items[1] = {title='No audio tracks', selectable=false} end
    common.menu({type='dfs-audio', title='Capture audio mixer', items=items}, update)
end

local function toggle(id)
    user_selected = true
    local enabled = {}
    for _, entry in ipairs(current_ids()) do enabled[entry] = true end
    enabled[id] = not enabled[id]
    local ids = {}
    for _, entry in ipairs(all_ids()) do
        if enabled[entry] then ids[#ids+1] = entry end
    end
    if #ids == 0 then mp.osd_message('Keep at least one track active'); return end
    if select_ids(ids) then menu(true) end
end

mp.register_event('file-loaded', function()
    loaded = true
    tracks = audio_tracks()
    refresh()
    local path = common.local_file()
    if not options.automix or #tracks < 2 or not path then return end
    local request = revision
    common.run({common.tool('ffprobe.exe'), '-v', 'error', '-select_streams', 'a', '-show_streams',
        '-of', 'json', path}, function(ok, output)
        if not ok or request ~= revision or user_selected or path ~= common.local_file() then return end
        local info = utils.parse_json(output)
        local metadata = {}
        for _, stream in ipairs(info and info.streams or {}) do metadata[stream.index] = stream end
        if #tracks > 1 and safe_to_mix(metadata) then select_ids(all_ids()) end
    end)
end)
local function reset()
    revision = revision + 1
    loaded, tracks = false, {}
    if active then mp.set_property('lavfi-complex', '') end
    if active or user_selected then mp.set_property('aid', 'auto') end
    active, last_aid, user_selected = nil, nil, false
    refresh()
end
mp.register_event('end-file', reset)
mp.add_hook('on_load', 50, function() if loaded or active then reset() end end)
mp.observe_property('track-list', 'native', function()
    if loaded then
        tracks = audio_tracks()
        if active then
            local existing, remaining = {}, {}
            for _, id in ipairs(all_ids()) do existing[id] = true end
            for _, id in ipairs(active) do
                if existing[id] then remaining[#remaining+1] = id end
            end
            if #remaining > 0 and #remaining < #active then
                select_ids(remaining)
            elseif #remaining == 0 then
                mp.set_property('lavfi-complex', '')
                mp.set_property('aid', last_aid and existing[last_aid] and tostring(last_aid) or 'auto')
                active = nil
            end
        end
        refresh()
    end
end)
mp.observe_property('aid', 'native', refresh)
mp.add_key_binding(nil, 'menu', function() menu(false) end)
mp.add_key_binding(nil, 'cycle', function()
    if #tracks < 2 then mp.osd_message('No alternate audio tracks'); return end
    if active then solo(tracks[1].id, true); return end
    local aid = mp.get_property_number('aid')
    for i, track in ipairs(tracks) do
        if track.id == aid and tracks[i+1] then solo(tracks[i+1].id, true); return end
    end
    choose_all()
end)
mp.register_script_message('all', choose_all)
mp.register_script_message('solo', function(id) solo(tonumber(id), true) end)
mp.register_script_message('toggle', function(id) if tonumber(id) then toggle(tonumber(id)) end end)
refresh()
