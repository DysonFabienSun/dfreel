# DFReel

<img src="assets/dfreel.svg" alt="DFReel icon" width="72">

**Portable Windows 11 `mpv` setup for everyday video playback and raw gameplay captures.** DFReel pairs a clean borderless `uosc` interface with native D3D11 HDR passthrough, automatic multi-track capture audio mixing, a right-side folder playlist drawer, and quick in-player clip sharing.

![DFReel showing an HDR clip in SDR preview with seek thumbnail and trim markers](assets/playback.png)

*Demo frame from Artemis I, courtesy of [NASA Johnson](https://commons.wikimedia.org/wiki/File:Earth_rising_behind_the_Moon.jpg).*

## Quick Start

Requires Windows 11 on an `x86-64-v3` CPU. Package downloads will appear on
[GitHub Releases](https://github.com/DysonFabienSun/dfreel/releases). Run the
installer for a Start menu shortcut and optional **Open with** integration, or
unzip the portable package into a writable folder and open `DFReel.exe`.

To run from a source checkout, use a writable folder and run:

```powershell
.\setup-player.ps1
.\mpv.exe
```

`setup-player.ps1` downloads and verifies SHA-256 checksums for `mpv`, `FFmpeg`, `uosc`, `thumbfast`, and `autoload` locally inside the folder (`%APPDATA%\mpv` is never used).

Drop files or a folder onto the window (`Shift`+drop appends to the playlist), press **Ctrl+O** to browse files, or press **Ctrl+L** to open a path or URL from the clipboard.

To add **DFReel** to Windows *Open with* and *Default apps* for video and audio files (current user only, reversible):

```powershell
.\setup\register-file-assoc.ps1
# Remove later with: .\setup\unregister-file-assoc.ps1
```

From the portable ZIP, pass `-UsePrebuiltLauncher` to the registration script.

Files opened through this registration reuse the DFReel window. Opening a clip already in the playlist selects it in place and keeps the playlist order. Opening a file outside the playlist builds a new queue around that file. If DFReel is the default player, choose **Open in new DFReel window** in Explorer's extended context menu for a separate window. You can also run `DFReel.exe --new-window "path\to\clip.mp4"`.

## What's Custom Here

The NVIDIA HDR range policy, `amix` filter graph, fixed-size HUD feedback badges, dark-slate playlist styling, and BT.2390 Share pipeline are adapted from [DFSorter](https://github.com/DysonFabienSun/dfsorter):

- **Always-on Windows HDR (`dfs-hdr-policy.lua`):** Drives the D3D11 swapchain directly—passing PQ/HLG content through in native HDR while keeping SDR videos at desktop SDR brightness. Automatically applies `limited` color range to matching NVIDIA ShadowPlay HDR filenames, and adds a toolbar badge (**Alt+H**) to preview **BT.2390** or **Hable** SDR tone-mapping live.
- **Smart capture audio mixer (`dfs-audio-mix.lua`):** Automatically mixes mono/stereo gameplay stems (Game + Mic/Discord) using a 48 kHz stereo `amix` graph while leaving multilingual dubs, 5.1+ surround films, and commentary tracks in normal single-track mode. Click the mixer badge or press **Alt+A** to solo or toggle individual stems.
- **Right-side playlist drawer (`dfs-playlist.lua`)** — Opening a video queues sibling videos from the same folder. Opening an audio file also includes audio siblings for the session. Press **P** or click the playlist icon to open the drawer. The header icons reverse the queue and toggle autoplay, audio files, and file extensions. Click a row to play it with the drawer open. Type to filter, reorder or remove items inline, and use **\[** / **\]** to switch files. When the last item finishes, the player's clip-title bar stays visible with an **End of playlist** notice until you move away from the end.
- **Autoplay** — Videos under 30 seconds hold the last frame for five seconds before the next item. Click **Stay** or press **Space** to remain paused. Click **Play next** or press **\]** to advance immediately. Seeking or moving onto the timeline cancels the countdown. Videos of 30 seconds or more and audio advance immediately. Turn off Autoplay in the playlist header to stop after every item for this session. Set the startup defaults with `autoplay`, `short_video_seconds`, and `grace_seconds` in [dfs_playlist.conf](portable_config/script-opts/dfs_playlist.conf).
- **In-player Trim & Share (`dfs-trim-share.lua`):** Mark **In** (`I`) and **Out** (`O`) on the timeline and press **Ctrl+S** to export **Native MP4**, **Web MP4** (up to 1080p60, 10 MiB target), or a **Lossless fast cut** in the background. With no marks set, either MP4 preset exports the whole clip. Exports save to `Videos\DFReel Shares` and copy the output file straight to the Windows clipboard.
- **Borderless HUD & frame tools (`dfs-feedback.lua`, `dfs-quick-seek.lua`):** Controls stay hidden until you pause or hover near an edge, paired with fixed-size center playback/seek/volume badges, `thumbfast` seek previews, `-40s` instant-replay jumps (**G**), and SDR-mapped PNG frame capture (**Ctrl+C** / **S**).

## Shortcuts

| Keys | Action |
| :--- | :--- |
| `Space` / `K` / Left-click | Play or pause |
| `F` / `F11` / Double-click | Toggle fullscreen (`Esc` exits fullscreen) |
| `←` / `→` · `J` / `L` | Exact seek 5s · 10s (`Shift`+arrows: 1s, `Ctrl`+arrows: 30s) |
| `,` / `.` · `0`–`9` | Step 1 frame forward / backward · Seek to 0%–90% |
| `↑` / `↓` / Wheel · `M` | Adjust volume (up to 130%) · Mute |
| `[` / `]` / `Page Up` / `Page Down` | Previous / next item in playlist |
| `P` | Toggle right-side searchable playlist (`Ctrl+↑/↓` reorder, `Del` remove) |
| `Alt+A` · `Alt+H` | Cycle audio track mix/solo · Cycle HDR / SDR preview mode |
| `G` / `Shift+End` | Jump to 40s before end (instant-replay highlight) |
| `I` / `O` · `\` · `\|` | Mark Trim In / Out · Clear marks · Loop marked range |
| `Ctrl+S` | Open Trim & Share export menu |
| `Ctrl+C` · `S` | Copy SDR-mapped frame to clipboard · Save PNG to `Pictures\DFReel Frames` |
| `Ctrl+Shift+C` · `Ctrl+Shift+R` | Copy file path + timestamp · Reveal current file in Explorer |
| `Right-click` · `Ctrl+P` · `Tab` | Context menu · Search all keybinds · Playback & HDR stats |

## Configuration

All portable configuration lives under `portable_config/`:
- `mpv.conf` & `input.conf` — core renderer, window behavior, and shortcuts.
- `script-opts/dfs_*.conf` — defaults for HDR mode, capture audio heuristics, playlist scale/rows (`dfs_playlist.conf`), highlight offset, and Share output folder/size cap (`dfs_share.conf`).

## Friends

- [LINUX DO](https://linux.do): a Chinese-language tech community

## License

DFReel configuration, Lua scripts, and setup scripts are released under the [MIT License](LICENSE). Third-party components retain their respective licenses. See [packaging and releases](packaging/README.md) for the Windows build process and pinned dependencies.
