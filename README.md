# DFReel

DFReel is a portable Windows 11 mpv setup for everyday playback and raw gameplay captures.
It pairs uosc with D3D11 HDR playback, capture audio mixing, and quick clip exports.

![DFReel with an HDR clip in SDR preview, a seek thumbnail, and trim markers](assets/playback.png)

Demo frame from Artemis I, courtesy of [NASA Johnson](https://commons.wikimedia.org/wiki/File:Earth_rising_behind_the_Moon.jpg).

## Setup

Run from the DFReel folder on Windows 11 with an x86-64-v3 CPU.

```powershell
.\setup-player.ps1
.\mpv.exe
```

Setup pins and verifies mpv, FFmpeg, uosc, thumbfast, and autoload with SHA-256.
Use `-NoProxy` to skip the optional PowerShell profile proxy helpers.
Open a file with `Ctrl+O`, drop files or a folder onto the window, or pass a path or direct media URL to `mpv.exe`.
`Ctrl+L` opens a path or URL from the clipboard. Shift-drop appends to the playlist.

For Explorer integration, run `setup\register-file-assoc.ps1`, then choose DFReel in Windows Default Apps if desired.
`setup\unregister-file-assoc.ps1` removes the registration.

## Playback

- **HDR** uses the D3D11 swapchain and applies the limited-range override to matching NVIDIA HDR filenames. The HDR badge also exposes BT.2390, Hable, and manual input range.
- **Capture audio** mixes eligible mono and stereo stems. The mixer menu offers solo and custom track selections. Language conflicts, surround tracks, and commentary flags keep automatic mixing off.
- **Folder playback** fills the playlist with nearby videos in natural filename order. Press `P` or click the list icon near the bottom right to open the searchable playlist in the center of the player. Use `Ctrl+O` to browse folders. The upstream autoload script can add up to 5,000 neighbors on either side when a file opens.
- **Frames and highlights** capture the current rendered frame as SDR and jump to 40 seconds before the end of an instant replay.

The NVIDIA range policy, `amix` graph, and Share tone-mapping recipe come from [DFSorter](https://github.com/DysonFabienSun/dfsorter).

## Shortcuts

| Keys | Action |
| --- | --- |
| `Space`, `K`, click video | Play or pause |
| `←` / `→`, `J` / `L` | Seek 5 or 10 seconds |
| `Shift` + arrows, `Ctrl` + arrows | Seek 1 or 30 seconds |
| `,` / `.`, `0`–`9` | Step forward or backward one frame, or seek to 0%–90% |
| `↑` / `↓`, wheel, `M` | Change volume or mute |
| `F` / `F11`, double-click | Toggle fullscreen |
| `[` / `]`, `Page Up` / `Page Down` | Previous or next playlist item |
| `P` | Open the playlist |
| `Alt+A`, `Alt+H` | Cycle audio track mode or HDR mode |
| `G`, `Shift+End` | Jump to 40 seconds before the end |
| `I` / `O`, `\`, `\|` | Mark In or Out, clear range, toggle range loop |
| `Ctrl+S` | Open Trim and Share |
| `S`, `Ctrl+C` | Save an SDR PNG or copy the frame |
| `Ctrl+Shift+C`, `Ctrl+Shift+R` | Copy path and timestamp, or reveal file |
| `Ctrl+P`, `Tab` | Search keybinds or toggle playback stats |

## Trim and Share

Mark a range and choose native-resolution MP4, Web MP4, or lossless fast cut. With no marks, either MP4 preset exports the entire clip.
MP4 exports use selected audio, stereo AAC, BT.2390 for HDR by default, and NVENC with an x264 fallback. Whole SDR H.264 clips can keep their original video stream.
Web MP4 caps resolution and frame rate at 1080p60 and targets a 10 MiB file limit by default. Lossless cut retains the source streams and uses keyframe seeking, so its start can differ from the In mark.

Exports save to `Videos\DFReel Shares` and copy the file to the Windows clipboard. Saved frames go to `Pictures\DFReel Frames`.
Edit `portable_config/script-opts/dfs_share.conf` to change the export folder, file size cap, or clipboard behavior.

## Configuration

Playback settings are in `portable_config/mpv.conf` and keybinds in `portable_config/input.conf`.
`portable_config/script-opts/` holds uosc and DFReel settings. Restart mpv after edits.
mpv reads the local `portable_config` directory. Thumbfast uses a short-lived thumbnail buffer in Windows Temp.

DFReel source is [MIT licensed](LICENSE). Downloaded dependencies retain their upstream licenses.
