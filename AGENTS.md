# AGENTS.md

Project notes for agents and contributors. Read `README.md` first.

## Project in one sentence

Fork-free CI that rebuilds upstream Clash Verge Rev stable releases as a portable
Windows x64 zip by applying a small patch set and shipping a launcher.

## Hard invariants

1. Text encoding. Tracked text files are ASCII. `portable/bin/Start-Portable.ps1`
   begins with a 3-byte UTF-8 BOM; keep that BOM and do not add BOMs to other files.
2. Runtime target. The launcher and bats must run on Windows 10 with Windows
   PowerShell 5.1. Avoid PowerShell 7-only syntax such as `??`, ternary `? :`,
   `-Parallel`, or `ConvertFrom-Json -AsHashtable`.
3. No upstream fork. Never vendor upstream source into this repository. The upstream
   checkout is a build input; the only upstream changes are the diffs in `patches/`.
4. Release channels. Stable builds use `mode=release` and target upstream stable
   releases. Arbitrary refs use `mode=custom` and are published as prereleases.
5. Identifier suffix. The portable bundle identifier ends in `.portable`.
6. Lowercase folder names. Package folders are `data/` and `bin/`. The zip must not
   contain `data/`; the launcher creates it.
7. Package root shape. After extraction: `Start-Portable.bat`, `Run-As-Admin.bat`,
   and `bin/`. `bin/` holds `clash-verge.exe`, `verge-mihomo*.exe`, `resources/`,
   and `Start-Portable.ps1`.
8. Clean repository. Never commit `data/`, `upstream/`, `portable-stage/`,
   `clash-verge-portable.zip`, extracted packages, or temporary worktrees.
9. Immutable releases. Published tags and releases are not edited or recreated by
   hand; retention and deduplication are automated by the workflow.

## Repository map

| Path | Purpose |
| --- | --- |
| `.github/workflows/clash-portable-build.yml` | `check` (ubuntu) -> `build` (windows) -> `notify`; staging, smoke test, release, cleanup. |
| `.github/dependabot.yml` | Weekly PRs that update pinned GitHub Actions SHAs. |
| `patches/` | Ordered unified diffs applied to a clean upstream checkout. |
| `portable/` | Package payload mirrored into the staging root. |
| `README.md` | Project overview, usage, and build notes. |
| `AGENTS.md` | This file. |

## Pipeline contract

- `check` is the decision layer on `ubuntu-latest`; the Windows runner only starts
  when `should_build` is true.
- Scheduled runs dedup by scanning this repository's releases for
  `^cv-portable-v?{version}.*-{sha12}(-|$)`. The tag shape is part of that contract.
- `build` applies patches only after every patch passes `git apply --check`, builds
  with `--no-bundle`, stages `bin/`, runs the file-level smoke test, zips with 7z,
  uploads the artifact, publishes the release, and runs cleanup.
- Cleanup groups releases by `version|sha`, keeps the newest in each group, and caps
  only prereleases at eight. It must never delete the release that was just created.
- `notify` opens or updates one issue titled `Clash portable build FAILED` and always
  exits 0.

If you change the tag format, update the cleanup regex, the scheduled dedup regex,
`README.md`, and any external references together.

## Coupled surfaces

Changing the package layout requires updating all of these together:

1. `portable/` tree (the actual payload).
2. Workflow staging (`bin/` and `bin/resources/`), smoke test required entries, and
   the release body usage text.
3. `patches/001-portable-data-dir.patch` exe-relative depth (`parent()` count).
4. `patches/004-portable-app-dirs.patch` override relative path.
5. `portable/bin/Start-Portable.ps1` path resolution (`$Bin`, `$Root`, `$DataDir`).
6. `README.md` and `AGENTS.md`.

Changing `APP_ID` requires updating the launcher `$AppId`, the path shown in docs,
and checking the context of patch 001 and patch 002.

Changing the main exe or sidecar names requires updating the workflow filters and the
launcher candidate list.

## Patch rules

- Name patches `NNN-kebab-case.patch`, zero-padded, applied in filename sort order.
- Use unified diffs with paths relative to the upstream root (`a/src-tauri/...`).
- Keep context minimal and keep each patch focused on one behavior.
- Target the current upstream stable tag; also test against the upstream default
  branch when practical.
- Precheck every patch with `git apply --check` on a clean checkout, then apply them
  sequentially. No fuzz, no `--3way` in CI.
- If upstream drifts, update the patch against the new code. Never relax the precheck.
- `tauri.windows.conf.json` is merged over `tauri.conf.json` using RFC 7396 merge
  patch semantics. If you touch either config patch, deserialize the merged config
  with the exact `tauri-utils` version from upstream's lockfile; a JSON syntax check
  is not enough because `appDirectoriesOverride` is typed.
- If you touch `dirs.rs` or `resolve/mod.rs`, inspect the patched call sites and
  confirm the portable detection still matches the launcher-created layout.

## Launcher rules

- `Start-Portable.bat` and `Run-As-Admin.bat` live at the package root. The real logic
  is `bin/Start-Portable.ps1`.
- Resolve `$Bin = $PSScriptRoot`, `$Root = Split-Path -Parent $Bin`, and default
  `$DataDir = "data"`.
- Create `data/Roaming/<APP_ID>`, `data/Local`, `data/EBWebView`, and `data/Tauri`
  before launch.
- Set `APPDATA`, `LOCALAPPDATA`, and `WEBVIEW2_USER_DATA_FOLDER` process-locally.
  Never call `setx` or write environment variables or registry keys.
- Launch the exe with `WorkingDirectory $Bin`. Elevation uses `WorkingDirectory $Root`
  and passes `-Admin` plus user arguments.
