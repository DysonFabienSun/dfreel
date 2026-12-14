local mp = require 'mp'
local assdraw = require 'mp.assdraw'
local utils = require 'mp.utils'
local common = dofile(mp.find_config_file('script-modules/dfs_common.lua'))
local media = dofile(mp.find_config_file('script-modules/dfs_playlist_media.lua'))

local autoplay = dofile(mp.find_config_file('script-modules/dfs_autoplay.lua'))

local options = {
    autoplay = true,
    short_video_seconds = 30,
    grace_seconds = 5,
    width = 480,
    row_height = 46,
    max_rows = 12,
    scale = 1.0,
    scale_fullscreen = 1.25,
    close_on_select = true,
    show_extensions = true,
}
require('mp.options').read_options(options, 'dfs_playlist')

local overlay = mp.create_osd_overlay('ass-events')
-- The drawer can overlap uosc's playback controls in a short window.
overlay.z = 2100

local tooltip_measure = mp.create_osd_overlay('ass-events')
tooltip_measure.hidden, tooltip_measure.compute_bounds = true, true
local tooltip_widths = {}
local tooltip_style = '{\\fnSegoe UI\\fs%d\\bord0\\shad0\\q2}'

local function measure_tooltip(label, font, w, h)
    local key = font .. ':' .. label
    if tooltip_widths[key] then return tooltip_widths[key] end

    tooltip_measure.res_x, tooltip_measure.res_y = w, h
    tooltip_measure.data = [[{\an7\pos(0,0)}]] .. string.format(tooltip_style, font) .. label
    local bounds = tooltip_measure:update()
    if bounds and bounds.x0 and bounds.x1 and bounds.x1 < w and bounds.x1 > bounds.x0 then
        tooltip_widths[key] = bounds.x1 - bounds.x0
        return tooltip_widths[key]
    end
    return #label * font / 2
end

local function bgr(hex)
    return hex:sub(5, 6) .. hex:sub(3, 4) .. hex:sub(1, 2)
end

-- Palette aligned with DFSorter Dark Theme (theme.py)
local PALETTE = {
    panel       = bgr('181C21'),
    search_bg   = bgr('13171C'),
    border      = bgr('2D343D'),
    border_hi   = bgr('3D929B'),
    divider     = bgr('252C34'),
    hover       = bgr('242B33'),
    selected    = bgr('222A33'),
    active_bg   = bgr('173D43'),
    active_hov  = bgr('1C4951'),
    accent      = bgr('43B6C3'),
    danger      = bgr('EF6A70'),
    text_hi     = bgr('F1F4F6'),
    text_mid    = bgr('D3DBE2'),
    text_sec    = bgr('9BA6B2'),
    text_muted  = bgr('67727E'),
    scroll_trk  = bgr('222830'),
    scroll_thb  = bgr('44505D'),
}

local AUDIO_PALETTE = {
    panel = bgr('201D28'),
    active_bg = bgr('332946'),
    active_hov = bgr('403258'),
    border_hi = bgr('8974B3'),
    accent = bgr('C0A8EE'),
}

local HEADER_BUTTONS = {
    {id = 'close', icon = 'close', label = 'Close playlist'},
    {id = 'extensions', icon = 'label', label = 'Show file extensions', active_label = 'Hide file extensions'},
    {id = 'audio', icon = 'music_note', label = 'Show audio files', active_label = 'Hide audio files'},
    {id = 'autoplay', icon = 'playlist_play', label = 'Enable autoplay', active_label = 'Disable autoplay'},
    {id = 'reverse', icon = 'swap_vert', label = 'Reverse playlist'},
}

local state = {
    open = false,
    show_extensions = options.show_extensions,
    query = '',
    items = {},          -- filtered items: {pos=0-based, title=..., ext=..., raw=..., current=bool}
    total = 0,
    folder = '',
    cursor = 1,          -- 1-based index in state.items
    scroll = 0,          -- 0-based top visible item offset
    hover_row = nil,     -- 1-based index in state.items
    hover_action = nil,  -- 'up' | 'down' | 'remove' | nil on hover_row
    hover_header = nil,
    end_inset = 0,
    geom = nil,          -- cached panel geometry in OSD pixels
    binds = {},
}

local render, close_drawer, open_drawer

local function alpha_hex(opacity)
    local clamped = math.max(0, math.min(1, opacity))
    return string.format('%02X', math.floor(255 * (1 - clamped) + 0.5))
end

local function ass_escape(text)
    if not text then return '' end
    return tostring(text)
        :gsub('\\', '\\\\')
        :gsub('{', '\\{')
        :gsub('}', '\\}')
        :gsub('\r?\n', ' ')
end

local function round_rect_path(x0, y0, x1, y1, r)
    local d = assdraw.ass_new()
    d:new_event()
    d:draw_start()
    r = math.max(0, math.min(r or 0, (x1 - x0) / 2, (y1 - y0) / 2))
    if r <= 0.5 then
        d:rect_cw(x0, y0, x1, y1)
    else
        local c = r * 0.55228475
        d:move_to(x0 + r, y0)
        d:line_to(x1 - r, y0)
        d:bezier_curve(x1 - r + c, y0, x1, y0 + r - c, x1, y0 + r)
        d:line_to(x1, y1 - r)
        d:bezier_curve(x1, y1 - r + c, x1 - r + c, y1, x1 - r, y1)
        d:line_to(x0 + r, y1)
        d:bezier_curve(x0 + r - c, y1, x0, y1 - r + c, x0, y1 - r)
        d:line_to(x0, y0 + r)
        d:bezier_curve(x0, y0 + r - c, x0 + r - c, y0, x0 + r, y0)
    end
    d:draw_stop()
    return d.text
