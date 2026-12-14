local mp = require 'mp'
local M = {}

function M.init(options, draw)
    local short, timer, target, deadline, bounds, hovered
    local section = 'dfs-countdown'

    local function policy()
        local hold = not options.autoplay or short
        mp.set_property('keep-open', hold and 'always' or 'yes')
    end

    local function cancel()
        if not timer then return end
        timer:kill()
        timer = nil
        mp.remove_key_binding('countdown-stay')
        mp.remove_key_binding('countdown-next')
        mp.disable_key_bindings(section)
        bounds, hovered = nil, nil
        draw()
    end

    local function next_entry()
        local pos = mp.get_property_number('playlist-pos', -1)
        if pos < 0 or pos + 1 >= mp.get_property_number('playlist-count', 0) then return end
        return mp.get_property_native('playlist/' .. (pos + 1))
    end

    local function advance()
        if not timer then return end
        local entry = next_entry()
        cancel()
        if entry and entry.id == target.id and mp.get_property_bool('eof-reached') then
            mp.commandv('playlist-next', 'weak')
            mp.set_property_bool('pause', false)
        end
    end

    local function hit_test()
        if not bounds then return end
        local x, y = mp.get_mouse_pos()
        if x >= bounds.x and x <= bounds.right and y >= bounds.y and y <= bounds.bottom then
            return x < (bounds.x + bounds.right)/2 and 'stay' or 'next'
        end
    end

    -- Leave uosc's timeline and the drawer's mouse bindings alone outside the buttons.
    local function update_hover()
        local button = hit_test()
        if button == hovered then return end
        hovered = button
        if button then mp.enable_key_bindings(section) else mp.disable_key_bindings(section) end
    end

    local function tick()
        local left = deadline - mp.get_time()
        if left <= 0 then return advance() end
        bounds = draw(target, left, hovered)
        update_hover()
    end

    -- Moving onto the seek preview counts as interaction. A parked pointer does not.
    local style = {timeline_size = 30, scale = 1, scale_fullscreen = 1.3}
    require('mp.options').read_options(style, 'uosc')
    mp.observe_property('mouse-pos', 'native', function(_, pos)
        if not timer then return end
        if pos and pos.hover and not mp.get_property_bool('user-data/dfreel/playlist-open') then
            local _, h = mp.get_osd_size()
            local full = mp.get_property_bool('fullscreen') or mp.get_property_bool('window-maximized')
            local scale = full and style.scale_fullscreen or style.scale
            local height = style.timeline_size * scale * mp.get_property_number('display-hidpi-scale', 1)
            if h > 0 and pos.y >= h - height then return cancel() end
        end
        update_hover()
    end)
    mp.set_key_bindings({
        {'MBTN_LEFT', function()
            local button = hit_test()
            if button == 'stay' then cancel() elseif button == 'next' then advance() end
        end},
        {'MBTN_LEFT_DBL', function() end},
    }, section, 'force')

    function M.toggle()
        options.autoplay = not options.autoplay
        cancel()
        policy()
    end

    function M.handle_text(key)
        if not timer then return false end
        if key == ' ' then cancel(); return true end
        if key == ']' then advance(); return true end
        return false
    end

    mp.register_event('file-loaded', function()
        local duration = mp.get_property_number('duration', 0)
        local video = mp.get_property_native('current-tracks/video')
        short = duration > 0 and duration < options.short_video_seconds
            and options.grace_seconds > 0 and video and not video.image and not video.albumart
        policy()
    end)
    mp.register_event('end-file', function()
        cancel()
        short = false
        policy()
    end)
    mp.register_event('seek', cancel)
    mp.observe_property('playlist', 'native', function()
        if timer and (next_entry() or {}).id ~= target.id then cancel() end
    end)
    mp.observe_property('eof-reached', 'bool', function(_, eof)
        if not eof then return cancel() end
        if not short or not options.autoplay or timer then return end
        target = next_entry()
        if not target then return end
        deadline = mp.get_time() + options.grace_seconds
        timer = mp.add_periodic_timer(0.05, tick)
        mp.add_forced_key_binding('SPACE', 'countdown-stay', cancel)
        mp.add_forced_key_binding(']', 'countdown-next', advance)
        tick()
    end)
end

return M
