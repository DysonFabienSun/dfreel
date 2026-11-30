function Get-DFReelOpenCommand([string]$Root) {
    '"{0}" "%1"' -f (Join-Path $Root 'DFReel.exe')
}

function Build-DFReelLauncher([string]$Root) {
    $compiler = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
    if (!(Test-Path -LiteralPath $compiler -PathType Leaf)) { throw 'The Windows .NET Framework C# compiler is missing.' }

    $source = Join-Path $PSScriptRoot 'DFReelLauncher.cs'
    $icon = Join-Path $Root 'assets\dfreel.ico'
    $cache = Join-Path $Root 'cache'
    New-Item -ItemType Directory -Path $cache -Force | Out-Null
    $temporary = Join-Path $cache ('launcher-{0}.exe' -f [guid]::NewGuid())
    try {
        & $compiler /nologo /target:winexe /optimize+ /r:System.Web.Extensions.dll /r:System.Windows.Forms.dll "/win32icon:$icon" "/out:$temporary" $source
        if ($LASTEXITCODE -ne 0) { throw 'Failed to build the DFReel launcher.' }
        Move-Item -LiteralPath $temporary -Destination (Join-Path $Root 'DFReel.exe') -Force
    } finally {
        if (Test-Path -LiteralPath $temporary) { Remove-Item -LiteralPath $temporary }
    }
}

function Update-WindowsAssociations {
    if (-not ('DFReel.Associations' -as [type])) {
        Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;

namespace DFReel {
    public static class Associations {
        [DllImport("shell32.dll")]
        public static extern void SHChangeNotify(int eventId, uint flags, IntPtr item1, IntPtr item2);
    }
}
'@
    }
    [DFReel.Associations]::SHChangeNotify(0x08000000, 0, [IntPtr]::Zero, [IntPtr]::Zero)
}
