local mp = require 'mp'
local utils = require 'mp.utils'
local common = dofile(mp.find_config_file('script-modules/dfs_common.lua'))
local options = {accept_opens = true}
require('mp.options').read_options(options, 'dfs_shell')

if mp.get_property('platform') ~= 'windows' or not options.accept_opens
    or not utils.file_info(common.tool('DFReel.exe')) then return end

local function path_key(path)
    local normalized = mp.command_native({'normalize-path', path}) or path
    return normalized:gsub('/', '\\'):lower()
end

mp.register_script_message('open', function(path)
    local wanted = path_key(path)
    for index, entry in ipairs(mp.get_property_native('playlist', {})) do
        if path_key(entry.filename) == wanted then
            if index - 1 ~= mp.get_property_number('playlist-pos', -1) then
                mp.commandv('playlist-play-index', index - 1)
                mp.set_property_bool('pause', false)
            end
            return
        end
    end
    mp.commandv('loadfile', path, 'replace')
    mp.set_property_bool('pause', false)
end)

local function publish_pipe()
    if mp.get_property('options/input-ipc-server', '') == '' then
        mp.set_property('options/input-ipc-server', '\\\\.\\pipe\\dfreel-open-' .. utils.getpid())
    end
end

mp.register_event('file-loaded', publish_pipe)
mp.observe_property('idle-active', 'bool', function(_, idle)
    if idle and mp.get_property_number('playlist-count', 0) == 0 then publish_pipe() end
end)
