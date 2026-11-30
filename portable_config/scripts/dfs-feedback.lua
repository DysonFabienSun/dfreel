local mp = require 'mp'
local common = dofile(mp.find_config_file('script-modules/dfs_common.lua'))

-- Match DFSorter's fullscreen badge in logical pixels.
local hold, short_fade = 0.330, 0.150
local overlay = mp.create_osd_overlay('ass-events')
overlay.z = 1000
local active, readout, started
local paint, clear

local disc = 'm 54 0 b 84 0 108 24 108 54 108 84 84 108 54 108 24 108 0 84 0 54 0 24 24 0 54 0'
local speaker = 'm 3 8 l 6 8 11 4 11 20 6 16 3 16 3 8'
local glyphs = {
    play = 'm 5 4 l 20 12 5 20 5 4',
    pause = 'm 5 4 l 9 4 9 20 5 20 5 4 m 15 4 l 19 4 19 20 15 20 15 4',
    rewind = 'm 11 5 l 2 12 11 19 11 5 m 21 5 l 12 12 21 19 21 5',
    forward = 'm 3 5 l 12 12 3 19 3 5 m 13 5 l 22 12 13 19 13 5',
    previous = 'm 19 5 l 8 12 19 19 19 5',
    next = 'm 5 5 l 16 12 5 19 5 5',
    volume = speaker,
    muted = speaker,
}
local mark_glyphs = {
    ['mark-in'] = 'm 16 3 l 7 3 7 21 16 21 16 19 9 19 9 5 16 5',
    ['mark-out'] = 'm 8 3 l 17 3 17 21 8 21 8 19 15 19 15 5 8 5',
}
local playlist_bars = {
    previous = 'm 4 5 l 4 19',
    next = 'm 20 5 l 20 19',
}

local function alpha(opacity)
    return math.floor(255 * (1 - opacity) + 0.5)
end

local function shape(path, x, y, scale, color, opacity, border)
    local fill = border and 255 or alpha(opacity)
    return string.format(
        [[{\an7\pos(%.2f,%.2f)\fscx%.2f\fscy%.2f\bord%.2f\shad0\1c&H%s&\3c&H%s&\1a&H%02X&\3a&H%02X&\p1}%s]],
        x, y, 100 * scale, 100 * scale, border or 0, color, color, fill, alpha(opacity), path)
end

local function stroke(path, x, y, dpi, opacity, width)
    return shape(path, x, y, dpi * 52 / 24, 'F6F4F1', opacity, (width or 1.8) * dpi)
end

local timer = mp.add_periodic_timer(1/30, function() paint() end)
timer:kill()
local fade_timer = mp.add_timeout(hold, function() timer:resume(); paint() end)
fade_timer:kill()

clear = function()
    active, readout = nil, nil
    timer:kill()
    fade_timer:kill()
    overlay:remove()
end

paint = function()
    if not active then return end
    local elapsed = mp.get_time() - started
    local opacity = 1 - math.max(0, elapsed - hold) / short_fade
    if opacity <= 0 then clear(); return end
    local w, h = mp.get_osd_size()
    if w <= 0 or h <= 0 then return end
    local dpi = mp.get_property_number('display-hidpi-scale', 1)
    local x, y = w / 2, h / 2
    local gx, gy = x - 26 * dpi, y - 26 * dpi
    local mark_glyph = mark_glyphs[active]
    local items = {
        shape(disc, x - 54 * dpi, y - 54 * dpi, dpi, '000000', opacity * 175/255),
        mark_glyph and shape(mark_glyph, gx, gy, dpi * 52 / 24, 'F6F4F1', opacity)
            or stroke(glyphs[active], gx, gy, dpi, opacity),
    }
    if playlist_bars[active] then
        -- ASS outlines an open line on both sides and a closed triangle on its outer edge.
        items[#items+1] = stroke(playlist_bars[active], gx, gy, dpi, opacity, 0.9)
    end
    if readout then
        local cy = h / 5
        items[#items+1] = shape('m 0 0 l 88 0 88 42 0 42', x - 44 * dpi, cy - 21 * dpi,
            dpi, '000000', opacity * 55/255)
        items[#items+1] = string.format(
            [[{\an5\pos(%.2f,%.2f)\fnSegoe UI\b700\fs%.2f\bord0\shad0\1c&HF6F4F1&\1a&H%02X&}%d%%]],
            x, cy, 24 * dpi, alpha(opacity), readout)
        local detail = active == 'muted'
            and 'm 16 10 l 21 15 22 14 17 9 m 16 14 l 21 9 22 10 17 15'
            or 'm 15 9 b 17 11 17 13 15 15 l 16 16 b 19 13 19 11 16 8 m 19 6 b 22 9 22 15 19 18 l 20 19 b 24 15 24 9 20 5'
        items[#items+1] = shape(detail, gx, gy, dpi * 52 / 24, 'F6F4F1', opacity)
    end
    overlay.res_x, overlay.res_y = w, h
    overlay.data = table.concat(items, '\n')
    overlay:update()
end

local function show(icon, volume)
    if mp.get_property_bool('idle-active') then return end
    active, readout, started = icon, volume, mp.get_time()
    timer:kill()
    fade_timer:kill()
    fade_timer:resume()
    paint()
end

local function update_button()
    local paused = mp.get_property_bool('pause') or mp.get_property_bool('idle-active')
    common.button('dfs-playback', {
        icon=paused and 'play_arrow' or 'pause', tooltip='Play/Pause', command=common.binding('toggle-pause'),
    })
end

mp.add_key_binding(nil, 'toggle-pause', function()
    if mp.get_property_bool('idle-active') then return end
    mp.command('no-osd cycle pause')
    show(mp.get_property_bool('pause') and 'pause' or 'play')
end)
mp.register_script_message('volume', function()
    local volume = math.floor(mp.get_property_number('volume', 0) + 0.5)
    local muted = mp.get_property_bool('mute')
    show((muted or volume == 0) and 'muted' or 'volume', muted and 0 or volume)
end)
mp.register_script_message('seek', function(direction)
    if direction == 'rewind' or direction == 'forward' then show(direction) end
end)
mp.register_script_message('mark', function(which)
    if mark_glyphs[which] then show(which) end
end)
mp.register_script_message('playlist', function(direction)
    if playlist_bars[direction] then show(direction) end
end)

mp.observe_property('pause', 'bool', update_button)
mp.observe_property('idle-active', 'bool', update_button)
mp.observe_property('osd-dimensions', 'native', function() paint() end)
mp.register_event('file-loaded', update_button)
mp.register_event('end-file', function()
    -- Bracket feedback can finish fading across the playlist transition.
    if not playlist_bars[active] then clear() end
end)
mp.add_timeout(0.15, update_button)
