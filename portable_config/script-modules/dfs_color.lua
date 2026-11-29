local M = {}

function M.nvidia_filename(path)
    local name = (path or ''):match('[^/\\]+$') or ''
    name = name:lower():gsub('_%d+%.mp4$', '.mp4'):gsub('%.dvr%.mp4$', '.mp4')
    local date, h, m, s = name:match('^.*%S +(%d+%.%d%d%.%d+) +%- +(%d%d)%.(%d%d)%.(%d%d)%.%d+%.mp4$')
    if not date or tonumber(h) > 23 or tonumber(m) > 59 or tonumber(s) > 59 then return false end
    local y, month, day = date:match('^(%d%d%d%d)%.(%d%d)%.(%d%d)$')
    if not y then day, month, y = date:match('^(%d%d)%.(%d%d)%.(%d%d%d%d)$') end
    y, month, day = tonumber(y), tonumber(month), tonumber(day)
    if not y or y < 1 or month < 1 or month > 12 or day < 1 then return false end
    local leap = y % 4 == 0 and (y % 100 ~= 0 or y % 400 == 0)
    local days = {31, leap and 29 or 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31}
    return day <= days[month]
end

function M.range(policy, path, nvidia)
    if policy == 'limited' or policy == 'full' then return policy end
    if policy == 'automatic' and nvidia and M.nvidia_filename(path) then return 'limited' end
    return 'metadata'
end

function M.device(mapping)
    return mapping == 'hable' and {} or {'-init_hw_device', 'vulkan=dfreel', '-filter_hw_device', 'dfreel'}
end

function M.sdr_filter(mapping, range)
    local prefix = range ~= 'metadata' and ('setparams=range=' .. range .. ',') or ''
    if mapping == 'hable' then
        return prefix .. 'zscale=t=linear:npl=100,format=gbrpf32le,zscale=p=bt709,'
            .. 'tonemap=hable:desat=0,zscale=t=bt709:m=bt709:r=tv,format=yuv420p'
    end
    return prefix .. 'format=yuv420p10le,hwupload,'
        .. 'libplacebo=colorspace=bt709:color_primaries=bt709:color_trc=bt709:range=tv:'
        .. 'format=yuv420p:tonemapping=bt.2390:gamut_mode=perceptual:peak_detect=1:'
        .. 'smoothing_period=100:scene_threshold_low=5.5:scene_threshold_high=10:'
        .. 'percentile=99.995:contrast_recovery=0.3:contrast_smoothness=3.5:'
        .. 'inverse_tonemapping=0:deband=0:dithering=blue:dither_temporal=0,hwdownload,format=yuv420p'
end

return M
