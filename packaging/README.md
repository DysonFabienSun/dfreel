# Windows packaging and releases

The Windows workflow builds the same DFReel payload into a portable ZIP and an
Inno Setup installer. It uploads both and `SHA256SUMS.txt` as Actions artifacts.
Pull requests, pushes to `main`, and manual runs with no tag build packages for inspection. Pushing
an annotated `vX.Y.Z` tag or manually selecting one creates a GitHub release draft.
The tag annotation supplies the changelog. A rerun refreshes the draft's assets
and keeps edits made to its notes. Publication happens from the draft in GitHub.

Prepare the annotation as Markdown and use
`git tag --annotate vX.Y.Z --cleanup=verbatim --file <notes-file>`.
The version in the tag controls the installer version and asset filenames.

The installer writes under `%LOCALAPPDATA%\Programs\DFReel` by default. Its
Explorer task is opt-in and uses the same current-user registration as the source
checkout. Uninstall removes associations only when this install owns them.
Upgrades replace the shipped configuration files. For direct edits to bundled
configuration, use the portable ZIP or source checkout. Exports default to a
separate folder under Videos.

## Retained dependencies

`setup/dependencies.json` is shared by source setup and packaging. It pins
archive hashes, and CI caches the verified archives using the manifest hash.
The FFmpeg bundle already comes from a dated DFSorter dependency release.
The mpv entry supports a dated DFReel mirror and can use the pinned upstream
archive while that mirror is being prepared. The remaining runtime dependencies
use a fixed upstream release or commit.

Store mirrors as assets on a dated, non-`v` dependency release. Retain the
original bytes and use a new dated release when a runtime changes. Older
DFReel tags continue to rely on their original hashes and download locations.

For the current mpv pin, the expected release tag is
`dependencies-windows-x64-2026-11-11`. The asset is the original
`mpv-x86_64-v3-20261111-git-bcde6b93cc.7z`. Verify it against the manifest and
prepare its license and corresponding-source material before publishing the
dependency release. Mark the release as a prerelease and exclude it from
latest-release selection.

Before publishing application packages, review the bundled notices, redistribution
terms, and corresponding-source availability for the exact binaries in the draft.

## Local build

Use PowerShell 7 and Inno Setup 6.7.3. Pass `-NoProxy` to skip the optional local
proxy helpers.

```powershell
.\packaging\build-release.ps1 -Version 0.0.0 -IsccPath 'C:\path\to\ISCC.exe'
```

The build writes to the ignored `cache/releases` directory by default.
