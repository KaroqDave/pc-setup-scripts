# PC setup scripts

## v1.9.1

### Windows

- Removing the last app from a saved apps-only plan now stops setup.
  Previously this could select Steam, Battle.net, 7-Zip and the runtimes.
  You can still use `-appsonly` alone for the base apps.
- Enabling gaming tweaks in the menu or with `-tweaks` now overrides an
  older profile's disabled setting. Tweaks remain off by default.

### Fedora and CachyOS

- Rust checks now verify the default toolchain and its components.
  Setup adds missing components to that toolchain and selects stable
  if no default is configured. Project overrides stay independent.
- The Apps menu stays open when you try to run an empty selection.
  Malformed JSON and duplicate filenames now produce short messages.
  Exports that exceed the profile size limit stop before writing a file.

### Upgrading

- Extract the new download into a separate folder. Copy your saved
  profiles for the same platform and preview them before running.
  Finish pending Windows installs in their original folder and keep
  rollback records with the scripts that created them.

## v1.9.0

### Manage saved profiles

- Press **M** on the main menu to choose a saved profile by number.
  Use **E** to edit, **R** to rename or **D** to delete. Save edits under
  a new name with **S**. Deleting a profile requires its filename.
- Windows now shows the groups included by **all** and lets you uncheck
  them. Apps-only setup rejects groups with every app excluded.
- Choose 22 additional Windows tools and games individually. Try
  `-preview -appsonly -python -git -nodejs -codex` or
  `-preview -profile developer -nobuildtools -noclaude`.

### Preview and verify

- Preview shows the planned work and estimated space for a fresh install.
  The guide includes tips for selected apps and hardware. Outstanding
  checks, reboot reminders and suggested fixes appear under **Next steps**.
- Fedora and CachyOS now check both NVIDIA graphics runtimes for
  selected Flatpak games in apps-only mode.
- Diagnostics include effective choices and filter more private details.
  Review the archive before sharing it.

### Upgrading

- Extract the new download into its own folder. Copy your saved v1.8.0
  profiles for the same platform and preview them before running.
  Finish pending Windows installs in their original folder. Keep rollback
  records with the scripts that created them.
- Release checks now validate the changelog and exact version metadata.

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
