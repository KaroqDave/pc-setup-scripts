WINDOWS SETUP

Before installing Windows on a Ryzen X3D / ASUS X870 desktop
  - Use UEFI, CSM off, Secure Boot on and AMD fTPM on. Never clear the TPM.
    Save your BitLocker recovery key before changing existing boot settings.
  - Enable Above 4G Decoding and set Re-Size BAR to Enabled or Auto.
  - Set PCIe / PEG as primary. Plug your monitor into your discrete GPU.
    Keep the iGPU on Auto for backup video or disable it if unused.
  - Leave CPPC, preferred cores and PBO on Auto. Enable SMT. Leave X3D Turbo
    or Gaming Mode off to keep both CCDs and all threads on dual-CCD X3D CPUs.
  - Test memory at defaults first. Try EXPO only on a supported, stable kit.
    Leave voltages on Auto. Setup never changes BIOS settings.

Profiles and menu
  Running windows-setup.cmd or windows-setup.ps1 with no arguments opens the
  interactive menu (same layout and profiles as Linux setup):
    1 Recommended gaming   2 Choose profile   3 Customize   4 Drivers only
    5 Apps only            6 Check            7 Diagnostics 8 Guide
    9 Resume               U Update apps      M Profiles    H Health
    Q Exit
  Inside the selection screen, options are grouped into System & Drivers,
  Gaming, Browsers & Apps, Hardware & Tuning, and Development with plain-English
  descriptions and * group markers. Enter numbers or ranges (e.g. 2 5 or 14-18)
  to toggle items, then P preview, C check, D diagnostics, S save, R run,
  B back, or Q exit.

  Profiles:
    -profile minimal       Windows Update and GPU/chipset/board drivers only
    -profile gaming        Minimal + lean gaming stack (game runtimes + Steam)
    -profile developer     Minimal + development tools and editors
    -profile workstation   Gaming and developer combined
    -profile custom        Load my-pc.json from this folder

  Use -gaming for game runtimes (Visual C++, DirectX legacy, .NET 10) and
  Steam. Other launchers (-battlenet, -epic, -ea, -ubisoft, -gog) and
  -sevenzip are optional individual toggles. Use -nogaming or -nodev to skip
  those groups, or -no<app> to exclude a member from a group (for example
  -dev -nocursor or -gaming -nosteam).
  -exportconfig my-pc.json saves options only; reload with -config or
  -profile custom. Choose M on the main menu to edit, rename or delete saved
  JSON profiles.

  Driver maintenance modes (no Windows Update, apps or scripted restarts):
    -driversonly   all vendor drivers
    -gpuonly       GPU driver (+ Adrenalin unless -noapps)
    -chipsetonly   AMD/Intel chipset driver
    -boardonly     ASUS mainboard drivers
    -bluetoothonly ASUS Bluetooth recovery only

  -appsonly installs the gaming stack by default, or only the explicit app
  flags you specify (for example .\windows-setup.cmd -appsonly -firefox).
  -upgrade updates only already-installed selected apps (implies -appsonly and
  never installs missing apps; run alone to upgrade all installed catalog apps).
  -health checks hardware, all NVMe/SSD drives, GPU status (NVIDIA, AMD or
  Intel), display events and Windows Update history.
  -undotweaks restores gaming settings from backups\gaming-settings.json.

Fresh Windows 11 setup
1. Connect to the internet. Extract the complete ZIP (keeping lib\ next to
   windows-setup.ps1) to a local folder and keep it there.
2. Save your work. Double-click windows-setup.cmd for the menu, or run from
   PowerShell in that folder, for example:
     .\windows-setup.cmd -profile gaming -tweaks -firefox
3. Approve UAC. Setup runs Windows Update until no eligible updates remain.
   System updates come first, then eligible Windows Update drivers. It skips
   feature upgrades, optional updates, firmware-class drivers, all AMD display
   drivers (including the iGPU) and primary NVIDIA display drivers.
