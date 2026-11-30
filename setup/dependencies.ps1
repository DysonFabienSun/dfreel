function Get-VerifiedDependency {
    param($Dependency, [string]$Cache)
    $PSNativeCommandUseErrorActionPreference = $false
    $upstream = [uri]$Dependency.url
    $uris = @($upstream)
    if ($Dependency.mirror_url) { $uris = @([uri]$Dependency.mirror_url, $upstream) }
    if (($uris | Where-Object Scheme -NE 'https') -or $Dependency.sha256 -notmatch '^[a-f0-9]{64}$') {
        throw "Invalid dependency entry for $($Dependency.name)"
    }
    $name = [IO.Path]::GetFileName($upstream.AbsolutePath)
    if ($Dependency.cache_name) { $name = $Dependency.cache_name }
    if ($name -notmatch '^[a-zA-Z0-9][a-zA-Z0-9._-]*$') { throw "Invalid dependency cache name: $name" }
    $path = Join-Path $Cache $name
    if (Test-Path -LiteralPath $path) {
        if ((Get-FileHash -LiteralPath $path).Hash -ne $Dependency.sha256) {
            throw "Checksum mismatch. Remove the invalid cache file and retry: $path"
        }
        return $path
    }
    $partial = "$path.partial"
    try {
        foreach ($uri in $uris) {
            & curl.exe --fail --location --silent --show-error --retry 2 --output $partial $uri.AbsoluteUri
            if ($LASTEXITCODE -ne 0) { continue }
            if ((Get-FileHash -LiteralPath $partial).Hash -ne $Dependency.sha256) {
                throw "Downloaded checksum mismatch: $name"
            }
            Move-Item -LiteralPath $partial -Destination $path
            return $path
        }
        throw "Download failed: $name"
    } finally {
        if (Test-Path -LiteralPath $partial) { Remove-Item -LiteralPath $partial }
    }
}

function Install-VerifiedDependency {
    param($Dependency, [string]$Archive, [string]$Stage, [string]$Root, [switch]$ReleasePayload)
    $source = Join-Path $Stage $Dependency.name
    New-Item -ItemType Directory -Path $source | Out-Null
    if ([IO.Path]::GetExtension($Archive) -in '.zip', '.7z') {
        & tar.exe -xf $Archive -C $source
        if ($LASTEXITCODE -ne 0) { throw "Extraction failed: $Archive" }
    } else {
        Copy-Item -LiteralPath $Archive -Destination $source
    }
    $members = @($Dependency.install.PSObject.Properties)
    if ($ReleasePayload -and $Dependency.release_install) {
        $members += @($Dependency.release_install.PSObject.Properties)
    }
    foreach ($member in $members) {
        if (!(Test-Path -LiteralPath (Join-Path $source $member.Name))) {
            throw "Missing verified archive member: $($member.Name)"
        }
    }
    foreach ($member in $members) {
        $destination = Join-Path $Root $member.Value
        $parent = Split-Path -Parent $destination
        New-Item -ItemType Directory -Force -Path $parent | Out-Null
        $inputPath = Join-Path $source $member.Name
        if (Test-Path -LiteralPath $inputPath -PathType Container) {
            # Replace only the designated vendor tree to remove stale release files.
            $vendorRoot = Join-Path $Root 'portable_config/scripts/uosc'
            if ([IO.Path]::GetFullPath($destination) -ne [IO.Path]::GetFullPath($vendorRoot)) {
                throw "Unexpected vendor directory: $destination"
            }
            if (Test-Path -LiteralPath $vendorRoot) {
                $vendorItem = Get-Item -LiteralPath $vendorRoot -Force
                if ($vendorItem.Attributes -band [IO.FileAttributes]::ReparsePoint) {
                    throw "Vendor directory is a reparse point: $vendorRoot"
                }
                Remove-Item -LiteralPath $vendorRoot -Recurse -Force
            }
        }
        Copy-Item -LiteralPath $inputPath -Destination $destination -Recurse -Force
    }
}
