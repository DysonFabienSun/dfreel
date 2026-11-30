[CmdletBinding(SupportsShouldProcess)]
param([switch]$UsePrebuiltLauncher)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'windows-associations.ps1')
$root = Split-Path -Parent $PSScriptRoot
$player = Join-Path $root 'mpv.exe'
$iconFile = Join-Path $root 'assets\dfreel.ico'
if (!(Test-Path -LiteralPath $player -PathType Leaf)) { throw 'Run setup-player.ps1 first.' }
if (!(Test-Path -LiteralPath $iconFile -PathType Leaf)) { throw "Missing icon file: $iconFile" }
$software = 'HKCU:\Software'
$registered = Join-Path $software 'RegisteredApplications'
$classes = Join-Path $software 'Classes'
$progId = 'DFReel.Video'
$classKey = Join-Path $classes $progId
$application = Join-Path $classKey 'Application'
$capabilities = Join-Path $software 'DFReel\Capabilities'
$associations = Join-Path $capabilities 'FileAssociations'
$command = Join-Path $classes "$progId\shell\open\command"
$newWindowVerb = Join-Path $classKey 'shell\DFReelNewWindow'
$newWindowCommand = Join-Path $newWindowVerb 'command'
$icon = Join-Path $classes "$progId\DefaultIcon"
$playerIcon = '"{0}",0' -f $iconFile
if (!$PSCmdlet.ShouldProcess('Current user', 'Register DFReel in Windows Default Apps and Open With')) { return }
if ($UsePrebuiltLauncher) {
    if (!(Test-Path -LiteralPath (Join-Path $root 'DFReel.exe') -PathType Leaf)) { throw 'Missing bundled DFReel.exe.' }
} else {
    Build-DFReelLauncher $root
}

foreach ($key in $registered, $associations, $command, $newWindowCommand, $icon, $application) {
    if (!(Test-Path -LiteralPath $key)) { New-Item -Path $key -Force | Out-Null }
}
Set-Item -Path $classKey -Value 'DFReel'
Set-Item -Path $command -Value (Get-DFReelOpenCommand $root)
Set-Item -Path $newWindowVerb -Value 'Open in new DFReel window'
Set-Item -Path $newWindowCommand -Value ('"{0}" --new-window "%1"' -f (Join-Path $root 'DFReel.exe'))
Set-Item -Path $icon -Value $playerIcon
New-ItemProperty -Path $classKey -Name 'FriendlyAppName' -Value 'DFReel' -Force | Out-Null
New-ItemProperty -Path $application -Name 'ApplicationName' -Value 'DFReel' -Force | Out-Null
New-ItemProperty -Path $application -Name 'ApplicationIcon' -Value $playerIcon -Force | Out-Null
New-ItemProperty -Path $capabilities -Name 'ApplicationName' -Value 'DFReel' -Force | Out-Null
New-ItemProperty -Path $capabilities -Name 'ApplicationDescription' -Value 'Portable DFReel media player' -Force | Out-Null
New-ItemProperty -Path $capabilities -Name 'ApplicationIcon' -Value $playerIcon -Force | Out-Null
New-ItemProperty -Path $registered -Name 'DFReel' -Value 'Software\DFReel\Capabilities' -Force | Out-Null
$videoExtensions = '.mp4', '.mkv', '.mov', '.webm', '.avi', '.m4v', '.ts', '.mts', '.m2ts', '.wmv', '.mpg', '.mpeg', '.flv'
$audioExtensions = '.aac', '.ac3', '.aiff', '.ape', '.au', '.dsf', '.dts', '.flac', '.m4a', '.mka', '.mp3',
    '.mp4a', '.oga', '.ogg', '.opus', '.spx', '.tak', '.tta', '.wav', '.weba', '.wma', '.wv'
foreach ($extension in $videoExtensions + $audioExtensions) {
    New-ItemProperty -Path $associations -Name $extension -Value $progId -Force | Out-Null
    $openWith = Join-Path $classes "$extension\OpenWithProgids"
    if (!(Test-Path -LiteralPath $openWith)) { New-Item -Path $openWith -Force | Out-Null }
    New-ItemProperty -Path $openWith -Name $progId -Value '' -Force | Out-Null
}
Update-WindowsAssociations
Write-Host 'DFReel is registered. Choose it in Windows Default Apps to change defaults.'