4. Scripted restarts have a 60-second countdown. Press P to postpone or R to
   restart now. Add -norestart for manual restarts. Vendor installers may
   initiate their own restart. Sign in with the same administrator account,
   wait ~30 seconds for the temporary sign-in task and approve UAC again.
5. After setup, restart if requested and verify with your original flags plus
   -check.

Recovery
  - On resume, setup waits up to five minutes for networking and installers.
  - Setup records each installer before launch. If verification fails after
    an interruption, inspect the installation before using -cancelresume.
  - Limits are 12 update rounds, six restarts, three failed downloads and two
    install attempts per revision. Rerun the same command to restore a missing
    or expired sign-in task from saved progress.
  - Run windows-setup.cmd -cancelresume to remove the pending task and resume
    state. Tasks expire after seven days.

Hardware drivers
  - GeForce: verifies a matching WHQL Game Ready package for the card, Windows
    version and desktop/notebook class, checks signatures and verifies the
    active adapter. Add -nvidiaapp separately if wanted.
  - Radeon and AMD chipsets: checks AMD Software Adrenalin Edition separately
    from the signed display driver, and matches AM5/AM4 chipset pages. Choose
    Default and leave Factory Reset off. Use -noapps for driver-only Radeon
    setup.
  - Intel graphics: checks signed Intel display drivers in -check / -health
    and uses Intel Driver & Support Assistant for updates.
  - ASUS mainboards: fetches only matching LAN, Wi-Fi, Bluetooth, audio and
    USB-C drivers directly from ASUS with SHA-256 verification. Includes
    single-attempt PnPUtil recovery for generic USB Bluetooth Code 43.

Optional apps and flags (combine freely):
  -gaming      Game runtimes (VC++, DirectX, .NET 10) and Steam
  -battlenet   Battle.net   -epic Epic Games   -ea EA app
  -ubisoft     Ubisoft Connect   -gog GOG Galaxy   -sevenzip 7-Zip
  -firefox     Mozilla Firefox   -chrome Google Chrome
  -discord     Discord   -obs OBS Studio   -vlc VLC media player
  -hwinfo      HWiNFO alone
  -tuning      MSI Afterburner + RivaTuner, HWiNFO, CPU-Z, GPU-Z
  -riot        Valorant (EU), League of Legends (EUW)
  -other       Display Driver Uninstaller, OBS Studio
  -dev         Git, GitHub CLI, VS Code, Cursor, PowerShell 7, Python,
               Node.js, Rust + C++ Build Tools, CMake, Ninja, ripgrep, fd,
               jq, Antigravity, Claude Code, OpenCode, Codex CLI,
               Antigravity CLI
  -all         All app groups above (-gaming, -tuning, -riot, -other, -dev)
  -lghub       Logitech G HUB (separate from -all)
  -magician    Samsung Magician (verified signature + SHA-256, separate)
  -armoury     ASUS Armoury Crate + Corsair Aura Sync RAM plugin (separate)
  -nvidiaapp   NVIDIA App on GeForce PCs (separate)
  -tweaks      Game Mode on, DVR/mouse accel/Fast Startup off, Balanced on X3D
  -utc         Use UTC hardware clock for dual boot (independent of -tweaks)
  -resetgraphics  Clear legacy graphics overrides from older releases (alone)

Only look, change nothing:   windows-setup.cmd -check
Skip parts:                  -noupdate  -nodrivers  -noapps  -nogaming  -nodev
Diagnostics:                 windows-setup.cmd -diagnostics

Files the script writes, all in this folder:
  windows-setup-guide.txt   guide and current -check report (-guide refreshes)
  windows-diagnostics-*.zip optional local report from -diagnostics
  windows-setup.log         setup log across update restarts
  windows-setup-resume.json progress, driver checkpoints and resume state
  asus-drivers.txt          verified ASUS package metadata cache
  downloads\                temporary installers, cleaned up on exit
