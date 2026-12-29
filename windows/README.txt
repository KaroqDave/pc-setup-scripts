WINDOWS SETUP

Before installing Windows on a Ryzen X3D / ASUS X870 desktop
  - Use UEFI, CSM off, Secure Boot on and AMD fTPM on. Never clear the TPM.
    Save your BitLocker recovery key before changing existing boot settings.
  - Enable Above 4G Decoding and set Re-Size BAR to Enabled or Auto.
  - Set PCIe / PEG as primary. Plug your monitor into the RX 9070 XT.
    Keep the iGPU on Auto for backup video or disable it if unused.
  - Leave CPPC, preferred cores and PBO on Auto. Enable SMT. Leave X3D Turbo
    or Gaming Mode off to keep both CCDs and all threads on the 9950X3D.
  - Test memory at defaults first. Try EXPO only on a supported, stable kit.
    Leave voltages on Auto. Setup never changes BIOS settings.

Profiles and maintenance
  Choose M on the main menu to manage saved profiles. Pick a number,
  then E to edit, R to rename or D to delete. Confirm deletion by typing
  the filename. Save edits under a new name with S.
  Preview shows the plan and estimates free space for a fresh install.
  Check the guide for selected apps and review Next steps after setup.
  Use -appsonly -git -python -nodejs -codex to select four tools.
  Use -dev -noclaude -nocursor to exclude apps from the developer group.
  Select -buildtools for MSVC and the Windows SDK when needed for Rust.
  With -all, you can uncheck inherited groups and individual tools.
  Double-click windows-setup.cmd for the menu. Use -help for all options.
  -profile minimal installs updates and drivers. Gaming adds runtimes,
  7-Zip, Steam, Battle.net, Epic, EA, Ubisoft and GOG. Developer adds dev
  tools to minimal. Workstation includes both. Add -tweaks separately.
  Use -version to check the release. In the menu, toggle an individual app
  to override its group. P previews, C checks and D collects diagnostics.
  -preview prints a plan with no setup writes or elevation. Catalog and
  WinGet checks may use the network. A pending item can need manual review.
  -exportconfig my-pc.json saves options only. Use -config my-pc.json or
  -profile custom to reuse them. Choose a new filename in this folder.
  Resuming after sign-in uses the original switches even if the file changes.
  Set individual apps to false in applications to exclude them from groups.
  For example, -dev -nocursor skips Cursor. An explicit -cursor overrides a
  saved exclusion. Driver-only checks return 1 for unverified hardware.
  -appsonly accepts individual choices such as -steam -battlenet -epic -ea
  -ubisoft -gog -discord -obs -vlc -runtimes -sevenzip -vscode -cursor
  -aitools. Use -nobase to skip base apps or -noaura to omit the RGB plugin.
  Choose one of -chipsetonly -gpuonly -boardonly -bluetoothonly for a
  driver task without Windows Update, other apps or scripted restarts.
  -gpuonly includes Adrenalin unless you add -noapps. Type YES only if you
  want to replace a signed Radeon driver on an unverified branch.
  -nochipset or -noboard also skips Windows Update driver offers because
  the catalog cannot reliably identify board and chipset components.
  -health checks hardware, display events and Windows Update history.
  Confirm active HDR in Display settings and Smart Access Memory in AMD
  Software. A history entry cannot prove the source of a loaded driver.
  -undotweaks restores gaming settings from backups\gaming-settings.json.
  Keep this folder. Use the same account. Review later edits when asked.
  Sign out or reboot afterward. Apps, updates, UTC and drivers stay in place.

Fresh Windows 11 setup
1. Connect to the internet. Extract to a local folder and keep it there.
2. Save your work. Open the menu or run from PowerShell
   in that folder, for example
   .\windows-setup.cmd -profile gaming -tweaks -armoury -hwinfo -magician
3. Approve UAC. Setup runs Windows Update until no eligible updates remain.
   System updates come first, then eligible Windows Update drivers. It
   skips feature upgrades, optional updates, firmware-class drivers and
   all AMD display drivers (including the iGPU). Primary NVIDIA display
   drivers are also skipped. Setup waits up to one hour while servicing
   is busy and retries failed scans for five minutes. Bundles containing
   an excluded driver are skipped as a unit.
   Setup takes one driver per identified device and class per scan.
   Partial failures are rescanned after any required restart.
4. Scripted restarts have a 60-second countdown. Press P to
   postpone or R to restart now. Add -norestart for manual restarts.
   Vendor installers may initiate their own restart.
   Sign in with the same administrator account. Allow about 30 seconds
   for the temporary sign-in task and approve UAC again. No password is
   saved. Options carry over. Follow the vendor installers when prompted.
5. After setup, restart if requested and verify with your original flags
   plus -check. The final report includes a fresh Windows Update scan.
   For GPU scheduling, windowed optimizations and VRR, verify actual
   support in Graphics settings. Setup checks the saved preferences.

