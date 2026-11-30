[CmdletBinding(SupportsShouldProcess)]
param([switch]$OnlyIfOwned)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'windows-associations.ps1')
$software = 'HKCU:\Software'
$application = Join-Path $software 'DFReel'
$registered = Join-Path $software 'RegisteredApplications'
$classes = Join-Path $software 'Classes'
$progId = 'DFReel.Video'
$classKey = Join-Path $classes $progId
$command = Join-Path $classKey 'shell\open\command'
$root = Split-Path -Parent $PSScriptRoot
$player = Join-Path $root 'mpv.exe'
$expectedCommands = (Get-DFReelOpenCommand $root), ('"{0}" -- "%1"' -f $player)
$commandExists = Test-Path -LiteralPath $command
$registeredCommand = if ($commandExists) { (Get-Item -LiteralPath $command).GetValue('') }
if ($OnlyIfOwned -and $registeredCommand -notin $expectedCommands) { return }
if ($commandExists -and $registeredCommand -notin $expectedCommands) {
    throw 'A different DFReel installation owns this registration.'
}
if (!$PSCmdlet.ShouldProcess('Current user', 'Remove DFReel registration')) { return }

$associations = Join-Path $application 'Capabilities\FileAssociations'
if (Test-Path -LiteralPath $associations) {
    $key = Get-Item -LiteralPath $associations
    foreach ($extension in $key.GetValueNames()) {
        if ($extension -match '^\.[a-z0-9]+$' -and $key.GetValue($extension) -eq $progId) {
            Remove-ItemProperty -LiteralPath (Join-Path $classes "$extension\OpenWithProgids") -Name $progId -ErrorAction SilentlyContinue
        }
    }
}
Remove-ItemProperty -LiteralPath $registered -Name 'DFReel' -ErrorAction SilentlyContinue
foreach ($key in $classKey, $application) {
    if (Test-Path -LiteralPath $key) {
        $resolved = (Resolve-Path -LiteralPath $key).ProviderPath
        if ($resolved -notin 'HKEY_CURRENT_USER\Software\Classes\DFReel.Video', 'HKEY_CURRENT_USER\Software\DFReel') {
            throw "Unexpected registration path: $resolved"
        }
        Remove-Item -LiteralPath $key -Recurse -Force
    }
}
Update-WindowsAssociations
Write-Host 'DFReel registration removed.'
