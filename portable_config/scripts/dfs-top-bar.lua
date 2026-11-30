local mp = require 'mp'

local pending = false

mp.register_event('file-loaded', function()
    pending = true
end)

mp.register_event('playback-restart', function()
    if not pending then return end
    pending = false

    for _, track in ipairs(mp.get_property_native('track-list', {})) do
        if track.type == 'video' and not track.image and not track.albumart then
            mp.commandv('script-message-to', 'uosc', 'flash-elements', 'top_bar')
            return
        end
    end
end)

mp.register_event('end-file', function()
    pending = false
end)
