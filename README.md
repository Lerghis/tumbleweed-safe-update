# Tumbleweed Safe Update (`safe-update.sh`)

A two-stage upgrade wrapper for openSUSE Tumbleweed machines running NVIDIA GPUs.

## Why I Built This

So, while I was using my system I frequently ran the distribution upgrade and at some point, after a reboot, I was thrown into a text terminal (tty3) and no matter what I did I couldn't return back to my KDE Plasma environment. After looking that up I discovered that the issue had to do with a broken NVIDIA kernel module. The NVIDIA kernel module (kmp) is the bridge that lets the kernel talk to the NVIDIA graphics card. On openSUSE tumbleweed, because its a rolling release, kernel updates sometimes arrive a few hours or even days before the matching NVIDIA kernel module is synced in the online repositories (mirrors). When you run `zypper dup` during that short window, while the kernel and NVIDIA kmp version mismatch occurs, the graphics module fails to load at boot and the desktop environment drops you to a text terminal.

Because of that issue I found myself constantly refreshing the repositories and listing pending updates (`zypper refresh && zypper lu`) to check if the latest kernel and NVIDIA kmp versions match. This tedious, manual process was the reason behind my idea of automating distribution upgrade with a script.

In the mean time, I discovered that upgrading the system can crash the graphical session even if the upgrade does not concern the NVIDIA kmp. Running large `zypper dup` upgrades, which may replace core desktop components while using them, directly inside the desktop environment (like the KDE Plasma), can potentially crash it mid-upgrade and leave the packages half-installed. The solution to this is running the distribution upgrade in a virtual terminal session like tty or tmux.

To sum up, two major repetitive issues forced me to automate the distribution upgrade process:

1. **Kernel and NVIDIA Module Missmatches:** New Linux kernels (`kernel-default`) occasionally hit openSUSE mirrors before the matching NVIDIA Kernel Module (`nvidia-open-driver-G07-signed-kmp-default`). Running the distribution upgrade during that gap will result in the the system booting you into a text terminal.

2. **Desktop Session Crashes:** Running `zypper dup` in a graphical terminal can crash your desktop mid-upgrade.

`safe-update.sh` prevents both problems by checking for the mismatch first and by isolating the upgrade so a desktop restart can't break your system.

## How It Works

### Stage 1 Pre-Flight Checks (runs in your terminal)
* **Privileges & Filesystem Check:** Makes sure the script is running with sudo and that / is mounted read-write (rw) so zypper can install packages.
* **Disk Space:** Checks that / has enough free space (MIN_GB=10) for downloads.
* **Repo Sync & Pending State:** Runs `zypper refresh` to catch mirror errors, `zypper dup --dry-run` to check if any system component needs updating and `zypper ps -s` to detect if a reboot is pending from an earlier upgrade.
* **Kernel & NVIDIA Match:** Detects whichever NVIDIA KMP package you have installed, compares the latest repository kernel against the kernel that NVIDIA module targets, and stops cleanly if they don't line up.

### Stage 2: Isolated Upgrade & Post-Checks (runs via `systemd-run` + `tmux`)
* **Isolated Session:** Launches Stage 2 inside a virtual terminal (`tmux`) via systemd-run, so the upgrade survives even if the desktop environment closes or restarts. Why tmux over TTY? Because display mode-switching from KDE Plasma to tty3 (chvt 3 / TTYVHangup=yes) will freeze the screen and virtual terminals while NVIDIA desktop session still runs. Launching tmux inside systemd-run --scope puts the upgrade in its own systemd scope outside Konsole's process tree, so zypper dup keeps running even if KDE Plasma crashes or closes mid-upgrade.
* **Logging:** Saves the zypper dup output to /var/log/safe-dup.log.
* **Post-Upgrade Check:** Confirms the newly installed Kernel and NVIDIA kmp versions match on disk.
* **Secure Boot MOK Check:** Compares your running kernel against the installed one and checks zypper ps -s, prompting for a reboot only when you actually need one.

## Prerequisites

* **OS:** openSUSE Tumbleweed
* **GPU Driver:** NVIDIA proprietary or signed open kernel module (`nvidia-open-driver-G07-signed-kmp-default` or `G06`)
* **Required Tools:** `zypper`, `systemd`, `tmux`
* **Optional:** `mokutil` (for Secure Boot MOK enrollment detection)

Install `tmux` if it is not already on your system:
```bash
sudo zypper in tmux
```

## Installation & Usage

1. **Clone the repository:**
```bash
git clone https://github.com/Lerghis/tumbleweed-safe-update.git
cd tumbleweed-safe-update
```
Note: When you clone the repository, Git will download it into a new folder called "tumbleweed-safe-update" inside whichever directcory you ran the command from. In order to run the script you need to execute it from inside that specific path (YOUR-DIRECTORY/tumbleweed-safe-update). If you wish to run from anywhere link it globally in the optional step below.
2. **Make the script executable:**
```bash
chmod +x safe-update.sh
```

3. **Run the updater:**
```bash
sudo ./safe-update.sh
```

*(Optional)* Link it into `/usr/bin` to run it from any directory:
```bash
sudo ln -s "$(realpath safe-update.sh)" /usr/bin/safe-update
sudo safe-update
```

## Configuration & Logs

You can tweak the defaults at the top of `safe-update.sh`:
* `MIN_GB=10` — Minimum free space (in GB) required on `/`.
* `LOG_FILE="/var/log/safe-dup.log"` — Output log from the most recent `zypper dup` run.

## Recovery Note

openSUSE Tumbleweed automatically creates Btrfs / Snapper snapshots before and after each zypper transaction. If an upgrade ever goes sideways, pick Start bootloader from a read-only snapshot in GRUB, boot into the pre-update snapshot, and run sudo snapper rollback.
