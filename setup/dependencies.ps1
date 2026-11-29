function Get-VerifiedDependency {
    param($Dependency, [string]$Cache)
    $uri = [uri]$Dependency.url
    if ($uri.Scheme -ne 'https' -or $Dependency.sha256 -notmatch '^[a-f0-9]{64}$') {
        throw "Invalid dependency entry for $($Dependency.name)"
    }
    $name = [IO.Path]::GetFileName($uri.AbsolutePath)
    $path = Join-Path $Cache $name
    if (Test-Path -LiteralPath $path) {
        if ((Get-FileHash -LiteralPath $path).Hash -ne $Dependency.sha256) {
            throw "Checksum mismatch. Remove the invalid cache file and retry: $path"
        }
        return $path
    }
    $partial = "$path.partial"
    try {
        & curl.exe --fail --location --silent --show-error --retry 2 --output $partial $uri.AbsoluteUri
        if ($LASTEXITCODE -ne 0) { throw "Download failed: $name" }
        if ((Get-FileHash -LiteralPath $partial).Hash -ne $Dependency.sha256) {
            throw "Downloaded checksum mismatch: $name"
        }
        Move-Item -LiteralPath $partial -Destination $path
    } finally {
        if (Test-Path -LiteralPath $partial) { Remove-Item -LiteralPath $partial }
    }
    return $path
}

function Install-VerifiedDependency {
    param($Dependency, [string]$Archive, [string]$Stage, [string]$Root)
    $source = Join-Path $Stage $Dependency.name
    New-Item -ItemType Directory -Path $source | Out-Null
    if ([IO.Path]::GetExtension($Archive) -in '.zip', '.7z') {
        & tar.exe -xf $Archive -C $source
        if ($LASTEXITCODE -ne 0) { throw "Extraction failed: $Archive" }
    } else {
        Copy-Item -LiteralPath $Archive -Destination $source
    }
    foreach ($relative in $Dependency.install.PSObject.Properties.Name) {
        if (!(Test-Path -LiteralPath (Join-Path $source $relative))) {
            throw "Missing verified archive member: $relative"
        }
    }
    foreach ($member in $Dependency.install.PSObject.Properties) {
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
