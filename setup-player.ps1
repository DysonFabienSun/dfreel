[CmdletBinding()]
param([switch]$NoProxy)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'setup/dependencies.ps1')
$manifest = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'setup/dependencies.json') -Raw | ConvertFrom-Json
if ($manifest.schema_version -ne 1) { throw 'Unsupported dependency manifest version.' }

$cache = Join-Path $PSScriptRoot 'cache'
New-Item -ItemType Directory -Force -Path $cache | Out-Null
$lock = [IO.File]::Open((Join-Path $cache 'setup.lock'), 'OpenOrCreate', 'ReadWrite', 'None')
try {
    $archives = @{}
    if (!$NoProxy -and !(Get-Command proxyon -ErrorAction SilentlyContinue) -and
        (Test-Path -LiteralPath $PROFILE)) {
        . $PROFILE
    }
    $useProxy = !$NoProxy -and (Get-Command proxyon -ErrorAction SilentlyContinue) -and
        (Get-Command proxyoff -ErrorAction SilentlyContinue)
    try {
        if ($useProxy) { proxyon }
        foreach ($dependency in $manifest.dependencies) {
            $archives[$dependency.name] = Get-VerifiedDependency $dependency $cache
        }
    } finally {
        if ($useProxy) { proxyoff }
    }
    $stage = Join-Path $cache ("setup-" + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $stage | Out-Null
    try {
        foreach ($dependency in $manifest.dependencies) {
            Install-VerifiedDependency $dependency $archives[$dependency.name] $stage $PSScriptRoot
        }
    } finally {
        $resolvedStage = (Resolve-Path -LiteralPath $stage).ProviderPath
        $resolvedCache = (Resolve-Path -LiteralPath $cache).ProviderPath + [IO.Path]::DirectorySeparatorChar
        if (!$resolvedStage.StartsWith($resolvedCache, [StringComparison]::OrdinalIgnoreCase)) {
            throw "Unexpected setup staging path: $resolvedStage"
        }
        Remove-Item -LiteralPath $resolvedStage -Recurse -Force
    }
    Write-Host 'DFReel is ready. Run mpv.exe to open the player.'
} finally {
    $lock.Dispose()
}
