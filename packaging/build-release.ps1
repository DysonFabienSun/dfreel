[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidatePattern('^[0-9]+\.[0-9]+\.[0-9]+$')][string]$Version,
    [Parameter(Mandatory)][string]$IsccPath,
    [string]$CacheDirectory = (Join-Path $PSScriptRoot '../cache'),
    [string]$OutputDirectory = (Join-Path $PSScriptRoot '../cache/releases'),
    [switch]$NoProxy
)

$ErrorActionPreference = 'Stop'
$root = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).ProviderPath
$compiler = (Resolve-Path -LiteralPath $IsccPath).ProviderPath
$output = (New-Item -ItemType Directory -Path $OutputDirectory -Force).FullName
$stageParent = (New-Item -ItemType Directory -Path (Join-Path $root 'cache') -Force).FullName
$stageParent = (Resolve-Path -LiteralPath $stageParent).ProviderPath.TrimEnd('\') + '\'
$stage = Join-Path $stageParent ('release-' + [guid]::NewGuid().ToString('N'))
$payload = Join-Path $stage 'DFReel'
$baseName = "DFReel-v$Version-Windows-x64"
$zip = Join-Path $stage "$baseName.zip"
$installer = Join-Path $stage "$baseName-Setup.exe"
$checksums = Join-Path $stage 'SHA256SUMS.txt'

try {
    $configFiles = git -C $root ls-files -- portable_config
    if ($LASTEXITCODE -ne 0 -or !$configFiles) { throw 'Cannot list tracked portable configuration.' }
    $files = @($configFiles) + @(
        'assets/dfreel.ico'
        'LICENSE'
        'setup/register-file-assoc.ps1'
        'setup/unregister-file-assoc.ps1'
        'setup/windows-associations.ps1'
    )
    foreach ($file in $files) {
        $destination = Join-Path $payload $file
        New-Item -ItemType Directory -Path (Split-Path -Parent $destination) -Force | Out-Null
        Copy-Item -LiteralPath (Join-Path $root $file) -Destination $destination
    }

    & (Join-Path $root 'setup-player.ps1') -CacheDirectory $CacheDirectory -InstallRoot $payload -NoProxy:$NoProxy -ReleasePayload
    Copy-Item -LiteralPath (Join-Path $root 'setup/dependencies.json') -Destination (Join-Path $payload 'licenses/dependencies.json')
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'THIRD-PARTY-NOTICES.txt') -Destination $payload
    . (Join-Path $root 'setup/windows-associations.ps1')
    Build-DFReelLauncher $payload

    Add-Type -AssemblyName System.IO.Compression.FileSystem
    [IO.Compression.ZipFile]::CreateFromDirectory($payload, $zip)
    & $compiler "/DAppVersion=$Version" "/DPayloadDir=$payload" "/O$stage" "/F$baseName-Setup" (Join-Path $PSScriptRoot 'DFReel.iss')
    if ($LASTEXITCODE -ne 0 -or !(Test-Path -LiteralPath $installer -PathType Leaf)) {
        throw 'Inno Setup did not produce the release installer.'
    }

    $zip, $installer | Get-FileHash -Algorithm SHA256 | ForEach-Object {
        '{0}  {1}' -f $_.Hash.ToLowerInvariant(), (Split-Path -Leaf $_.Path)
    } | Set-Content -LiteralPath $checksums -Encoding ascii

    Copy-Item -LiteralPath $zip, $installer, $checksums -Destination $output -Force
    Write-Host "DFReel release packages are in $output"
} finally {
    if (Test-Path -LiteralPath $stage) {
        $resolved = (Resolve-Path -LiteralPath $stage).ProviderPath
        if (!$resolved.StartsWith($stageParent, [StringComparison]::OrdinalIgnoreCase)) {
            throw "Unexpected release staging path: $resolved"
        }
        Remove-Item -LiteralPath $resolved -Recurse -Force
    }
}
