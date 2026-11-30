local mp = require 'mp'
local utils = require 'mp.utils'
local common = dofile(mp.find_config_file('script-modules/dfs_common.lua'))

local M = {}
local audio_extensions = {}
for ext in ('aac ac3 aiff ape au dsf dts flac m4a mka mp3 mp4a oga ogg opus spx tak tta wav weba wma wv'):gmatch('%S+') do
    audio_extensions[ext] = true
end
local video_extensions = {}
for ext in ('3g2 3gp asf avi f4v flv h264 h265 m2ts m4v mj2 mkv mov mp4 mp4v mpeg mpg ogm ogv rm rmvb ts vob webm wmv y4m'):gmatch('%S+') do
    video_extensions[ext] = true
end

local mode
local scanned = {}
local added_audio = {}

local function path_key(path)
    if mp.get_property('platform') == 'windows' then
        return path:gsub('/', '\\'):lower()
    end
    return path
end

local function sort_key(name)
    return name:lower():gsub('%d+', function(digits)
        local number = digits:gsub('^0+', '')
        return ('%03d%s'):format(#number, number)
    end)
end

local function include_siblings()
    local path = common.local_file()
    if not path then return end
    local dir = utils.split_path(path)
    local playlist = mp.get_property_native('playlist', {})
    if #playlist == 0 then return end

    local cwd = mp.get_property('working-directory', '')
    local present, managed = {}, {}
    local positions = {}
    for i, entry in ipairs(playlist) do
        if entry.filename:match('^%a[%w+.-]*://') then return end
        local absolute = utils.join_path(cwd, entry.filename)
        local entry_dir, name = utils.split_path(absolute)
        -- Keep playlists assembled from several folders intact.
        if path_key(entry_dir) ~= path_key(dir) then return end
        present[path_key(name)] = true
        positions[i] = sort_key(name)
        if added_audio[entry.id] then managed[entry.id] = true end
    end
    added_audio = managed

    local candidates = {}
    for _, name in ipairs(utils.readdir(dir, 'files') or {}) do
        local ext = name:lower():match('%.([^%.]+)$')
        local audio = audio_extensions[ext]
        -- A standalone audio file has no video siblings from upstream autoload.
        if name:sub(1, 1) ~= '.' and not present[path_key(name)]
            and (audio or (#playlist == 1 and video_extensions[ext])) then
            candidates[#candidates + 1] = {name = name, key = sort_key(name), audio = audio}
        end
    end
    table.sort(candidates, function(a, b)
        return a.key == b.key and a.name < b.name or a.key < b.key
    end)

    local next_existing, count = 1, #playlist
    for _, candidate in ipairs(candidates) do
        while positions[next_existing] and positions[next_existing] <= candidate.key do
            next_existing = next_existing + 1
        end
        if mp.commandv('loadfile', utils.join_path(dir, candidate.name), 'append') then
            local id = mp.get_property_number('playlist/' .. count .. '/id')
            if id and candidate.audio then added_audio[id] = true end
            local insert_at = next_existing - 1 + count - #playlist
            if insert_at < count then mp.commandv('playlist-move', count, insert_at) end
            count = count + 1
        end
    end

    scanned = {}
    for _, entry in ipairs(mp.get_property_native('playlist', {})) do
        scanned[entry.id] = true
    end
end

local function remove_added_audio()
    if not next(added_audio) then return end
    local playlist = mp.get_property_native('playlist', {})
    local current = mp.get_property_number('playlist-pos', -1)
    local retained = {}
    for i = #playlist, 1, -1 do
        local id = playlist[i].id
        if added_audio[id] then
            -- Let the current track finish before removing it from the queue.
            if i - 1 == current or not mp.commandv('playlist-remove', i - 1) then
                retained[id] = true
            end
        end
    end
    added_audio = retained
end

function M.enabled()
    return mode == true
end

function M.file_loaded()
    if mode == false then
        remove_added_audio()
        return
    end
    if mode == nil then
        local has_audio = false
        for _, track in ipairs(mp.get_property_native('track-list', {})) do
            if track.type == 'video' and not track.image and not track.albumart then return end
            if track.type == 'audio' then has_audio = true end
        end
        if not has_audio then return end
        mode = true
    end
    local pos = mp.get_property_number('playlist-pos', -1)
    local id = mp.get_property_number('playlist/' .. pos .. '/id')
    if not scanned[id] then include_siblings() end
end

function M.toggle()
    mode = not mode
    if mode then
        include_siblings()
    else
        remove_added_audio()
        scanned = {}
    end
end

return M
