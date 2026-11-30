local mp = require 'mp'
local assdraw = require 'mp.assdraw'

local pending = false
local loaded = false
local ended = false
local end_inset_property = 'user-data/dfreel/playlist-end-inset'
local overlay = mp.create_osd_overlay('ass-events')
local style = {top_bar_size = 40, scale = 1, scale_fullscreen = 1.3}

local function draw_end_badge()
    if not ended then return end
    local w, h = mp.get_osd_size()
    if w <= 0 or h <= 0 then return end
    local full = mp.get_property_bool('fullscreen') or mp.get_property_bool('window-maximized')
    local dpi = mp.get_property_number('display-hidpi-scale', 1) * (full and style.scale_fullscreen or style.scale)
    local margins = mp.get_property_native('user-data/osc/margins', {})
    local x = 12 * dpi
    local y = math.max(style.top_bar_size * dpi, (margins.t or 0) * h) + 6 * dpi
    local right = math.min(x + 126 * dpi, w - x)
    local bottom = y + 28 * dpi
    if right <= x or bottom > h then
        overlay:remove()
        mp.set_property_number(end_inset_property, 0)
        return
    end

    local ass = assdraw.ass_new()
    ass:append(string.format(
        [[{\an7\pos(0,0)\bord%.2f\shad0\1c&H211C18&\1a&H12&\3c&H706AEF&}]], 1.5 * dpi))
    ass:draw_start()
    ass:round_rect_cw(x, y, right, bottom, 5 * dpi)
    ass:draw_stop()
    ass:new_event()
    ass:append(string.format(
        [[{\an5\pos(%.1f,%.1f)\fnSegoe UI Semibold\fs%.1f\bord0\shad0\1c&HF6F4F1&}End of playlist]],
        (x + right) / 2, (y + bottom) / 2, 15 * dpi))
    overlay.res_x, overlay.res_y, overlay.data = w, h, ass.text
    overlay:update()
    mp.set_property_number(end_inset_property, bottom)
end

local function update_visibility(reset_pin)
    local hide = not ended and mp.get_property_bool('user-data/dfreel/playlist-open', false)
    -- uosc destroys disabled elements. Re-enable the bar before pinning it.
    mp.commandv('script-message-to', 'uosc', 'disable-elements', 'dfs-top-bar', hide and 'top_bar' or '')
    if not hide and (ended or reset_pin) then
        mp.commandv('script-message-to', 'uosc', 'set-min-visibility', ended and '1' or '0', 'top_bar')
    end
end

local function set_ended(value)
    if value == ended then return end
    ended = value
    update_visibility(true)
    if ended then
        draw_end_badge()
    else
        overlay:remove()
        mp.set_property_number(end_inset_property, 0)
    end
end

local function update_end()
    local pos = mp.get_property_number('playlist-pos', -1)
    set_ended(loaded and mp.get_property_bool('eof-reached', false)
        and pos >= 0 and pos == mp.get_property_number('playlist-count', 0) - 1)
end

require('mp.options').read_options(style, 'uosc', draw_end_badge)
mp.observe_property('user-data/dfreel/playlist-open', 'bool', function()
    if not ended then update_visibility() end
end)
for _, property in ipairs({'eof-reached', 'playlist-pos', 'playlist-count'}) do
    mp.observe_property(property, 'native', update_end)
end
for _, property in ipairs({
    'osd-dimensions', 'display-hidpi-scale', 'fullscreen', 'window-maximized', 'user-data/osc/margins',
}) do
    mp.observe_property(property, 'native', draw_end_badge)
end

local function reset_file()
    pending, loaded = false, false
    set_ended(false)
end

mp.register_event('start-file', reset_file)
mp.register_event('end-file', reset_file)

mp.register_event('file-loaded', function()
    pending, loaded = true, true
    update_end()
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
