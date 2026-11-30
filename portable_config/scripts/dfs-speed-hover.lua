local mp = require 'mp'
local assdraw = require 'mp.assdraw'
local script_options = require 'mp.options'

local style = {opacity=0.6}
local uosc = {
    controls='', controls_size=32, controls_spacing=2, controls_margin=8,
    timeline_size=30, timeline_border=1, top_bar_size=40, window_border_size=1,
    scale=1, scale_fullscreen=1.3, border_radius=8, color='',
}
local conditional_buttons = {'dfs-audio', 'dfs-hdr', 'dfs-share'}
local overlay = mp.create_osd_overlay('ass-events')
local visible = false

local function round(value)
    return math.floor(value + 0.5)
end

local function draw()
    -- DFReel's speed dial ends just before the playlist and fullscreen controls.
    if not uosc.controls:match(',speed,button:dfs%-playlist,fullscreen$')
        or mp.get_property_native('user-data/uosc/menu/type')
        or mp.get_property_bool('user-data/mpv/console/open')
        or mp.get_property_bool('user-data/mpv/context-menu/open') then return end

    local mouse = mp.get_property_native('mouse-pos')
    if not mouse or not mouse.hover then return end
    local w, h = mp.get_osd_size()
    local full = mp.get_property_bool('fullscreen') or mp.get_property_bool('window-maximized')
    local scale = mp.get_property_number('display-hidpi-scale', 1) * (full and uosc.scale_fullscreen or uosc.scale)
    local border = (full or mp.get_property_bool('border')) and 0 or round(uosc.window_border_size * scale)
    local size = round(uosc.controls_size * scale)
    local spacing = round(uosc.controls_spacing * scale)
    local margin = round(uosc.controls_margin * scale)
    local timeline_size = round(uosc.timeline_size * scale)
    local top_bar_size = round(uosc.top_bar_size * scale)
    local has_timeline = mp.get_property_number('duration', 0) > 0 and mp.get_property_number('time-pos') ~= nil
    local timeline_height = has_timeline and timeline_size + round(uosc.timeline_border * scale) or 0
    if h - border * 2 - top_bar_size - (has_timeline and timeline_size or 0) <= size + 10 then return end

    local dial_height = size * 1.3
    local max_width = dial_height * 3.5
    local y1 = h - border - margin - timeline_height
    local y0 = round(y1 - dial_height)
    local x1 = w - border - margin - 2 * (size + spacing)
    if mouse.y < y0 or mouse.y > y1 or mouse.x < round(x1 - max_width) or mouse.x > x1 then return end

    local static_count = 6
    for _, name in ipairs(conditional_buttons) do
        if not mp.get_property_bool('user-data/dfreel/hidden-buttons/' .. name) then
            static_count = static_count + 1
        end
    end
    for _, track in ipairs(mp.get_property_native('track-list', {})) do
        if track.type == 'sub' then
            static_count = static_count + 1
            break
        end
    end
    local available = w - 2 * (border + margin)
    local min_width = dial_height * 2
    local max_static = math.floor((available - min_width) / (size + spacing))
    -- uosc drops controls from the center first, including the dial in very narrow windows.
    local controls_center = math.floor((static_count + 2) / 2) + 1
    local static_before_dial_hides = 2 * controls_center - static_count + 1
    if max_static < static_before_dial_hides then return end
    local width = math.min(max_width, available - math.min(static_count, max_static) * (size + spacing))
    local x0 = round(x1 - width)
    if mouse.x < x0 then return end

    local rgb = uosc.color:match('background=(%x%x%x%x%x%x)') or '181c21'
    local bgr = rgb:sub(5, 6) .. rgb:sub(3, 4) .. rgb:sub(1, 2)
    local alpha = round(255 * (1 - math.max(0, math.min(style.opacity, 1))))
    local ass = assdraw.ass_new()
    ass:append(string.format([[{\an7\pos(0,0)\bord0\shad0\1c&H%s&\1a&H%02X&}]], bgr, alpha))
    ass:draw_start()
    ass:round_rect_cw(x0, y0, x1, y1, round(uosc.border_radius * scale))
    ass:draw_stop()
    overlay.res_x, overlay.res_y, overlay.data = w, h, ass.text
    overlay:update()
    return true
end

local function update()
    if draw() then
        visible = true
    elseif visible then
        overlay:remove()
        visible = false
    end
end

script_options.read_options(style, 'dfs_speed_hover', update)
script_options.read_options(uosc, 'uosc', update)
for _, property in ipairs({
    'mouse-pos', 'osd-dimensions', 'display-hidpi-scale', 'fullscreen', 'window-maximized', 'border',
    'duration', 'track-list', 'user-data/dfreel/hidden-buttons', 'user-data/uosc/menu/type',
    'user-data/mpv/console/open', 'user-data/mpv/context-menu/open',
}) do
    mp.observe_property(property, 'native', update)
end
