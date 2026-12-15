#!/bin/bash

# --- SECTION 1: STAGE 2 (Runs the distribution upgrade and post-upgrade checks only when re-launched on tty3) ---
if [ "$1" = "--stage2" ]; then
    exit 0
fi

# --- SECTION 2: STAGE 1 (Runs the pre-flight checks in konsole) ---

# the minimum acceptable available disk space for the update  
MIN_GB=10

# *************************************************************
# Milestone 1: Root privilege and read-write file system checks
# ************************************************************* 

if [ "$EUID" -ne 0 ]; then
    echo "FAIL: Run with sudo."
    exit 1
fi
echo "PASS: Running as root."

# prompting the user of what is about to happen in the first stage of the script
read -rp "You are about to start the pre-flight checks, the safety conditions before running the actual update. Press <Enter> to proceed"

if ! mount | grep " / " | grep -q "rw,"; then
    echo "FAIL: Disk is read-only (ro)!"
    exit 1
fi
echo "PASS: Disk is mounted read-write (rw)."

# ******************************************
# Milestone 2: Disk space availability check
# ****************************************** 

# using command substitution to extract the text output of df into a variable
FREE_SPACE=$(df -BG / | awk 'NR==2 {print $4}' | tr -d 'G')

if [ $FREE_SPACE -lt $MIN_GB ]; then
    echo "FAIL: Not enough space on disk for the update."
    exit 1
fi
echo "PASS: Disk has enough space for the update."

# **************************************************
# Milestone 3: Repository sync - mirror errors check
# **************************************************

if ! zypper --non-interactive refresh; then
    echo "FAIL: The update servers are acting up right now. Try again later."
    exit 1
fi
echo "PASS: All latest updates are available."

# sort -V: sorts the result by version
# tail -n 1: grabs the latest version
# cut -d '-' -f1: splits text before the "-" and then keeps the first piece before the first - 

# *************************************************
# Milestone 4: Kernel vs NVIDIA version match check
# *************************************************

# Step 1: Detect installed NVIDIA kmp package
INSTALLED_NVIDIA_PKG=$(zypper se -si "nvidia*kmp-default" | awk -F'|' '/kmp-default/ {print $2}' | tr -d ' ' | head -n 1)

# Step 2: Fetch running kernel, latest repo kernel, and latest NVIDIA target kernel
CURRENT_KERNEL=$(uname -r | cut -d '-' -f1)
KERNEL_VER=$(zypper se -s -x kernel-default | awk -F '|' '/kernel-default/ {print $4}' | tr -d ' ' | sort -V | tail -n 1 | cut -d '-' -f1)
NVIDIA_KERNEL_VER=$(zypper se -s -x $INSTALLED_NVIDIA_PKG | awk -F '|' '/kmp-default/ {print $4}' | awk -F'_k' '{print $2}' | tr -d ' ' | sort -V | tail -n 1 | cut -d '_' -f1)

# Step 3: Guard against empty variables case
if [ -z "$KERNEL_VER" ] || [ -z "$NVIDIA_KERNEL_VER" ]; then
    echo "FAIL: Could not detect Kernel or NVIDIA version from repositories."
    exit 1
fi

# Step 4: Check if a kernel update is even available
if [ "$CURRENT_KERNEL" == "$KERNEL_VER" ]; then
    echo "INFO: No new kernel update available (already on $CURRENT_KERNEL)."
    exit 0
fi

# Step 5: Check if repo kernel and NVIDIA module match
if [ "$KERNEL_VER" != "$NVIDIA_KERNEL_VER" ]; then
    echo "FAIL: Kernel and the NVIDIA driver versions mismatch."
    echo "Latest kernel version: $KERNEL_VER"
    echo "Latest nvidia-kmp-kernel: $NVIDIA_KERNEL_VER"
    exit 1
fi
echo "PASS: new kernel $KERNEL_VER and NVIDIA driver $NVIDIA_KERNEL_VER versions match."

# Step 6: All checks passed. Now we hand off to tty3
read -rp "All pre-flight checks passed! Press <Enter> to switch to TTY3 and start the update..."

# ****************************************************************
# Milestone 5: TTY3 handoff, Upgrade, Post-Checks, Reboot prompt
# ****************************************************************

# This part of the code relaunches the script with --stage2 as its argument in order to run
# inside TTY3 and enter the if block at the start which runs the distribution upgrade.

SCRIPT_PATH=$(realpath "$0")

systemd-run --unit=safe-dup-stage2 \
    -p StandardInput=tty \
    -p StandardOutput=tty \
    -p StandardError=tty \
    -p TTYPath=/dev/tty3 \
    "$SCRIPT_PATH" --stage2 # this tells systemd-run to launch the script automatically with --stage2

chvt 3
