local mp = require 'mp'
local common = dofile(mp.find_config_file('script-modules/dfs_common.lua'))

local bitmap_id, bitmap_size = 41, 662
local prompt = mp.create_osd_overlay('ass-events')
local raw_path, bitmap_ready, bitmap_visible
local artwork = mp.find_config_file('assets/dfs-idle.png')

local function clear()
    if bitmap_visible then
        mp.commandv('overlay-remove', bitmap_id)
        bitmap_visible = false
    end
    prompt:remove()
end

local function render()
    local size = mp.get_property_native('osd-dimensions')
    if not size or size.w <= 0 or size.h <= 0
        or not mp.get_property_bool('idle-active')
        or mp.get_property_bool('user-data/dfreel/playlist-open')
        or type(mp.get_property_native('user-data/uosc/menu/type')) == 'string'
        or mp.get_property_bool('user-data/mpv/console/open') then
        clear()
        return
    end

    local w, h = size.w, size.h
    if bitmap_ready then
        local side = math.min(w, h)
        local _, err = mp.command_native({
            name='overlay-add', id=bitmap_id, x=math.floor((w - side) / 2),
            y=math.floor((h - side) / 2), file=raw_path, offset=0, fmt='bgra',
            w=bitmap_size, h=bitmap_size, stride=4 * bitmap_size, dw=side, dh=side,
        })
        if err then
            bitmap_ready = false
            mp.msg.warn('Idle artwork could not be displayed: ' .. tostring(err))
        else
            bitmap_visible = true
        end
    end

    prompt.res_x, prompt.res_y = w, h
    local font_size = math.floor(math.min(72, h * 0.09, w * 0.049))
    prompt.data = string.format(
        [[{\an5\pos(%.1f,%.1f)\fnSegoe UI\b700\fs%d\bord%.1f\shad0\1c&HFFFFFF&\3c&H000000&}Drop files or URLs to play here]],
        w / 2, h * 0.52, font_size, math.max(1, font_size * 0.07))
    prompt:update()
end

local function update()
    if artwork and not raw_path and mp.get_property_bool('idle-active') then
        raw_path = common.scratch('bgra')
        -- The supplied artwork is opaque. Scale all BGRA channels to premultiply its alpha.
        local filter = ('scale=%d:%d,format=bgra,colorchannelmixer=rr=0.28:gg=0.28:bb=0.28:aa=0.28')
            :format(bitmap_size, bitmap_size)
        common.run({common.tool('ffmpeg.exe'), '-v', 'error', '-nostdin', '-y', '-i', artwork,
            '-frames:v', '1', '-vf', filter, '-f', 'rawvideo', '-pix_fmt', 'bgra', raw_path},
            function(ok, _, err)
                bitmap_ready = ok
                if not ok then mp.msg.warn('Idle artwork could not be decoded: ' .. tostring(err)) end
                render()
            end)
    end
    render()
end

mp.observe_property('idle-active', 'bool', update)
mp.observe_property('osd-dimensions', 'native', render)
mp.observe_property('user-data/dfreel/playlist-open', 'bool', render)
mp.observe_property('user-data/uosc/menu/type', 'native', render)
mp.observe_property('user-data/mpv/console/open', 'bool', render)
mp.register_event('start-file', clear)
mp.register_event('shutdown', function()
    clear()
    if raw_path then os.remove(raw_path) end
end)
