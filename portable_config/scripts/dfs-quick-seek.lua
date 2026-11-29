local mp = require 'mp'
local common = dofile(mp.find_config_file('script-modules/dfs_common.lua'))
local options = {highlight_seconds=40}
require('mp.options').read_options(options, 'dfs_seek')

mp.add_key_binding(nil, 'highlight', function()
    local duration = mp.get_property_number('duration')
    if duration then mp.commandv('seek', math.max(0, duration - options.highlight_seconds), 'absolute+exact') end
end)
mp.add_key_binding(nil, 'reveal', function()
    local path = common.local_file()
    if not path then mp.osd_message('No local file'); return end
    common.windows('reveal', path, function(ok, _, err)
        if not ok then common.notify_failure('Explorer reveal failed', err) end
    end)
end)
mp.add_key_binding(nil, 'copy-path', function()
    local path = common.local_file() or mp.get_property('path')
    if not path then mp.osd_message('No media path'); return end
    local ms = math.floor(mp.get_property_number('time-pos', 0) * 1000 + 0.5)
    local stamp = string.format('%02d:%02d:%02d.%03d',
        math.floor(ms / 3600000), math.floor(ms / 60000) % 60, math.floor(ms / 1000) % 60, ms % 1000)
    common.windows('text', path .. ' @ ' .. stamp, function(ok, _, err)
        if ok then mp.osd_message('Path and time copied') else common.notify_failure('Path clipboard failed', err) end
    end)
end)

-- Let mpv's built-in drag handling consume drags; uosc owns its clickable surfaces.
local pending
mp.add_key_binding(nil, 'video-click', function()
    if pending then pending:kill() end
    local delay = mp.get_property_number('options/input-doubleclick-time', 250) / 1000
    pending = mp.add_timeout(delay, function()
        mp.commandv('script-binding', 'dfs_feedback/toggle-pause')
        pending = nil
    end)
end)
mp.add_key_binding(nil, 'video-double-click', function()
    if pending then pending:kill(); pending = nil end
    mp.commandv('cycle', 'fullscreen')
end)
