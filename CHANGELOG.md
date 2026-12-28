# PC setup scripts

## v1.8.0

### Customize a profile

- **Fedora and CachyOS** show the apps included in each profile. Enter
  several numbers to change them together. Reopen a saved setup to edit
  the same choices. Use **B** to return to the profile list.
- Choose VS Code, Cursor, Claude Code, OpenCode, Codex CLI, Firefox and
  Chromium separately. Keep the gaming tools without either launcher.
  Try `--preview --profile gaming --no-heroic --firefox`.
- **Windows** shows inherited app choices. Unchecking Cursor in a developer
  profile keeps the other development tools. The Apps menu starts empty
  and asks for a selection before running.
- Linux only adds Steam sharing rules when both Steam and LAN sharing
  are selected. Diagnostic reports mask subnet addresses.

### Check the plan and collect diagnostics

- Press **P** to preview, **C** to check installed items, **D** to collect
  diagnostics or **S** to save. These actions leave installation to **R**.
- Run `--version` on Linux or `-version` on Windows to identify the download.
  Keep the included `VERSION.txt` next to the scripts.
- Diagnostics include the setup version, selected profile and options.
  The Linux report checks the selected apps. Review the local archive for
  personal information before sharing it.

### Upgrading

Extract the new archive into its own folder. Existing profile files work
with this version. Finish any pending Windows setup from its original
folder before switching. Keep rollback files with the scripts that made
them.

## v1.7.3

- Windows honors app exclusions after export and restart. Driver-only checks
  flag hardware they cannot verify.
- Steam checks include 32-bit graphics dependencies in Linux apps-only mode.
- Releases verify the extracted archives and checksums before publishing.

## v1.7.2

- Fedora and CachyOS load saved `--x3d` selections.
