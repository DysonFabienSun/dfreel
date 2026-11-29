param(
    [Parameter(Mandatory)][ValidateSet('image','file','text','videos','save-frame','reveal','publish','delete')][string]$Action,
    [AllowEmptyString()][string]$Value,
    [string]$Destination
)
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
switch ($Action) {
    'videos' {
        $path = if ($Value) { $Value } else {
            Join-Path ([Environment]::GetFolderPath('MyVideos', 'DoNotVerify')) 'DFReel Shares'
        }
        [IO.Directory]::CreateDirectory($path).FullName
    }
    'save-frame' {
        $path = Join-Path ([Environment]::GetFolderPath('MyPictures', 'DoNotVerify')) 'DFReel Frames'
        [void][IO.Directory]::CreateDirectory($path)
        $destination = Join-Path $path ('DFReel-' + [IO.Path]::GetFileName($Value))
        [IO.File]::Copy($Value, $destination)
        [IO.File]::Delete($Value)
        $destination
    }
    'reveal' {
        Start-Process explorer.exe -ArgumentList ('/select,"{0}"' -f $Value)
    }
    'publish' { [IO.File]::Move($Value, $Destination) }
    'delete' { [IO.File]::Delete($Value) }
    default {
        Add-Type -AssemblyName System.Windows.Forms
        if ($Action -eq 'image') {
            $image = [Drawing.Image]::FromFile($Value)
            try { [Windows.Forms.Clipboard]::SetImage($image) } finally { $image.Dispose() }
            [IO.File]::Delete($Value)
        } elseif ($Action -eq 'file') {
            $paths = New-Object System.Collections.Specialized.StringCollection
            [void]$paths.Add($Value)
            [Windows.Forms.Clipboard]::SetFileDropList($paths)
        } else {
            [Windows.Forms.Clipboard]::SetText($Value)
        }
    }
}
