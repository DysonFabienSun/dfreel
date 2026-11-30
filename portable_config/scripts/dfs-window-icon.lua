local mp = require 'mp'
local utils = require 'mp.utils'
local common = dofile(mp.find_config_file('script-modules/dfs_common.lua'))

local ok_ffi, ffi = pcall(require, 'ffi')
if not ok_ffi or ffi.os ~= 'Windows' then return end

local icon_path = common.tool('assets/dfreel.ico')
local info = utils.file_info(icon_path)
if not info or not info.is_file then return end

ffi.cdef[[
int MultiByteToWideChar(uint32_t CodePage, uint32_t dwFlags, const char* lpMultiByteStr,
    int cbMultiByte, uint16_t* lpWideCharStr, int cchWideChar);
int GetSystemMetrics(int nIndex);
void* LoadImageW(void* hInst, const uint16_t* name, uint32_t type, int cx, int cy, uint32_t fuLoad);
intptr_t SendMessageW(void* hWnd, uint32_t Msg, uintptr_t wParam, intptr_t lParam);
intptr_t SetClassLongPtrW(void* hWnd, int nIndex, intptr_t dwNewLong);
int DestroyIcon(void* hIcon);
]]

local kernel32 = ffi.load('kernel32')
local user32 = ffi.load('user32')

local CP_UTF8 = 65001
local IMAGE_ICON = 1
local LR_LOADFROMFILE = 0x00000010
local WM_SETICON = 0x0080
local ICON_SMALL = 0
local ICON_BIG = 1
local SM_CXSMICON = 49
local SM_CYSMICON = 50
local GCLP_HICON = -14
local GCLP_HICONSM = -34

local function utf8_to_wide(str)
    local needed = kernel32.MultiByteToWideChar(CP_UTF8, 0, str, -1, nil, 0)
    if needed <= 0 then return nil end
    local buf = ffi.new('uint16_t[?]', needed)
    if kernel32.MultiByteToWideChar(CP_UTF8, 0, str, -1, buf, needed) <= 0 then return nil end
    return buf
end

local wide_path = utf8_to_wide(icon_path)
if not wide_path then return end

local sm_w = math.max(16, user32.GetSystemMetrics(SM_CXSMICON))
local sm_h = math.max(16, user32.GetSystemMetrics(SM_CYSMICON))
local hicon_big = user32.LoadImageW(nil, wide_path, IMAGE_ICON, 256, 256, LR_LOADFROMFILE)
local hicon_small = user32.LoadImageW(nil, wide_path, IMAGE_ICON, sm_w, sm_h, LR_LOADFROMFILE)

local applied_wid = nil

local function apply_window_icon(_, wid)
    if type(wid) ~= 'number' or wid <= 0 or wid == applied_wid then return end
    local hwnd = ffi.cast('void*', ffi.cast('uintptr_t', wid))
    if hicon_big ~= nil then
        user32.SetClassLongPtrW(hwnd, GCLP_HICON, ffi.cast('intptr_t', hicon_big))
        user32.SendMessageW(hwnd, WM_SETICON, ICON_BIG, ffi.cast('intptr_t', hicon_big))
    end
    if hicon_small ~= nil then
        user32.SetClassLongPtrW(hwnd, GCLP_HICONSM, ffi.cast('intptr_t', hicon_small))
        user32.SendMessageW(hwnd, WM_SETICON, ICON_SMALL, ffi.cast('intptr_t', hicon_small))
    end
    applied_wid = wid
end

mp.observe_property('window-id', 'native', apply_window_icon)

mp.register_event('shutdown', function()
    if hicon_big ~= nil then
        user32.DestroyIcon(hicon_big)
        hicon_big = nil
    end
    if hicon_small ~= nil then
        user32.DestroyIcon(hicon_small)
        hicon_small = nil
    end
end)
