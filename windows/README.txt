WINDOWS SETUP

1. Copy this folder to the Windows PC (USB stick is fine).
2. Double-click windows-setup.cmd and confirm the admin prompt.
3. Reboot when it says so, then run it once more.

Default setup: Windows updates, GPU driver (NVIDIA/AMD), AMD chipset driver,
ASUS mainboard drivers (only those for your hardware), game runtimes, 7-Zip,
Steam, Battle.net. The script checks installed versions before updating.
The default .NET Desktop Runtime is 10. Install 8 only for apps that need it.

For a Ryzen 9 9950X3D and Radeon RX 9070 XT, check both display adapters,
the AMD 3D V-Cache optimizer and Xbox Game Bar after reboot. Use -tweaks for
Game Mode and the Balanced power plan. The report lists Samsung 990 PRO
firmware versions. The script does not flash firmware.

ASUS boards: the mainboard drivers (LAN, Wi-Fi, Bluetooth, audio, USB-C) come
straight from your board's ASUS support page, no DriverHub needed. Only the
packages for the hardware in your PC are installed, and only when they are
newer. Other boards: the script shows the support page link.

More apps with flags (run from a terminal in this folder, combine freely):
  windows-setup.cmd -gaming    Epic Games, EA app, Ubisoft Connect, GOG Galaxy
  windows-setup.cmd -hwinfo    HWiNFO without the other tuning tools
  windows-setup.cmd -tuning    MSI Afterburner + RivaTuner, HWiNFO, CPU-Z, GPU-Z
  windows-setup.cmd -riot      Valorant, League of Legends
  windows-setup.cmd -other     Display Driver Uninstaller, OBS Studio
  windows-setup.cmd -dev       dev tools: Git, GitHub CLI, VS Code, Cursor,
                               PowerShell 7, Python, Node.js, Rust + C++ Build
                               Tools, CMake, Ninja, ripgrep, fd, jq,
                               Claude Code, OpenCode, Codex CLI
  windows-setup.cmd -all       all of the above
  windows-setup.cmd -magician  Samsung Magician, separate from -all.
                               Setup verifies the hash and Samsung's signature.
                               Follow the installer. Update in Magician.
  windows-setup.cmd -armoury   ASUS Armoury Crate, separate from -all.
                               Follow the installer. To remove it, use the
                               ASUS uninstall tool linked in the guide.
For the default setup plus hardware and SSD monitoring, run
  windows-setup.cmd -hwinfo -magician

Only look, change nothing:   windows-setup.cmd -check
                             (OK, UPDATE = newer version exists, MISSING)
Gaming settings:             windows-setup.cmd -tweaks   (off by default)
Hardware clock in UTC:       windows-setup.cmd -utc   (opt-in for dual boot)
Gaming settings require the signed-in desktop account. If elevation uses
another account, setup skips those settings. The clock changes only with -utc.

Setup and check return nonzero for failed, unverified or incomplete steps,
including updates and manual tasks. A reboot notice alone is fine.
Check again after reboot. Old ASUS outcomes are ignored. Setup compares
every matching device using metadata from verified archives.
Skip parts:                  -noupdate  -nodrivers  -noapps
-nodrivers also skips Windows Update drivers.
-noapps skips all apps, including Armoury Crate and Samsung Magician.
The app list is at the top of windows-setup.ps1 and easy to edit.

Files the script writes, all in this folder:
  windows-setup-guide.txt   the guide: every step, BIOS checklist, settings
                            changed and how to undo them, and at the end the
                            same report as -check. Refreshed after every run,
                            or on its own with: windows-setup.cmd -guide
  windows-setup.log         everything the last run printed
  asus-drivers.txt          ASUS package hashes, hardware IDs and versions
  downloads\                temporary installers, including Samsung Magician
                            Only this run's subfolder is removed.
                            (needs about 3 GB free while running)
