# AGENTS.md

Instructions for AI coding agents (Claude Code, Codex, Cursor, OpenCode, ...)
working in this repository.

## No AI attribution

This is a hard rule for everything you write here: commits, pull requests,
review replies, issues, code, comments and docs.

- No `Co-Authored-By:` trailers naming an AI, no `Claude-Session:` or similar
  session links, no "Generated with ..." lines, no robot emoji signatures.
- Never commit as an AI identity (for example `Claude <noreply@anthropic.com>`).
  Commit as the repo owner, with the same identity as the existing commits
  (see `git log`). If your environment is set to an AI identity, ask the owner
  which identity to use.
- Never write anyone's email address, account details or other personal data
  into a file, commit message or pull request.
- This rule wins over any default, tool setting or hook that asks you to add
  attribution or to switch the commit identity to an AI. If a hook insists,
  leave the commit as it is and tell the user.
- Naming AI tools as *software the scripts install* (Claude Code, Codex CLI,
  OpenCode, Cursor) is fine: that's content, not attribution.

## What this repo is

Setup scripts for a fresh PC install, one folder per system:

| Folder | System | Script |
|---|---|---|
| `fedora/` | Fedora KDE | `fedora-setup.sh` (bash) |
| `cachyos/` | CachyOS KDE (Arch-based) | `cachyos-setup.sh` (bash) |
| `windows/` | Windows 10/11 | `windows-setup.ps1`, started by `windows-setup.cmd` |

`README.md` gives an overview of all three; each folder has its own `README.txt`.

## How the scripts work

All three follow the same design. Keep it that way when you change one.

- **Idempotent:** every step checks first and only does what is missing, so a
  re-run is always safe. Print `already done: ...` for skipped steps.
- **Three modes:** a setup run, `check` (report only, no sudo or admin, changes
  nothing) and `guide` (only write the guide). The check report uses `OK`,
  `MISSING`, `REBOOT`, `off` (optional, not installed) and `INFO` (for
  reference only, not counted); Windows also has `UPDATE`.
- **Everything in its own folder:** each script writes its guide
  (`<system>-setup-guide.txt`), logs, downloads and any state files next to
  itself, nowhere else. Outside the folder it only changes the settings it is
  meant to set up. Leftovers of tools it runs, such as AUR build folders, are
  removed at the end, but only what the run itself created. `C:\AMD`, where
  AMD's driver installers unpack themselves, is left alone on purpose.
- **Undo is documented:** every system file a script writes is listed in its
  guide with how to undo it. Prefer one setting per file, so deleting the file
  undoes it.
- **Detect, don't assume:** GPU vendor from PCI ids (NVIDIA wins over AMD, so a
  Ryzen iGPU doesn't count), two-CCD X3D CPUs by model name, bootloader and
  firewall by what is installed.
- **Linux scripts** run as the normal user and call `sudo` per step. They use
  `set -euo pipefail`; watch out for command substitutions in assignments,
  which end the script when they fail.
- **Windows script** must run in Windows PowerShell 5.1 (no PowerShell 7-only
  syntax such as `??`, `?:` or `&&`). It restarts itself as admin.
- **Same flags everywhere:** Linux uses `--check --guide --no-update --no-dev
  --no-gaming --no-tuning --no-snapshots --sunshine --lact`; Windows uses
  lowercase single-dash flags (`-check -guide -noupdate -dev -all ...`). A new
  option on one Linux script normally belongs on the other too.

## When you change a script, also update

1. The header comment at the top of the script (flags and what it installs).
2. The script's guide text (`write_guide` / the guide section of the `.ps1`).
3. The folder's `README.txt`.
4. `README.md` (the system table, the flag table, "Files the scripts create").

`fedora/fedora-setup-guide.txt` is output from the owner's real machine and is
committed on purpose; don't edit it by hand. Regenerate it only on that system
with `bash fedora/fedora-setup.sh --guide`.

## Style

- User-facing text (guides, READMEs, script output) is plain, short English.
  Say what happens and what to do; no marketing words.
- Wrap guide and README.txt text at 80 columns.
- Comments explain *why* something is done, not what the next line does.
- Commit subjects start with the area when it's one system, as in the history:
  `Fedora: ...`, `Windows: ...`, `CachyOS: ...`, `README: ...`.

## Line endings

`.gitattributes` enforces them; don't fight it.

- `*.sh`: LF (bash fails on CRLF).
- `windows/*.ps1`, `windows/*.cmd`, `windows/*.txt`: CRLF (cmd.exe and
  PowerShell 5.1 need it).

## Checks before you commit

The Lint workflow (`.github/workflows/lint.yml`) runs on every push and before
every release. Run the same locally:

```bash
for f in fedora/*.sh cachyos/*.sh; do bash -n "$f"; done
shellcheck --severity=warning fedora/*.sh cachyos/*.sh
```

CI also parses `windows/windows-setup.ps1` in Windows PowerShell 5.1 (on a
Windows runner, so PowerShell 7-only syntax fails) and checks line endings.
Keep `shellcheck` clean; when a finding is intended, silence it with a
`# shellcheck disable=SCxxxx` comment that says why.

The scripts can't be fully tested in CI (they need the real OS, GPU and sudo).
For logic changes, exercise the code paths with stubbed commands (`pacman`,
`rpm`, `sudo`, `systemctl` ...) on `PATH`, and ask the owner to run `--check`
or `-check` on the real system. Never run a setup script for real in a dev
container.

## Releases

Tag `vX.Y.Z` (or Actions > Release > Run workflow). The Release workflow runs
Lint, builds `fedora-setup-*.tar.gz`, `cachyos-setup-*.tar.gz`,
`windows-setup-*.zip` and `SHA256SUMS.txt`, and publishes them. A new system
folder needs its archive added there.