end

local function fill_rect(lines, x0, y0, x1, y1, r, color, opacity, border_w, border_color, border_opacity)
    local bw = border_w or 0
    local tags = string.format(
        '{\\an7\\pos(0,0)\\bord%.2f\\shad0\\1c&H%s&\\1a&H%s&%s\\p1}',
        bw, color, alpha_hex(opacity or 1),
        bw > 0 and string.format('\\3c&H%s&\\3a&H%s&', border_color or color, alpha_hex(border_opacity or opacity or 1)) or ''
    )
    lines[#lines + 1] = tags .. round_rect_path(x0, y0, x1, y1, r)
end

local function clean_entry(entry, index)
    local raw = entry.title
    local filename = entry.filename or ''
    if not raw or raw == '' then
        raw = filename:gsub('^.*[\\/]', '')
        if raw == '' then raw = 'Item ' .. index end
    end
    local ext = filename:match('%.([%w]+)$')
    if ext and #ext <= 5 then
        local stem, suffix = raw:match('^(.+)%.([%w]+)$')
        if suffix and suffix:lower() == ext:lower() then raw = stem end
        return raw, ext:upper(), raw .. '.' .. ext
    end
    return raw, '', raw
end

local function current_folder_label(playlist)
    local path = mp.get_property('path') or (playlist[1] and playlist[1].filename) or ''
    if path == '' or path:match('^%a[%w+.-]*://') then return '' end
    local full = utils.join_path(mp.get_property('working-directory', ''), path)
    local dir = utils.split_path(full:gsub('[\\/]+$', ''))
    dir = (dir or ''):gsub('[\\/]+$', '')
    return dir:match('([^\\/]+)$') or ''
end

local function visible_rows()
    return state.geom and state.geom.visible_rows or math.max(1, options.max_rows)
end

local function clamp_scroll(visible)
    visible = visible or visible_rows()
    local max_scroll = math.max(0, #state.items - visible)
    state.scroll = math.max(0, math.min(state.scroll, max_scroll))
end

local function ensure_cursor_visible(visible)
    if #state.items == 0 then
        state.cursor = 0
        state.scroll = 0
        return
    end
    state.cursor = math.max(1, math.min(state.cursor, #state.items))
    visible = visible or visible_rows()
    if state.cursor - 1 < state.scroll then
        state.scroll = state.cursor - 1
    elseif state.cursor > state.scroll + visible then
        state.scroll = state.cursor - visible
    end
    clamp_scroll(visible)
end

local function rebuild_items(preserve_pos)
    local playlist = mp.get_property_native('playlist', {}) or {}
    local current_pos = mp.get_property_number('playlist-pos', -1)
    state.total = #playlist
    state.folder = current_folder_label(playlist)

    local query = state.query:lower()
    local filtered = {}
    local active_filtered_idx = nil
    local preserved_idx = nil

    for i, entry in ipairs(playlist) do
        local pos = i - 1
        local title, ext, raw = clean_entry(entry, i)
        local is_current = (entry.current == true) or (pos == current_pos)
        if query == '' or raw:lower():find(query, 1, true) or tostring(i):find(query, 1, true) then
            filtered[#filtered + 1] = {
                pos = pos,
                num = i,
                title = title,
                ext = ext,
                raw = raw,
                current = is_current,
            }
            if is_current and not active_filtered_idx then
                active_filtered_idx = #filtered
            end
            if preserve_pos ~= nil and pos == preserve_pos then
                preserved_idx = #filtered
            end
        end
    end

    state.items = filtered
    if preserved_idx then
        state.cursor = preserved_idx
    elseif query ~= '' then
        state.cursor = #filtered > 0 and 1 or 0
        state.scroll = 0
    elseif active_filtered_idx then
        state.cursor = active_filtered_idx
    elseif state.cursor < 1 or state.cursor > #filtered then
        state.cursor = #filtered > 0 and 1 or 0
    end
    ensure_cursor_visible()
end

local function update_button()
    local count = mp.get_property_number('playlist-count', 0)
    local badge = count > 1 and tostring(count) or nil
    if badge and count < 10 then
        -- Narrow no-break spaces give single digits a rounder badge.
        badge = '\226\128\175' .. badge .. '\226\128\175'
    end
    common.button('dfs-playlist', {
        icon = 'playlist_play',
        active = state.open,
        badge = badge,
        command = common.binding('toggle'),
    })
end

local function hit_test(mx, my)
    local g = state.geom
    if not g or not mx or not my then return 'outside' end
    if mx < g.x0 or mx > g.x1 or my < g.y0 or my > g.y1 then
        return 'outside'
    end
    if my >= g.buttons_y0 and my <= g.buttons_y1 then
        for i, button in ipairs(HEADER_BUTTONS) do
            local left = g.buttons_x[i]
            if mx >= left and mx <= left + g.button_size then return button.id, nil, true end
        end
    end
    if my >= g.list_y0 and my <= g.list_y1 and #state.items > 0 then
        local rel = math.floor((my - g.list_y0) / g.row_step)
        local idx = state.scroll + rel + 1
        if idx >= 1 and idx <= #state.items and idx <= state.scroll + g.visible_rows then
            local row_y0 = g.list_y0 + rel * g.row_step
            if my <= row_y0 + g.row_h then
                if state.total > 1 and mx >= g.actions_start_x then
                    if g.can_reorder and mx >= g.up_x0 and mx <= g.up_x1 then
                        return 'up', idx
                    elseif g.can_reorder and mx >= g.dn_x0 and mx <= g.dn_x1 then
                        return 'down', idx
                    elseif mx >= g.rem_x0 and mx <= g.rem_x1 then
                        return 'remove', idx
                    end
                    return 'row_gap', idx
                end
                return 'row', idx
            end
        end
    end
    return 'panel'
end

local function update_hover()
    if not state.open then return end
    local pos = mp.get_property_native('mouse-pos')
    local prev_row, prev_act, prev_header = state.hover_row, state.hover_action, state.hover_header
    state.hover_row, state.hover_action, state.hover_header = nil, nil, nil
    if pos and pos.hover ~= false and pos.x and pos.y then
        local zone, idx, header = hit_test(pos.x, pos.y)
        if header then
            state.hover_header = zone
        elseif zone == 'up' or zone == 'down' or zone == 'remove' then
            state.hover_row = idx
            state.hover_action = zone
        elseif zone == 'row' or zone == 'row_gap' then
            state.hover_row = idx
        end
    end
    if prev_row ~= state.hover_row or prev_act ~= state.hover_action or prev_header ~= state.hover_header then
        render()
    end
end

render = function()
    if not state.open then
        overlay:remove()
        return
    end
    local w, h = mp.get_osd_size()
    if not w or not h or w <= 0 or h <= 0 then return end
    local hidpi = mp.get_property_number('display-hidpi-scale', 1)
    local full = mp.get_property_bool('fullscreen') or mp.get_property_bool('window-maximized')
    local dpi = hidpi * (full and options.scale_fullscreen or options.scale)
    local inset = math.max(state.end_inset, state.countdown_inset or 0)
    local available_h = h - inset
    if inset > 0 then
        -- Keep a row accessible beneath the end notice in short windows.
        dpi = math.min(dpi, math.max(0.6 * hidpi, available_h / (178 + options.row_height)))
    end

    local margin = math.floor(16 * dpi + 0.5)
    local pad = math.floor(12 * dpi + 0.5)
    local panel_w = math.min(math.floor(options.width * dpi + 0.5), math.max(1, w - margin * 2))
    local row_h = math.floor(options.row_height * dpi + 0.5)
    local row_gap = math.max(1, math.floor(2 * dpi + 0.5))
    local row_step = row_h + row_gap

    local header_h = math.floor(52 * dpi + 0.5)
    local button_dpi = math.min(dpi, panel_w / 320)
    local button_size = math.floor(30 * button_dpi + 0.5)
    local search_h = math.floor(38 * dpi + 0.5)
    local footer_h = math.floor(32 * dpi + 0.5)
    local top_block = header_h + search_h + pad

    local avail_list_h = math.max(row_h, available_h - margin * 2 - top_block - footer_h - pad)
    local max_fit = math.max(1, math.min(options.max_rows, math.floor((avail_list_h + row_gap) / row_step)))
    local shown_rows = math.max(1, math.min(#state.items, max_fit))
    if not state.geom or state.geom.visible_rows ~= max_fit then
        ensure_cursor_visible(max_fit)
    else
        clamp_scroll(max_fit)
    end

    local list_h = shown_rows * row_step - row_gap
    local panel_h = top_block + list_h + pad + footer_h
    local x1 = w - margin
    local x0 = x1 - panel_w
    local y0 = math.floor(inset + margin + 0.5)
    local y1 = y0 + panel_h

    local list_y0 = y0 + top_block
    local list_y1 = list_y0 + list_h
    local buttons_y0 = y0 + math.floor((header_h - button_size) / 2)
    local buttons_y1 = buttons_y0 + button_size
    local button_gap = math.floor(6 * button_dpi)
    local buttons_x = {}
    for i = 1, #HEADER_BUTTONS do
        buttons_x[i] = x1 - pad - button_size - (i - 1) * (button_size + button_gap)
    end
    local scroll_reserve = (#state.items > max_fit) and math.floor(8 * dpi + 0.5) or 0
    local row_x0 = x0 + pad
    local row_x1 = x1 - pad - scroll_reserve

    local act_s = math.floor(28 * dpi + 0.5)
    local act_gap = math.floor(3 * dpi + 0.5)
    local act_pad = math.floor(6 * dpi + 0.5)
    local can_reorder = (state.query == '' and state.total > 1)
    local rem_x1 = row_x1 - act_pad
    local rem_x0 = rem_x1 - act_s
    local dn_x1 = rem_x0 - act_gap
    local dn_x0 = dn_x1 - act_s
    local up_x1 = dn_x0 - act_gap
    local up_x0 = up_x1 - act_s
    local actions_start_x = can_reorder and up_x0 or rem_x0

    state.geom = {
        x0 = x0, y0 = y0, x1 = x1, y1 = y1,
        list_y0 = list_y0, list_y1 = list_y1,
        row_h = row_h, row_step = row_step, visible_rows = max_fit,
        buttons_x = buttons_x, buttons_y0 = buttons_y0, buttons_y1 = buttons_y1, button_size = button_size,
        can_reorder = can_reorder,
        act_s = act_s,
        actions_start_x = actions_start_x,
        up_x0 = up_x0, up_x1 = up_x1,
        dn_x0 = dn_x0, dn_x1 = dn_x1,
        rem_x0 = rem_x0, rem_x1 = rem_x1,
    }

    local lines = {}
    local radius = math.floor(8 * dpi + 0.5)
    local row_radius = math.floor(5 * dpi + 0.5)
    local font_title = math.floor(21 * dpi + 0.5)
    local font_row = math.floor(19 * dpi + 0.5)
    local font_small = math.floor(16 * dpi + 0.5)
    local font_tiny = math.floor(14 * dpi + 0.5)
    local icon_fs = math.floor(18 * dpi + 0.5)
    local audio_on = media.enabled()
    local theme = audio_on and AUDIO_PALETTE or PALETTE

    -- Soft drop backdrop + main dark-slate panel
    fill_rect(lines, x0 - 1, y0 - 1, x1 + 1, y1 + 1, radius + 1, '000000', 0.28)
    fill_rect(lines, x0, y0, x1, y1, radius, theme.panel, 1, 1 * dpi, PALETTE.border, 0.95)

    -- Header title + count/folder subtitle
    local count_text = state.query ~= ''
        and string.format('%d / %d', #state.items, state.total)
        or string.format('%d %s', state.total, state.total == 1 and 'item' or 'items')
    if state.folder ~= '' then
        count_text = count_text .. '  ·  ' .. state.folder
    end

    local title_right = buttons_x[#HEADER_BUTTONS] - math.floor(10 * dpi)
    local title_clip = string.format('\\clip(%d,%d,%d,%d)', x0 + pad, y0, title_right, y0 + header_h)
    lines[#lines + 1] = string.format(
        '{\\an4\\pos(%.1f,%.1f)\\fnSegoe UI Semibold\\fs%d\\bord0\\shad0\\1c&H%s&%s}Playlist',
        x0 + pad + 2 * dpi, y0 + 17 * dpi, font_title, PALETTE.text_hi, title_clip
    )
    lines[#lines + 1] = string.format(
        '{\\an4\\pos(%.1f,%.1f)\\fnSegoe UI\\fs%d\\bord0\\shad0\\1c&H%s&%s}%s',
        x0 + pad + 2 * dpi, y0 + 37 * dpi, font_tiny, PALETTE.text_sec, title_clip, ass_escape(count_text)
    )

    local button_cy = (buttons_y0 + buttons_y1) / 2
    local header_icon_fs = math.floor(19 * button_dpi + 0.5)
    local tooltip, tooltip_x
    for i, button in ipairs(HEADER_BUTTONS) do
        local id = button.id
        local active = (id == 'autoplay' and options.autoplay)
            or (id == 'audio' and audio_on) or (id == 'extensions' and state.show_extensions)
        local hovered = state.hover_header == id
        local disabled = id == 'reverse' and state.total <= 1
        local tint = id == 'audio' and AUDIO_PALETTE or PALETTE
        local left = buttons_x[i]
        if active or (hovered and not disabled) then
            local bg = active and (hovered and tint.active_hov or tint.active_bg) or PALETTE.hover
            fill_rect(lines, left, buttons_y0, left + button_size, buttons_y1, row_radius,
                bg, 0.95, active and button_dpi or 0, tint.border_hi, 0.85)
        end
        local color = disabled and PALETTE.text_muted or active and tint.accent
            or hovered and PALETTE.text_hi or PALETTE.text_sec
        lines[#lines + 1] = string.format(
            '{\\an5\\pos(%.1f,%.1f)\\fnMaterialIconsRound-Regular\\fs%d\\bord0\\shad0\\1c&H%s&}%s',
            left + button_size / 2, button_cy, header_icon_fs, color, button.icon
        )
        if hovered then
            tooltip, tooltip_x = active and button.active_label or button.label, left + button_size / 2
        end
    end

    -- Search input bar
    local sx0, sy0 = x0 + pad, y0 + header_h
    local sx1, sy1 = x1 - pad, sy0 + search_h
    local has_query = state.query ~= ''
    fill_rect(
        lines, sx0, sy0, sx1, sy1, row_radius,
        PALETTE.search_bg, 0.92,
        1 * dpi, has_query and theme.border_hi or PALETTE.divider, 0.95
    )
    local scy = (sy0 + sy1) / 2
    local s_clip = string.format('\\clip(%d,%d,%d,%d)', sx0 + math.floor(10 * dpi), sy0, sx1 - math.floor(10 * dpi), sy1)
    if has_query then
        lines[#lines + 1] = string.format(
            '{\\an4\\pos(%.1f,%.1f)\\fnSegoe UI\\fs%d\\bord0\\shad0\\1c&H%s&%s}%s{\\1c&H%s&}|',
            sx0 + 10 * dpi, scy, font_small, PALETTE.text_hi, s_clip,
            ass_escape(state.query), theme.accent
        )
    else
        lines[#lines + 1] = string.format(
            '{\\an4\\pos(%.1f,%.1f)\\fnSegoe UI\\fs%d\\bord0\\shad0\\1c&H%s&%s}Type to filter playlist…',
            sx0 + 10 * dpi, scy, font_small, PALETTE.text_muted, s_clip
        )
    end

    --Playlist rows
    if #state.items == 0 then
        local ey = (list_y0 + list_y1) / 2
        lines[#lines + 1] = string.format(
            '{\\an5\\pos(%.1f,%.1f)\\fnSegoe UI\\fs%d\\bord0\\shad0\\1c&H%s&}%s',
            (x0 + x1) / 2, ey, font_row, PALETTE.text_muted,
            has_query and 'No matching items' or 'Playlist is empty'
        )
    else
        local num_col_w = math.floor(40 * dpi + 0.5)
        for vis = 1, math.min(max_fit, #state.items - state.scroll) do
            local idx = state.scroll + vis
            local item = state.items[idx]
            local ry0 = list_y0 + (vis - 1) * row_step
            local ry1 = ry0 + row_h
            local rcy = (ry0 + ry1) / 2
            local is_cur = item.current
            local is_sel = (idx == state.cursor)
            local is_hov = (idx == state.hover_row)

            if is_cur then
                fill_rect(
                    lines, row_x0, ry0, row_x1, ry1, row_radius,
                    (is_hov or is_sel) and theme.active_hov or theme.active_bg, 0.95,
                    is_sel and (1 * dpi) or 0, theme.border_hi, 0.65
                )
                -- Left accent bar for the active entry.
                local bar_pad = math.floor(7 * dpi + 0.5)
                fill_rect(
                    lines, row_x0 + math.floor(3 * dpi), ry0 + bar_pad,
                    row_x0 + math.floor(6 * dpi), ry1 - bar_pad,
                    1.5 * dpi, theme.accent, 1.0
                )
            elseif is_hov or is_sel then
                fill_rect(
                    lines, row_x0, ry0, row_x1, ry1, row_radius,
                    is_hov and PALETTE.hover or PALETTE.selected, 0.92
                )
            end

            -- Index or playing indicator
            local idx_cx = row_x0 + math.floor(num_col_w * 0.56)
            if is_cur then
                local tri = assdraw.ass_new()
                tri:new_event()
                tri:draw_start()
                local ts = 4.5 * dpi
                tri:move_to(idx_cx - ts * 0.7, rcy - ts)
                tri:line_to(idx_cx + ts * 0.95, rcy)
                tri:line_to(idx_cx - ts * 0.7, rcy + ts)
                tri:draw_stop()
                lines[#lines + 1] = string.format(
                    '{\\an7\\pos(0,0)\\bord0\\shad0\\1c&H%s&\\1a&H00&\\p1}%s',
                    theme.accent, tri.text
                )
            else
                lines[#lines + 1] = string.format(
                    '{\\an5\\pos(%.1f,%.1f)\\fnSegoe UI\\fs%d\\bord0\\shad0\\1c&H%s&}%02d',
                    idx_cx, rcy, font_small,
                    (is_sel or is_hov) and PALETTE.text_sec or PALETTE.text_muted,
                    item.num
                )
            end

            -- Right metadata / hover action buttons (Move Up, Move Down, Remove)
            local right_limit = row_x1 - math.floor(10 * dpi)
            if is_hov and state.total > 1 then
                local by0 = math.floor(rcy - act_s / 2 + 0.5)
                local by1 = by0 + act_s
                local btn_r = math.floor(5 * dpi + 0.5)
                local function draw_action(bx0, bx1, glyph, kind, enabled)
                    local hovered = enabled and (state.hover_action == kind)
                    if hovered then
                        fill_rect(
                            lines, bx0, by0, bx1, by1, btn_r,
                            PALETTE.panel, 0.88, 1 * dpi,
                            kind == 'remove' and PALETTE.danger or PALETTE.border, 0.55
                        )
                    end
                    local col = not enabled and PALETTE.text_muted
                        or (hovered and (kind == 'remove' and PALETTE.danger or PALETTE.text_hi) or PALETTE.text_sec)
                    local op = enabled and (hovered and 1.0 or 0.88) or 0.30
                    lines[#lines + 1] = string.format(
                        '{\\an5\\pos(%.1f,%.1f)\\fnMaterialIconsRound-Regular\\fs%d\\bord0\\shad0\\1c&H%s&\\1a&H%s&}%s',
                        (bx0 + bx1) / 2, rcy, icon_fs, col, alpha_hex(op), glyph
                    )
                end
                if can_reorder then
                    draw_action(up_x0, up_x1, 'arrow_upward', 'up', item.pos > 0)
                    draw_action(dn_x0, dn_x1, 'arrow_downward', 'down', item.pos < state.total - 1)
                end
                draw_action(rem_x0, rem_x1, 'close', 'remove', true)
                right_limit = actions_start_x - math.floor(8 * dpi)
            elseif state.show_extensions and item.ext ~= '' then
                local ext_w = math.floor((#item.ext * 8.5 + 10) * dpi)
                lines[#lines + 1] = string.format(
                    '{\\an6\\pos(%.1f,%.1f)\\fnSegoe UI Semibold\\fs%d\\bord0\\shad0\\1c&H%s&}%s',
                    right_limit, rcy, font_tiny,
                    is_cur and theme.accent or PALETTE.text_muted,
                    ass_escape(item.ext)
                )
                right_limit = right_limit - ext_w
            end

            -- Filename stem
            local tx0 = row_x0 + num_col_w + math.floor(2 * dpi)
            if right_limit > tx0 + 20 then
                local row_clip = string.format('\\clip(%d,%d,%d,%d)', tx0, ry0, math.floor(right_limit), ry1)
                lines[#lines + 1] = string.format(
                    '{\\an4\\pos(%.1f,%.1f)\\fn%s\\fs%d\\bord0\\shad0\\1c&H%s&%s}%s',
                    tx0, rcy,
                    is_cur and 'Segoe UI Semibold' or 'Segoe UI', font_row,
                    (is_cur or is_sel or is_hov) and PALETTE.text_hi or PALETTE.text_mid,
                    row_clip, ass_escape(item.title)
                )
            end
        end

        -- Slim scrollbar when needed
        if #state.items > max_fit then
            local sb_x1 = x1 - math.floor(5 * dpi)
            local sb_x0 = sb_x1 - math.max(2, math.floor(3 * dpi))
            fill_rect(lines, sb_x0, list_y0, sb_x1, list_y1, 1.5 * dpi, PALETTE.scroll_trk, 0.7)
            local ratio = max_fit / #state.items
            local th_h = math.max(math.floor(22 * dpi), math.floor(list_h * ratio))
            local max_s = #state.items - max_fit
            local th_y0 = list_y0 + math.floor((list_h - th_h) * (state.scroll / max_s))
            fill_rect(lines, sb_x0, th_y0, sb_x1, th_y0 + th_h, 1.5 * dpi, PALETTE.scroll_thb, 0.95)
        end
    end

    -- Subtle footer shortcut bar
    local div_y = y1 - footer_h
    fill_rect(lines, x0 + pad, div_y, x1 - pad, div_y + math.max(1, math.floor(1 * dpi)), 0, PALETTE.divider, 0.85)
    lines[#lines + 1] = string.format(
        '{\\an5\\pos(%.1f,%.1f)\\fnSegoe UI\\fs%d\\bord0\\shad0\\1c&H%s&}Enter play  ·  [ ] prev/next  ·  Ctrl+↑↓ reorder  ·  Del remove',
        (x0 + x1) / 2, div_y + footer_h / 2, font_tiny, PALETTE.text_muted
    )

    if tooltip then
        local tip_font = math.floor(16 * dpi + 0.5)
        local tip_h = 28 * dpi
        local text_w = measure_tooltip(tooltip, tip_font, w, h)
        local tip_padding = 12 * dpi
        local tip_w = math.min(text_w + tip_padding, math.max(1, panel_w - 2 * pad))
        local text_scale = math.min(100, math.max(1, tip_w - tip_padding) / text_w * 100)
        local tip_x = math.max(x0 + pad, math.min(tooltip_x - tip_w / 2, x1 - pad - tip_w))
        local tip_y = buttons_y1 + 4 * dpi
        fill_rect(lines, tip_x, tip_y, tip_x + tip_w, tip_y + tip_h, row_radius,
            PALETTE.search_bg, 1, dpi, PALETTE.border, 1)
        lines[#lines + 1] = string.format(
            '{\\an5\\pos(%.1f,%.1f)\\fscx%.2f\\1c&H%s&}%s%s',
            tip_x + tip_w / 2, tip_y + tip_h / 2, text_scale, PALETTE.text_hi,
            string.format(tooltip_style, tip_font), tooltip
        )
    end

    overlay.res_x, overlay.res_y = w, h
    overlay.data = table.concat(lines, '\n')
    overlay:update()
end

local countdown = mp.create_osd_overlay('ass-events')
local function draw_countdown(entry, left, hovered)
    if not entry then
        countdown:remove()
        state.countdown_inset = nil
        if state.open then render() end
        return
    end
    local w, h = mp.get_osd_size()
    if w <= 0 or h <= 0 then return end
    local full = mp.get_property_bool('fullscreen') or mp.get_property_bool('window-maximized')
    local scale = full and options.scale_fullscreen or options.scale
    local dpi = mp.get_property_number('display-hidpi-scale', 1) * scale
    local d = math.min(dpi, w / 340, h / 230)
    local compact = state.open and h < 360*dpi
    local x, y = 12*d, (compact and 6 or 48)*d
    local width = math.min(390*d, w - 2*x)
    local right, bottom = x + width, y + (compact and 77 or 104)*d
    local split = x + width/2
    local lines = {}
    local function label(cx, cy, size, align, color, text)
        lines[#lines+1] = string.format(
            [[{\an%d\pos(%.1f,%.1f)\fnSegoe UI Semibold\fs%.1f\bord0\shad0\q2\1c&H%s&\clip(%d,0,%d,%d)}%s]],
            align, cx, cy, size*d, color, x+10*d, right-10*d, h, text)
    end
    fill_rect(lines, x, y, right, bottom, 9*d, '211C18', 0.97)
    local _, _, name = clean_entry(entry, '?')
    local title = 'Up next in ' .. math.ceil(left) .. 's'
    label(x+14*d, y+17*d, 17, 4, 'EEE053', compact and title .. '   ' .. ass_escape(name) or title)
    if not compact then label(x+14*d, y+39*d, 16, 4, 'F6F4F1', ass_escape(name)) end
    local bar, by = width-28*d, bottom-49*d
    fill_rect(lines, x+14*d, by, right-14*d, by+3*d, d, '463F39')
    fill_rect(lines, x+14*d, by, x+14*d+bar*left/options.grace_seconds, by+3*d, d, 'C3B643')
    local top = bottom-38*d
    fill_rect(lines, x+10*d, top, split-3*d, bottom-9*d, 5*d, hovered == 'stay' and '62564C' or '463F39')
    fill_rect(lines, split+3*d, top, right-10*d, bottom-9*d, 5*d, hovered == 'next' and '655B22' or '433D17')
    label((x+split)/2, top+14*d, 15, 5, 'F6F4F1', 'Stay  ·  Space')
    label((right+split)/2, top+14*d, 15, 5, 'EEE053', 'Play next  ·  ]')
    countdown.res_x, countdown.res_y, countdown.data = w, h, table.concat(lines, '\n')
    countdown:update()
    local inset = right + (options.width+32)*dpi > w and bottom or 0
    if state.countdown_inset ~= inset then
        state.countdown_inset = inset
        if state.open then render() end
    end
    return {x=x+10*d, y=top, right=right-10*d, bottom=bottom-9*d}
end
autoplay.init(options, draw_countdown)

local function play_index(idx, keep_open)
    local item = state.items[idx]
    if not item then return end
    mp.set_property_number('playlist-pos', item.pos)
    if options.close_on_select and not keep_open then
        close_drawer()
    else
        rebuild_items(item.pos)
        render()
    end
end

local function remove_index(idx)
    local item = state.items[idx]
    if not item then return end
    if state.total <= 1 then
        mp.osd_message('Keep at least one item in playlist')
        return
    end
    mp.commandv('playlist-remove', tostring(item.pos))
    local next_cursor = math.min(idx, math.max(1, #state.items - 1))
    state.cursor = next_cursor
    rebuild_items()
    render()
end

local function move_index(idx, delta)
    if state.query ~= '' then
        mp.osd_message('Clear search filter before reordering')
        return
    end
    local item = state.items[idx]
    if not item then return end
    local target = item.pos + delta
    if target < 0 or target >= state.total then return end
    -- mpv playlist-move moves index1 before index2
    local dest = delta < 0 and target or (target + 1)
    mp.commandv('playlist-move', tostring(item.pos), tostring(dest))
    rebuild_items(target)
    update_hover()
    render()
end

local function move_selected(delta)
    move_index(state.cursor, delta)
end

local function reverse_playlist()
    local last = mp.get_property_number('playlist-count', 0) - 1
    -- Move each remaining tail entry into the next position at the front.
    for destination = 0, last - 1 do
        if not mp.commandv('playlist-move', last, destination) then break end
    end
    rebuild_items()
    render()
end

local function bind_key(key, name, fn, flags)
    local id = 'dfs_pl_' .. name
    state.binds[#state.binds + 1] = id
    mp.add_forced_key_binding(key, id, fn, flags)
end

local function clear_binds()
    for _, id in ipairs(state.binds) do
        mp.remove_key_binding(id)
    end
    state.binds = {}
end

local function append_query(ch)
    if not ch or ch == '' then return end
    if ch:byte(1) < 32 then return end
    state.query = state.query .. ch
    rebuild_items()
    render()
end

local function backspace_query()
    if state.query == '' then return end
    -- UTF-8 safe single codepoint removal
    state.query = state.query:gsub('[%z\1-\127\194-\244][\128-\191]*$', '')
    rebuild_items()
    render()
end

local function install_binds()
    clear_binds()
    bind_key('ESC', 'esc', function()
        if state.query ~= '' then
            state.query = ''
            rebuild_items()
            render()
        else
            close_drawer()
        end
    end)
    bind_key('ENTER', 'enter', function() play_index(state.cursor, false) end)
    bind_key('KP_ENTER', 'kp_enter', function() play_index(state.cursor, false) end)
    bind_key('Alt+ENTER', 'alt_enter', function() play_index(state.cursor, true) end)
    bind_key('UP', 'up', function()
        if #state.items > 0 then state.cursor = math.max(1, state.cursor - 1); ensure_cursor_visible(); render() end
    end, {repeatable = true})
    bind_key('DOWN', 'down', function()
        if #state.items > 0 then state.cursor = math.min(#state.items, state.cursor + 1); ensure_cursor_visible(); render() end
    end, {repeatable = true})
    bind_key('PGUP', 'pgup', function()
        if #state.items > 0 then state.cursor = math.max(1, state.cursor - options.max_rows); ensure_cursor_visible(); render() end
    end, {repeatable = true})
    bind_key('PGDWN', 'pgdwn', function()
        if #state.items > 0 then state.cursor = math.min(#state.items, state.cursor + options.max_rows); ensure_cursor_visible(); render() end
    end, {repeatable = true})
    bind_key('HOME', 'home', function()
        if #state.items > 0 then state.cursor = 1; ensure_cursor_visible(); render() end
    end)
    bind_key('END', 'end_key', function()
        if #state.items > 0 then state.cursor = #state.items; ensure_cursor_visible(); render() end
    end)
    bind_key('Ctrl+UP', 'move_up', function() move_selected(-1) end, {repeatable = true})
    bind_key('Ctrl+DOWN', 'move_down', function() move_selected(1) end, {repeatable = true})
    bind_key('DEL', 'del', function() remove_index(state.cursor) end)
    bind_key('BS', 'bs', backspace_query, {repeatable = true})
    bind_key('Ctrl+BS', 'ctrl_bs', function()
        if state.query ~= '' then state.query = ''; rebuild_items(); render() end
    end)
    bind_key('WHEEL_UP', 'wheel_up', function()
        state.scroll = state.scroll - 3
        clamp_scroll()
        update_hover()
        render()
    end)
    bind_key('WHEEL_DOWN', 'wheel_down', function()
        state.scroll = state.scroll + 3
        clamp_scroll()
        update_hover()
        render()
    end)
    bind_key('MBTN_LEFT', 'click', function(info)
        if info.event == 'up' then return end
        local pos = mp.get_property_native('mouse-pos')
        if not pos or not pos.x or not pos.y then close_drawer(); return end
        local zone, idx = hit_test(pos.x, pos.y)
        if zone == 'outside' or zone == 'close' then
            close_drawer()
        elseif zone == 'autoplay' then
            autoplay.toggle()
            render()
        elseif zone == 'reverse' then
            reverse_playlist()
        elseif zone == 'extensions' then
            state.show_extensions = not state.show_extensions
            render()
        elseif zone == 'audio' then
            media.toggle()
            rebuild_items()
            render()
        elseif zone == 'up' then
            move_index(idx, -1)
        elseif zone == 'down' then
            move_index(idx, 1)
        elseif zone == 'remove' then
            remove_index(idx)
        elseif zone == 'row' then
            state.cursor = idx
            play_index(idx, true)
        end
    end, {complex = true})
    -- Rapid drawer clicks must not reach the player's fullscreen shortcut.
    bind_key('MBTN_LEFT_DBL', 'double_click', function() end)
    bind_key('Alt+MBTN_LEFT', 'alt_click', function(info)
        if info.event == 'up' then return end
        local pos = mp.get_property_native('mouse-pos')
        if not pos or not pos.x or not pos.y then return end
        local zone, idx = hit_test(pos.x, pos.y)
        if zone == 'row' then
            state.cursor = idx
            play_index(idx, true)
        end
    end, {complex = true})
    bind_key('MBTN_RIGHT', 'rclick', function(info)
        if info.event == 'up' then return end
        close_drawer()
    end, {complex = true})
    bind_key('any_unicode', 'unicode', function(info)
        if info.event == 'up' then return end
        if info.key_text and info.key_text ~= '' then
            if autoplay.handle_text(info.key_text) then return end
            -- Let P toggle the drawer closed when no search query has been started yet
            if state.query == '' and (info.key_text == 'p' or info.key_text == 'P') then
                close_drawer()
                return
            end
            append_query(info.key_text)
        end
    end, {repeatable = true, complex = true})
    for d = 0, 9 do
        local digit = tostring(d)
        bind_key('KP' .. digit, 'kp_' .. digit, function() append_query(digit) end, {repeatable = true})
    end
end

open_drawer = function()
    if state.open then return end
    mp.commandv('script-message-to', 'uosc', 'close-menu')
    mp.commandv('script-message-to', 'uosc', 'disable-elements', 'dfs-playlist', 'volume')
    state.open = true
    state.query = ''
    state.hover_row, state.hover_action, state.hover_header = nil, nil, nil
    rebuild_items()
    install_binds()
    update_button()
    update_hover()
    render()
    mp.set_property_native('user-data/dfreel/playlist-open', true)
end

close_drawer = function()
    if not state.open then return end
    state.open = false
    state.query = ''
    state.geom = nil
    state.hover_row, state.hover_action, state.hover_header = nil, nil, nil
    clear_binds()
    overlay:remove()
    mp.set_property_native('user-data/dfreel/playlist-open', false)
    mp.commandv('script-message-to', 'uosc', 'disable-elements', 'dfs-playlist', '')
    update_button()
end

local function toggle_drawer()
    if state.open then close_drawer() else open_drawer() end
end

mp.add_key_binding(nil, 'toggle', toggle_drawer)
mp.add_key_binding(nil, 'open', open_drawer)
mp.add_key_binding(nil, 'close', close_drawer)

mp.observe_property('playlist', 'native', function()
    update_button()
    if state.open then
        rebuild_items()
        render()
    end
end)
mp.register_event('file-loaded', function()
    media.file_loaded()
    if state.open then
        rebuild_items()
        render()
    end
end)
mp.observe_property('playlist-pos', 'number', function()
    if state.open then
        rebuild_items()
        render()
    end
end)
mp.observe_property('osd-dimensions', 'native', function()
    if state.open then render() end
end)
mp.observe_property('user-data/dfreel/playlist-end-inset', 'number', function(_, inset)
    state.end_inset = inset or 0
    if state.open then render() end
end)
mp.observe_property('fullscreen', 'bool', function()
    if state.open then render() end
end)
mp.observe_property('window-maximized', 'bool', function()
    if state.open then render() end
end)
mp.observe_property('mouse-pos', 'native', function()
    if state.open then update_hover() end
end)
mp.observe_property('user-data/uosc/menu/type', 'native', function(_, menu_type)
    if state.open and type(menu_type) == 'string' then
        close_drawer()
    end
end)

mp.register_event('shutdown', close_drawer)

mp.add_timeout(0.1, function()
    mp.commandv('script-message-to', 'uosc', 'overwrite-binding', 'playlist', 'script-binding dfs_playlist/toggle')
    mp.commandv('script-message-to', 'uosc', 'overwrite-binding', 'items', 'script-binding dfs_playlist/toggle')
    update_button()
end)
