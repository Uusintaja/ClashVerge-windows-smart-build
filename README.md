# Clash Verge Portable (Windows x64)

Unofficial portable Windows builds of [Clash Verge Rev](https://github.com/clash-verge-rev/clash-verge-rev).
A fork-free CI pipeline tracks upstream stable releases, applies a small patch set,
compiles the app, and publishes a ready-to-run zip.

This repository contains no upstream source code. Every release is built from the
upstream tag recorded in its release notes plus the patches in `patches/`. The build
repository is <https://github.com/Uusintaja/ClashVerge-windows-smart-build>.

## Why this exists

Upstream ships an NSIS installer and keeps app state under `%APPDATA%` and
`%LOCALAPPDATA%`. That is fine for a normal installation, but not for a folder you
can move between machines or keep on a USB stick. Maintaining a full fork just for
portability creates constant merge work, so this project keeps only the delta:

- `patches/`: four small patches applied to a clean upstream checkout.
- `portable/`: launcher scripts copied into the package.
- `.github/workflows/`: the build, package, release, and cleanup pipeline.

CI checks out the upstream stable tag at build time. If upstream changes the touched
code, `git apply --check` fails the build instead of silently producing a
non-portable package.

## Download and first run

1. Open the repository's Releases page and pick the newest stable `cv-portable-*`
   release. `custom` prereleases are for testing.
2. Download `clash-verge-portable.zip`.
3. Extract it to a writable folder. A local disk, another drive, or a USB stick all
   work. Avoid protected locations such as `C:\Program Files`; the app writes its
   state next to itself.
4. Run `Start-Portable.bat`.
5. If you need TUN, run `Run-As-Admin.bat` instead. It asks for UAC elevation once
   and then starts the same launcher.

Do not run `bin\clash-verge.exe` directly. The launcher creates the data layout and
sets process-local environment variables first. Without that setup, the patched
build falls back to the normal host profile.

Paths containing spaces are supported.

## Package layout

After extraction, before the first run, the package has three top-level items:

```
<folder>/
  Start-Portable.bat
  Run-As-Admin.bat
  bin/
    clash-verge.exe
    verge-mihomo.exe
    verge-mihomo-alpha.exe
    resources/
    Start-Portable.ps1
```

After the first launch, the launcher adds `data/`:

```
<folder>/
  data/
    Roaming/
      io.github.clash-verge-rev.clash-verge-rev/
    Local/
    EBWebView/
    Tauri/
```

`data/` is deliberately not shipped in the zip. The launcher creates it if missing,
including all subfolders.

## What "portable" means here

The launcher and patches redirect the state that would normally go to the host
profile:

| State | Location | Mechanism |
| --- | --- | --- |
| Clash app home (config, profiles, logs) | `data/Roaming/<APP_ID>/` | patch 001 plus the `APPDATA` shim |
| Tauri config, data, and local data | `data/Tauri/` | patch 004 |
| Tauri cache | `data/Tauri/caches/` | patch 004 |
| Tauri logs | `data/Tauri/logs/` | patch 004 |
| Window state | `data/Tauri/window_state.json` | window-state plugin via Tauri app config dir |
| WebView2 user data | `data/EBWebView/` | `WEBVIEW2_USER_DATA_FOLDER` |
| Child-process local app data | `data/Local/` | `LOCALAPPDATA` shim |

`<APP_ID>` is `io.github.clash-verge-rev.clash-verge-rev`. The portable build uses
`io.github.clash-verge-rev.clash-verge-rev.portable` as its bundle identifier, so it
does not collide with a normal installation.

The launcher sets environment variables only for its own process tree. It never
calls `setx` and never changes machine or user environment variables.

Scope and caveats:

- The default sidecar mode is portable. If you explicitly enable Service Mode,
  upstream installs a Windows service, which is a host-level change.
- TUN creates a network adapter and may add firewall rules. Those are OS-level
  effects of the feature you enable.
- Autostart is opt-in and writes the usual per-user startup entry.
- The binaries are unsigned. Windows SmartScreen or antivirus software may warn.
- Patch 002 points the updater endpoint at this repository's `updater` release
  channel, but the current pipeline builds with `--no-bundle` and does not publish
  updater metadata. Update by replacing `bin/`.

## Updating

1. Exit the app completely, including the tray icon.
2. Replace the whole `bin/` folder with the `bin/` folder from the new release.
3. Replace the two root `.bat` files if they changed.
4. Keep `data/` untouched.
5. Start the app with `Start-Portable.bat`.

Alternatively, extract the new zip into a new folder and move your old `data/` into
it.

Migration from the old layout: earlier releases kept the exe and a `Data/` folder at
the package root. Windows paths are case-insensitive, so the new launcher's `data`
resolves to the existing `Data/`. Replace the old exe, `resources/`, and
`Start-Portable.ps1` with the new `bin/` folder and the two root bats, and keep the
old `Data/` folder.

## How builds work

### Triggers

- Schedule: daily at 17:00 UTC. The pipeline checks the latest upstream stable
  release and builds only when this repository has no release for that version and
  commit.
- Manual: Actions -> Clash Verge Portable Build -> Run workflow.
  - `mode=release`: build the latest upstream stable release and publish it as a
    stable release.
  - `mode=custom`: build an arbitrary tag, branch, or commit and publish it as a
    prerelease.
  - `dry_run=true`: run the check job only.

### Pipeline

1. `check` runs on `ubuntu-latest`. It resolves the upstream release, validates
   manual refs, dereferences the tag to a commit SHA, and scans existing releases
   for the same `version|sha` pair. The Windows runner starts only when a build is
   needed.
2. `build` runs on `windows-latest`. It checks out this repository and the upstream
   tag, prechecks every patch with `git apply --check`, applies them in filename
   order, installs the pinned toolchain, runs `pnpm i`,
   `pnpm run prebuild x86_64-pc-windows-msvc`, and
   `tauri build --no-bundle --target x86_64-pc-windows-msvc`. It then stages
   `bin/`, runs a file-level smoke test, creates the zip with 7z, uploads an
   artifact, publishes the release, and cleans up old releases.
3. `notify` opens or updates a single failure issue. It never fails the workflow.

The pinned build tools are Rust 1.99.0, Node 24.21.0, and pnpm 12.11.2.

### Tags and retention

- Stable tag: `cv-portable-v{upstream-version}-{sha12}-r{run-number}`.
- Custom tag: `cv-portable-vcustom-{sha12}-custom-r{run-number}`, published as a
  prerelease.
- The release asset is `clash-verge-portable.zip`. The release body records the
  upstream tag and commit, zip size, SHA256, and build run URL.
- Cleanup deduplicates releases with the same upstream version and commit, keeping
  the newest. It also caps prereleases at eight. Stable releases are not subject to
  the prerelease cap.
- The zip is not code-signed and contains no installer.

## The patch set

| Patch | File | Change | Why |
| --- | --- | --- | --- |
| `001-portable-data-dir.patch` | `src-tauri/src/utils/dirs.rs` | Adds `portable_data_root()` and makes `app_home_dir()` return it when it exists. The path is `<exe dir>/../data/Roaming/<APP_ID>`. | Windows `dirs::data_dir()` uses the Known Folder API and ignores environment variables. The launcher-created folder is the signal that portable mode is active. |
| `002-fork-identity.patch` | `src-tauri/tauri.windows.conf.json` | Changes the bundle identifier to `io.github.clash-verge-rev.clash-verge-rev.portable` and sets the updater endpoint to this repository's `updater` release. | Keeps the portable build separate from a normal installation and gives it its own update channel. |
| `003-skip-scheme-registration.patch` | `src-tauri/src/utils/resolve/mod.rs` | Skips `init_scheme` when `portable_data_root()` is present. | Avoids writing `HKCU\Software\Classes\Clash` on the host. |
| `004-portable-app-dirs.patch` | `src-tauri/tauri.windows.conf.json` | Adds `"appDirectoriesOverride": "../data/Tauri"` under `app`. | Tauri resolves app directories through the Known Folder API, so the environment shim cannot redirect them. The override is relative to the binary directory (`bin/`), so it lands at the package root. |

Details worth remembering:

- The exe lives in `bin/`, so `portable_data_root()` calls `parent()` twice before
  joining `data`.
- Patch 004 maps Tauri config, data, and local data to `data/Tauri`; cache goes to
  `data/Tauri/caches`; logs go to `data/Tauri/logs`. This is Tauri's single-root
  override behavior, not three separate settings.
- The window-state plugin writes `window_state.json` through Tauri's app config
  directory, which is why patch 004 fixes the last known host-profile write.
- Patches are prechecked individually against a clean tree, then applied in order.
  There is no fuzz. Upstream drift fails the build.

## Repository layout

```
.github/
  dependabot.yml
  workflows/clash-portable-build.yml
patches/
  001-portable-data-dir.patch
  002-fork-identity.patch
  003-skip-scheme-registration.patch
  004-portable-app-dirs.patch
portable/
  Start-Portable.bat
  Run-As-Admin.bat
  bin/
    Start-Portable.ps1
README.md
AGENTS.md
```

`portable/` mirrors the package root. The workflow copies its contents into the
staging folder, so `portable/bin/Start-Portable.ps1` becomes
`bin/Start-Portable.ps1` in the zip.

## Local build

CI is the authoritative build. To reproduce it locally:

1. Clone `clash-verge-rev/clash-verge-rev` at the target tag.
2. Apply the patches in filename order, using `git apply --check` first.
3. Install Rust 1.99.0 with the `x86_64-pc-windows-msvc` target, Node 24.21.0, and
   pnpm 12.11.2.
4. Run `pnpm i`, `pnpm run prebuild x86_64-pc-windows-msvc`, and
   `pnpm exec tauri build --no-bundle --target x86_64-pc-windows-msvc`.
5. Stage the output as shown in Package layout.

`AGENTS.md` contains the detailed verification checklist used when changing
patches, the launcher, or the workflow.

## Troubleshooting

- App data appears under `%APPDATA%`: you launched `bin\clash-verge.exe` directly,
  or `data/Roaming/<APP_ID>` did not exist when the app started. Use
  `Start-Portable.bat`.
- TUN does not start: run `Run-As-Admin.bat` and accept the UAC prompt.
- SmartScreen or antivirus warns: the build is unsigned. Verify the SHA256 in the
  release body, or build from source.
- A scheduled run did not build: a release for the same upstream version and commit
  already exists. Use manual `mode=release` if you really need another build.
- The build fails at "patch does not apply": upstream changed one of the patched
  files. Update the patch against the new stable tag; do not weaken the precheck.
- In-app update does not work: expected. The pipeline publishes portable zips, not
  updater metadata.

## Credits and license

Clash Verge Rev is developed by the clash-verge-rev project and is licensed under
GPL-3.0. This repository is an unofficial packaging project and is not affiliated
with upstream.

The published binaries are GPL-3.0. Their corresponding source is the upstream tag
recorded in the release plus the patches in this repository.