Recovery
  - On resume, setup waits up to five minutes for networking and busy
    installers. Restart first if Windows needs a servicing reboot.
  - If graphics detection fails, check Device Manager. Setup checks the
    Adrenalin version and the driver before launching AMD graphics setup.
  - Setup records the installer before launch, including WinGet and vendor
    fallbacks. If verification fails after an interruption, check the app
    or driver before cancelling recovery and trying again.
  - The guide and final output show the check command with your selections.
    Attempts and completions count distinct targets. Only verified results
    count toward installed or updated apps and drivers.
  - If a scan or installation fails, check Settings > Windows Update and
    run the same command again. Setup stops at 12 update rounds, six
    restarts, three failed downloads or two installation attempts per
    revision. Resolve the cause before resetting the counters. Setup
    checks the sign-in task, trigger, account, script and flags before
    automatic restarts. Keep the original setup folder in place.
  - Rerun the same command to rebuild a missing or expired sign-in task
    from saved progress. Disabled or altered tasks require manual review.
    Setup keeps recovery through app setup. If WinGet requests a restart,
    setup checks the app again after sign-in. One restart per package.
  - Closing AMD Chipset Software after installation can return code 2.
    Setup checks the target version, requests a restart if verified or
    Windows has one pending, and verifies again at sign-in. If the version
    is still unconfirmed, follow the message and check Installed apps.
  - If AMD setup times out or cannot be verified, inspect Device Manager
    and wait for any active installer before you restart or try again.
  - To cancel a pending resume, run windows-setup.cmd -cancelresume in
    the original folder. This removes the task and progress file. During
    a countdown, setup rechecks both and Windows Update before restarting.
    Cancelling cannot stop an installer or a restart already in progress.
  - If the folder moved, find PC-Setup-Resume-* in Task Scheduler by the
    original script path, remove that task and delete its resume file.
    Tasks expire after seven days. No changes are rolled back.

Default setup: Windows updates, GPU driver (NVIDIA/AMD), AMD chipset driver,
ASUS mainboard drivers (only those for your hardware), game runtimes, 7-Zip,
Steam, Battle.net. The script checks installed versions before updating.
The default .NET Desktop Runtime is 10. Install 8 only for apps that need it.

On a Radeon PC, setup starts AMD Software Adrenalin Edition even when
Windows has already installed a signed display driver. Choose Default
in the installer and leave Factory Reset off. Setup checks the app version
and the same primary GPU after installation. A healthy driver
can stay unchanged when adding Adrenalin. Setup checks Windows Update and
the active GPU again after downloading. Resolve device errors before retrying.
On Windows 11 with an identified RX 9070 XT, setup prefers the full WHQL
package for the selected release.
AMD Auto-Detect is the fallback. Review unlisted drivers in AMD Software.
A missing secondary iGPU alone never triggers another Adrenalin install.
Check unresolved devices in Device Manager after restarting.
Setup filters its own update rounds. Windows can install drivers separately.
After AMD Cleanup Utility, you can run AMD's full Adrenalin installer offline
to avoid a background download. Download it before disconnecting, restart
after installing, then reconnect before running this script.
For a Ryzen 9 9950X3D and Radeon RX 9070 XT, check active display adapters,
the AMD 3D V-Cache optimizer and Xbox Game Bar after reboot. Use -tweaks for
Game Mode and the Balanced power plan. The report lists Samsung 990 PRO
firmware versions. The script does not flash firmware.

ASUS boards: the mainboard drivers (LAN, Wi-Fi, Bluetooth, audio, USB-C) come
straight from your board's ASUS support page, no DriverHub needed. Only the
matching packages for missing, generic or older drivers are installed. Setup
skips downloads without published checksums. Vendor requests have timeouts
and limited retries. Other boards get a link to their support page.

For a generic USB Bluetooth adapter with Code 43, setup can try PnPUtil once.
It checks the USB ID and interface in a single Bluetooth INF with a signed
catalog, even when ASUS omits the model from its setup list. Setup checks
the same adapter, provider, driver health, signature, version and published
INF checksum after installation or restart.
Use -nodrivers to skip recovery. Check pairing after restarting. If Code 43
persists, see Device Manager and the troubleshooting section of the guide.
Other device errors and unverified signatures still need manual review.

Setup checks free space, active installers and network availability first.
The final summary counts distinct actions across restarts and elapsed time.
A step completed on one boot can show as skipped on the next. Use -check
with the same options to verify what is installed.

Maintenance from PowerShell in this folder
  .\windows-setup.cmd -appsonly -firefox
  .\windows-setup.cmd -driversonly -nogpu
Setup installs missing browsers. Firefox and Chrome handle their own updates.
Use -appsonly alone for base apps. With app flags, only those selections
run, including their prerequisites. Removing the last saved app stops setup.
Select a replacement or use the Apps menu to start over. Use -appsonly
-nosteam for base apps without Steam. Use -driversonly for vendor drivers.
Both modes skip Windows Update rounds, scripted restarts and tweaks. Vendor
installers can still restart Windows. Sign back in with the same account.
Use -nogpu to skip graphics setup and display offers in setup's update
rounds. Windows can still update drivers independently.

