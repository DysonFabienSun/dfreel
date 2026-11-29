local mp = require 'mp'
local common = dofile(mp.find_config_file('script-modules/dfs_common.lua'))
local color = dofile(mp.find_config_file('script-modules/dfs_color.lua'))

local options = {mode='native', input_range='automatic', nvidia_override=true}
require('mp.options').read_options(options, 'dfs_hdr')
local modes = {'native', 'bt2390', 'hable'}
local mode_titles = {native='Native HDR', bt2390='SDR preview · BT.2390', hable='SDR preview · Hable'}
local ranges = {'automatic', 'metadata', 'limited', 'full'}
local range_titles = {automatic='Auto · NVIDIA', metadata='File metadata', limited='Limited', full='Full'}
local mode = mode_titles[options.mode] and options.mode or 'native'
local input_range = range_titles[options.input_range] and options.input_range or 'automatic'
local hdr, range, applied, loaded = false, 'metadata', 'metadata', false

local function apply_mode()
    local native = mode == 'native'
    mp.set_property('target-trc', native and 'auto' or 'bt.1886')
    mp.set_property('target-prim', native and 'auto' or 'bt.709')
    mp.set_property('target-colorspace-hint', native and 'yes' or 'no')
    mp.set_property('tone-mapping', mode == 'hable' and 'hable' or 'bt.2390')
end

local function refresh()
    local params = loaded and mp.get_property_native('video-dec-params') or {}
    hdr = params and (params.gamma == 'pq' or params.gamma == 'hlg') or false
    local manual = input_range == 'limited' or input_range == 'full'
    range = loaded and (hdr or manual)
        and color.range(input_range, mp.get_property('path'), options.nvidia_override) or 'metadata'
    if applied ~= range then
        if applied ~= 'metadata' then mp.commandv('vf', 'remove', '@dfs_range') end
        if range ~= 'metadata' then mp.commandv('vf', 'add', '@dfs_range:format=colorlevels=' .. range) end
        applied = range
    end
    mp.set_property_native('user-data/dfreel/color', {
        mapping=mode == 'hable' and 'hable' or 'bt2390',
        input_range=input_range, nvidia=options.nvidia_override,
    })
    common.button('dfs-hdr', {
        icon='hdr_on', badge=mode == 'native' and 'HDR' or 'SDR', active=mode ~= 'native',
        hide=not hdr and range == 'metadata', tooltip=mode_titles[mode], command=common.binding('menu'),
    })
end

local function choose(selected)
    mode = selected
    apply_mode()
    refresh()
    mp.osd_message(mode_titles[mode])
end

local function menu()
    local items, range_items = {}, {}
    for _, entry in ipairs(modes) do
        items[#items+1] = {title=mode_titles[entry], active=entry == mode,
            value={'script-message-to', mp.get_script_name(), 'mode', entry}}
    end
    for _, entry in ipairs(ranges) do
        range_items[#range_items+1] = {title=range_titles[entry], active=entry == input_range,
            value={'script-message-to', mp.get_script_name(), 'range', entry}}
    end
    items[#items+1] = {title='Input range', hint=range_titles[input_range], items=range_items}
    common.menu({type='dfs-hdr', title='HDR and input range', items=items})
end

local function frame(copy)
    if not mp.get_property_native('video-out-params') then
        mp.osd_message('No video frame'); return
    end
    local path = common.scratch('png')
    -- gpu-next renders the current frame to sRGB in video mode with screenshot-tag-colorspace=no.
    mp.command_native_async({'screenshot-to-file', path, 'video'}, function(saved, _, error)
        if not saved then common.notify_failure('Screenshot failed', error); return end
        common.windows(copy and 'image' or 'save-frame', path, function(ok, output, err)
            if ok then
                mp.osd_message(copy and 'Frame copied' or ('Frame saved · ' .. output:gsub('%s+$', '')), 4)
            else
                common.notify_failure('Frame retained at ' .. path, err)
            end
        end)
    end)
end

mp.add_key_binding(nil, 'cycle', function()
    for i, entry in ipairs(modes) do
        if entry == mode then choose(modes[i % #modes + 1]); return end
    end
end)
mp.add_key_binding(nil, 'menu', menu)
mp.add_key_binding(nil, 'save-frame', function() frame(false) end)
mp.add_key_binding(nil, 'copy-frame', function() frame(true) end)
mp.register_script_message('mode', function(value) if mode_titles[value] then choose(value) end end)
mp.register_script_message('range', function(value)
    if range_titles[value] then input_range = value; refresh(); mp.osd_message(range_titles[value]) end
end)
mp.register_event('file-loaded', function() loaded = true; refresh() end)
mp.register_event('end-file', function() loaded = false; refresh() end)
mp.observe_property('video-dec-params', 'native', refresh)
apply_mode()
refresh()