- `-DryRun` must print resolved paths, create the data folders, and neither launch
  the app nor request UAC.
- Keep quoting correct for paths with spaces, and test from a folder whose path has
  spaces.
- Keep the script compatible with Windows PowerShell 5.1 and keep its content ASCII.

## Verification checklist

Run these checks before committing changes to patches, launcher, workflow, or layout.

1. ASCII byte scan. Expect zero non-ASCII bytes except the 3-byte BOM on the launcher
   script:

   ```powershell
   $repo = Get-Location
   $files = git ls-files --cached --others --exclude-standard
   foreach ($f in $files) {
     if (-not (Test-Path -LiteralPath $f -PathType Leaf)) { continue }
     $b = [IO.File]::ReadAllBytes((Join-Path $repo $f))
     $n = @($b | Where-Object { $_ -gt 127 }).Count
     if ($n -gt 0 -and -not ($f -eq 'portable/bin/Start-Portable.ps1' -and $n -eq 3)) {
       Write-Host "NON-ASCII: $f ($n bytes)"
     }
   }
   ```

2. PowerShell parse check. Expect zero errors:

   ```powershell
   $tokens = $null
   $errors = $null
   [void][System.Management.Automation.Language.Parser]::ParseFile(
     (Resolve-Path 'portable/bin/Start-Portable.ps1'), [ref]$tokens, [ref]$errors)
   $errors.Count
   ```

3. Patch precheck and sequential apply on a clean upstream worktree:

   ```powershell
   $upstream = '<path-to-upstream-clone>'
   $tag = '<target-tag>'
   $wt = Join-Path $env:TEMP ('cvp-check-' + [guid]::NewGuid())
   git -C $upstream worktree add --detach $wt $tag
   $patches = Get-ChildItem patches -Filter *.patch | Sort-Object Name
   foreach ($p in $patches) {
     git -C $wt apply --check $p.FullName
     if ($LASTEXITCODE -ne 0) { throw "precheck failed: $($p.Name)" }
   }
   foreach ($p in $patches) {
     git -C $wt apply $p.FullName
     if ($LASTEXITCODE -ne 0) { throw "apply failed: $($p.Name)" }
   }
   # inspect patched files, then remove the worktree:
   git -C $upstream worktree remove --force $wt
   ```

4. Config deserialization. Merge `tauri.conf.json` with `tauri.windows.conf.json`
   (RFC 7396) and deserialize with the exact `tauri-utils` version from upstream.
   Expect the `.portable` identifier and `appDirectoriesOverride` equal to
   `../data/Tauri`.

5. Staging simulation. Build a fake release tree with `clash-verge.exe`,
   `verge-mihomo*.exe`, and `resources/`, run the staging logic, and expect:

   ```
   portable-stage/
     bin/clash-verge.exe
     bin/verge-mihomo*.exe
     bin/resources/...
     bin/Start-Portable.ps1
     Start-Portable.bat
     Run-As-Admin.bat
   ```

   There must be no `data/` directory in the stage.

6. Launcher dry run from an extracted-style folder whose path contains spaces:

   ```powershell
   Push-Location '<stage>'
   cmd /c "Start-Portable.bat -DryRun"
   cmd /c "Run-As-Admin.bat -DryRun"
   Pop-Location
   ```

   Expect exit code 0 and `data/Roaming/<APP_ID>`, `data/Local`, `data/EBWebView`,
   and `data/Tauri`. As a non-admin, `Run-As-Admin.bat -DryRun` prints
   `[ADMIN-DRYRUN]` and does not prompt.

7. Parse the workflow YAML with a real YAML parser.

8. Run `git diff --check` and inspect `git status --short`. Only intended files
   should be modified or untracked.

## Workflow rules

- Keep `check` on `ubuntu-latest` and `build` on `windows-latest`; the Windows runner
  is skipped when `should_build` is false.
- SHA-pinned actions stay pinned; Dependabot refreshes them weekly.
  `actions/setup-node`, `pnpm/action-setup`, `dtolnay/rust-toolchain`, and
  `actions/upload-artifact` are still tag-pinned and carry TODOs to pin.
- Scheduled dedup scans releases; it does not depend on the Actions cache.
- Cleanup must not delete the current release and must not cap stable releases.
- The smoke test is file-level only (PE header, size, required entries); it does not
  launch the GUI.
- The workflow authenticates with the default `GITHUB_TOKEN`. No signing secrets or
  updater artifacts are configured.

## Upstream drift playbook

1. Read the failing patch and the upstream change.
2. Create a worktree at the new upstream tag.
3. Apply the earlier patches, then port the failing hunk by hand.
4. Regenerate the patch from the worktree and keep it minimal.
5. Run the full verification checklist.
6. Commit only the patch and any matching docs changes.
7. Dispatch `mode=release` (or wait for the schedule) and verify the published zip.

If upstream changes the identifier, config schema, sidecar names, or directory
behavior, update the launcher and docs in the same change.

## Git conventions

- Commit style: `feat:`, `fix:`, `docs:`, `ci:`, `chore:`.
- Commit only source files: no `data/`, `portable-stage/`, `upstream/`, zip files,
  or temporary worktrees.
- Releases are managed by CI; do not edit or delete them by hand.

## Definition of done

A change is done only when:

- all patches apply cleanly on the target stable tag (and ideally upstream default
  branch);
- the merged Tauri config deserializes with the real `tauri-utils` version;
- staging produces the exact package tree and no `data/`;
- the launcher dry run works from a path with spaces and creates all data folders;
- the PS1 parses with zero errors and contains only ASCII except its existing BOM;
- the workflow YAML parses;
- `README.md` and `AGENTS.md` are updated if behavior or layout changed.
