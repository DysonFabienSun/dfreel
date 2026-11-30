local mp = require 'mp'
local utils = require 'mp.utils'
local M = {}
local sequence = 0
local root = utils.split_path(mp.command_native({'expand-path', '~~/'}):gsub('[\\/]+$', ''))

function M.tool(name)
    return utils.join_path(root, name)
end

function M.local_file()
    local path = mp.get_property('path')
    if not path or path:match('^%a[%w+.-]*://') then return end
    path = utils.join_path(mp.get_property('working-directory', ''), path)
    local info = utils.file_info(path)
    if info and info.is_file then return path end
end

function M.unique()
    sequence = sequence + 1
    return os.date('%Y%m%d-%H%M%S') .. '-' .. utils.getpid() .. '-' .. sequence
end

function M.scratch(extension)
    return M.tool('cache/' .. extension .. '-' .. M.unique() .. '.' .. extension)
end

function M.run(args, callback)
    return mp.command_native_async({
        name='subprocess', args=args, playback_only=false,
        capture_stdout=true, capture_stderr=true,
    }, function(success, result, err)
        if callback then
            callback(success and result.status == 0,
                result and result.stdout or '',
                result and (result.stderr ~= '' and result.stderr or result.error_string) or err)
        end
    end)
end

function M.windows(action, value, callback, destination)
    local args = {'powershell.exe', '-NoProfile', '-STA', '-File',
        M.tool('setup/windows-media.ps1'), action, value or ''}
    if destination then args[#args+1] = destination end
    return M.run(args, callback)
end

function M.notify_failure(label, detail)
    mp.msg.error(label .. ': ' .. tostring(detail))
    mp.osd_message(label .. ' · see mpv log', 4)
end

function M.menu(data, update)
    mp.commandv('script-message-to', 'uosc', update and 'update-menu' or 'open-menu', utils.format_json(data))
end

function M.button(name, data)
    mp.commandv('script-message-to', 'uosc', 'set-button', name, utils.format_json(data))
    local property = 'user-data/dfreel/hidden-buttons/' .. name
    local hidden = data.hide == true
    if hidden ~= mp.get_property_bool(property, false) then
        mp.set_property_bool(property, hidden)
    end
end

function M.binding(name)
    return {'script-binding', mp.get_script_name() .. '/' .. name}
end

return M