Run .\windows-setup.cmd -diagnostics to save a local ZIP of hardware,
setup version and selections. Add -profile or -config to describe a plan.
It includes drivers and recent events. Keep windows-diagnostics.ps1 nearby. No
admin rights are required. The ZIP contains text, including dump metadata.
Command lines are filtered. Review before sharing. Delete it when finished.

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
  windows-setup.cmd -firefox   Mozilla Firefox via WinGet, separate from -all.
  windows-setup.cmd -chrome    Google Chrome via WinGet, separate from -all.
  windows-setup.cmd -lghub     Logitech G HUB via WinGet, separate from -all.
                               Follow the installer. Update in G HUB.
  windows-setup.cmd -magician  Samsung Magician, separate from -all.
                               Setup verifies the hash and Samsung's signature.
                               Follow the installer. Update in Magician.
  windows-setup.cmd -armoury   ASUS Armoury Crate, separate from -all.
                               Follow the installer. To remove it, use the
                               ASUS uninstall tool linked in the guide.
                               For known Corsair RGB kits, follow the
                               Aura Sync memory plugin installer. This works
                               with an existing Armoury Crate install too.
                               Setup does not install iCUE. After a restart,
                               check your RAM in Armoury Crate > Aura Sync.
                               Remove the plugin under Settings > Apps.
For the default setup plus hardware and SSD monitoring, run
  windows-setup.cmd -hwinfo -magician

Only look, change nothing:   windows-setup.cmd -check
                             (OK, UPDATE = newer version exists, MISSING)
Gaming settings:             windows-setup.cmd -tweaks   (off by default)
Hardware clock in UTC:       windows-setup.cmd -utc   (opt-in for dual boot)
Gaming settings require the signed-in desktop account. If elevation uses
another account, setup skips those settings. The clock changes only with -utc.
-tweaks leaves GPU scheduling, windowed optimizations and VRR alone.
Optional cleanup for older versions, run alone and restart afterward:
  windows-setup.cmd -resetgraphics
This clears enabled overrides for GPU scheduling on this PC and the other
two preferences for this account. This includes identical manual overrides.
Older releases saved no previous values. Explicit Off values stay unchanged.
Use Settings > System > Display > Graphics to change preferences again.

Setup and check return nonzero for failed, unverified or incomplete steps,
including updates and manual tasks. A reboot notice alone is fine.
Check again after reboot. Old ASUS outcomes are ignored. Setup compares
every matching device using metadata from verified archives.
Skip parts:                  -noupdate  -nodrivers  -noapps
-noupdate skips update rounds and automatic restarts.
-nodrivers also skips Windows Update drivers.
-noapps skips both browsers and hardware utilities. It allows a driver-only
Radeon setup and ignores Adrenalin app updates. Use -nodrivers to skip the
AMD installer entirely.
Use -firefox and -chrome together for both. Browsers update themselves.
Choose your default browser in Settings > Apps > Default apps.
GeForce on Windows 10/11 x64
  .\windows-setup.cmd -check -gpuonly     Check the active signed driver
  .\windows-setup.cmd -gpuonly            Install the Game Ready WHQL driver
  .\windows-setup.cmd -appsonly -nvidiaapp
                                          Install the NVIDIA App separately
  .\windows-setup.cmd -health             Check nvidia-smi and recent events

Setup selects one active GeForce, even alongside integrated graphics.
If Windows only shows a basic display adapter, setup checks NVIDIA's PCI
table. The driver must list the card and match the Windows version and
desktop or notebook package. Setup checks the NVIDIA signature and verifies
the same adapter after installation or sign-in. Multiple active NVIDIA
cards, device errors and unclear matches need manual review. Use -nogpu
to keep managing Studio or laptop manufacturer drivers yourself.

Setup uses 7-Zip when available. In interactive setup, choose the graphics
driver alone if you do not want the app. Add -nvidiaapp to a normal setup
to install the app if missing. It requires a working GeForce driver and
updates itself. The separate installer is excluded from -all and -noapps.
Use -diagnostics to collect display driver events and NVIDIA app details.
The app list is at the top of windows-setup.ps1 and easy to edit.

Files the script writes, all in this folder:
  windows-setup-guide.txt   the guide: browser options, BIOS checklist, settings
                            changed and how to undo them, and at the end the
                            same report as -check. Refreshed after every run,
                            or on its own with: windows-setup.cmd -guide
  windows-diagnostics-*.zip optional local report from -diagnostics
  windows-setup.log         setup log across update restarts
  windows-setup-resume.json progress, driver targets, prior Adrenalin state,
                            Bluetooth attempt, task ID, WinGet restarts,
                            pending installer and run history
  asus-drivers.txt          ASUS package hashes, hardware IDs and versions
  downloads\                temporary installers, including Samsung Magician
                            and the Corsair Aura Sync plugin
                            Setup removes its own subfolder on exit. Keep
                            files for timed-out installers until they finish.
                            Allow at least 3 GB for GPU downloads plus room
                            for Windows updates and the apps you select.
