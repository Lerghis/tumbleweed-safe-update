#!/bin/bash

# --- Shared Constants ---
MIN_GB=10 # the minimum acceptable available disk space for the update 
LOG_FILE="/var/log/safe-dup.log"  # /var/log/ directory because is the home for system and root-level logs
INSTALLED_NVIDIA_KMP=$(zypper se -si "nvidia*kmp-default" | awk -F'|' '/kmp-default/ {print $2}' | tr -d ' ' | head -n 1) # detects installed NVIDIA kmp package

# --- SECTION 1: STAGE 2 (Runs the distribution upgrade and post-upgrade checks when re-launched on the tmux session) ---
if [ "$1" = "--stage2" ]; then
    echo " === STAGE 2: RUNNING ON TERMINAL MULTIPLEXER ==="
    echo ""
    read -rp "Press Enter to start the distribution upgrade..."
    
    # Step 1: Run zypper dup and exit if it finished with error code
    echo "Running distribution upgrade..."
    zypper dup | tee "$LOG_FILE"
    DUP_EXIT=${PIPESTATUS[0]} # we use PIPESTATUS to grab the exit code of the first command in the pipe, because $? would check the status code of tee

    if [ "$DUP_EXIT" -ne 0 ] && [ "$DUP_EXIT" -ne 106 ] && [ "$DUP_EXIT" -ne 107 ]; then
        echo "FAIL: zypper dup exited with erro code $DUP_EXIT. Check $LOG_FILE!"
        echo "----------------------------------------------------------------------------------"
        read -rp "Press Enter to close tmux without rebooting..."
        exit 1
    fi
    echo "PASS: zypper dup completed cleanly."
    echo "-----------------------------------"
    
    # Step 2: Run post update checks - verify the newly installed Kernel vs Nvidia kernel module
    NEW_INSTALLED_KERNEL=$(zypper se -si -x kernel-default | awk -F '|' '/kernel-default/ {print $4}' | tr -d ' ' | sort -V | tail -n 1 | cut -d '-' -f1)
    NEW_INSTALLED_NVIDIA=$(zypper se -si -x "$INSTALLED_NVIDIA_KMP" | awk -F'|' '/kmp-default/ {print $4}' | awk -F '_k' '{print $2}' | cut -d '_' -f1 | sort -V | tail -n 1)
    
    if [ "$NEW_INSTALLED_KERNEL" != "$NEW_INSTALLED_NVIDIA" ]; then
        echo "CRITICAL: Installed kernel ($NEW_INSTALLED_KERNEL) and NVIDIA kernel module ($NEW_INSTALLED_NVIDIA) do not match!"
        echo "Do NOT reboot normally. Check $LOG_FILE or boot an older kernel snapshot with Snapper"
        read -rp "Press Enter to exit without rebooting..."
        exit 1
    fi
    echo "PASS: Installed kernel ($NEW_INSTALLED_KERNEL) and NVIDIA kernel module ($NEW_INSTALLED_NVIDIA) match!"
    echo "------------------------------------------------------------------------"
    
    # Step 3: Check for pending Secure Boot Keys (mokutil)
    if command -v mokutil >/dev/null \
        && mokutil --sb-state 2>/dev/null | grep -q "SecureBoot enabled" \
        && [ -n "$(mokutil --list-new 2>/dev/null)" ]; then
        echo "================================================================="
        echo "WARNING: New Secure Boot MOK key detected!"
        echo "When your PC reboots, a blue 'MOK Management' screen will appear."
        echo "Select: Enroll MOK -> Continue -> Yes -> Enter root password."
        echo "================================================================="
    else
        echo "PASS: No pending Secure Boot MOK enrollment needed."
        echo "---------------------------------------------------"
    fi 
    
    #Step 4: Final summary and manual reboot confirmation if kernel or core libraries updated
    CURRENT_KERNEL=$(uname -r | cut -d '-' -f1)
    PS_OUTPUT=$(zypper ps -s)
    echo "$PS_OUTPUT"

    if [ "$CURRENT_KERNEL" != "$NEW_INSTALLED_KERNEL" ]; then
        echo ""
        echo "System reboot is recommended (Kernel: $CURRENT_KERNEL -> $NEW_INSTALLED_KERNEL with NVIDIA module $NEW_INSTALLED_NVIDIA)."
        read -rp "Press Enter to reboot now (or Ctrl+C to cancel and return to Konsole...)"
        reboot
    elif echo "$PS_OUTPUT" | grep -q "Reboot is suggested"; then
        echo ""
        read -rp "Press Enter to reboot now (or Ctrl+C to cancel and return to Konsole...)"
        reboot
    else
        echo ""
        read -rp "Press Enter to close tmux and return to Konsole..."
        exit 0
    fi
fi
# --- SECTION 2: STAGE 1 (Runs the pre-flight checks in konsole) ---

# ***************************************************************
# Milestone 1: Root privilege and read-write file system checks
# *************************************************************** 

echo " === STAGE 1: RUNNING ON KONSOLE ==="

if [ "$EUID" -ne 0 ]; then
    echo "FAIL: Run with sudo."
    echo "--------------------"
    exit 1
fi
echo ""
echo "PASS: Running as root."
echo "----------------------"

# prompting the user of what is about to happen in the first stage of the script
read -rp "You are about to start the pre-flight checks, the safety conditions before running the actual update. Press Enter to proceed..."
echo ""
if ! mount | grep " / " | grep -q "rw,"; then
    echo "FAIL: Disk is read-only (ro)!"
    echo "-----------------------------"
    exit 1
fi
echo "PASS: Disk is mounted read-write (rw)."
echo "--------------------------------------"

# ********************************************
# Milestone 2: Disk space availability check
# ******************************************** 

# using command substitution to extract the text output of df into a variable
FREE_SPACE=$(df -BG / | awk 'NR==2 {print $4}' | tr -d 'G')

if [ "$FREE_SPACE" -lt "$MIN_GB" ]; then
    echo "FAIL: Not enough space on disk for the update."
    echo "----------------------------------------------"
    exit 1
fi
echo "PASS: Disk has enough space for the update."
echo "-------------------------------------------"

# ****************************************************
# Milestone 3: Repository sync - mirror errors check
# ****************************************************

echo "Checking for the latest available repositories..."
echo "-------------------------------------------------"
#Step 1: Sync the online repositories
if ! zypper --non-interactive refresh; then
    echo "FAIL: The update servers are acting up right now. Try again later."
    echo "------------------------------------------------------------------"
    exit 1
fi
echo "---------------------------------------------------------------------------------------"
echo "PASS: Repositories synced cleanly-Your PC now has the newest list of available packages"
echo "---------------------------------------------------------------------------------------"

# Step 2: Check if any packages on the system actually need updating
if  zypper --non-interactive dup --dry-run | grep -q "Nothing to do."; then
    echo "System's internal packages are up to date. Nothing to do."
    echo "---------------------------------------------------------"
    
    # Step 3: Check if a reboot is pending since the last system update
    echo "Checking if reboot is required since the last update..."
    PS_OUTPUT=$(zypper ps -s)
    echo "$PS_OUTPUT"

    if echo "$PS_OUTPUT" | grep  -q "Reboot is suggested"; then
        echo ""
        read -rp "Press Enter to reboot now (or Ctrl+C to cancel...)"
        reboot
    else 
        exit 0
    fi
fi
echo "PASS: Pending updates detected. Checking kernel and NVIDIA module compatibility..."
echo "----------------------------------------------------------------------------------"
# *******************************************************
# Milestone 4: Kernel vs NVIDIA kmp version match check
# *******************************************************

# Step 1: Fetch running kernel, latest repo kernel, and latest NVIDIA kernel module (kmp)
CURRENT_KERNEL=$(uname -r | cut -d '-' -f1) # detects running kernel version
KERNEL_VER=$(zypper se -s -x kernel-default | awk -F '|' '/kernel-default/ {print $4}' | tr -d ' ' | sort -V | tail -n 1 | cut -d '-' -f1) # checks online repos and extracts the newest Linux kernel version
NVIDIA_KERNEL_VER=$(zypper se -s -x "$INSTALLED_NVIDIA_KMP" | awk -F '|' '/kmp-default/ {print $4}' | awk -F'_k' '{print $2}' | cut -d '_' -f1 | sort -V | tail -n 1) # checks online repos and extracts the latest NVIDIA kmp, the target kernel version that this NVIDIA package was built for

# Step 2: Guard against empty variables case
if [ -z "$KERNEL_VER" ] || [ -z "$NVIDIA_KERNEL_VER" ]; then
    echo "FAIL: Could not detect Kernel or NVIDIA kmp version from repositories."
    echo "----------------------------------------------------------------------"
    exit 1
fi

# Step 3 & 4: Check kernel update availability and verify NVIDIA kmp sync
if [ "$KERNEL_VER" != "$NVIDIA_KERNEL_VER" ]; then
    echo "FAIL: Version mismatch between repository Linux kernel ($KERNEL_VER) and NVIDIA kernel module ($NVIDIA_KERNEL_VER)."
    echo "The openSUSE and NVIDIA repositories are currently out of sync. Wait a few hours to 1-3 days and run the script again."
    echo "----------------------------------------------------------------------------------------------------------------------"
    exit 1
fi

if [ "$CURRENT_KERNEL" == "$KERNEL_VER" ]; then
    echo "PASS: No new kernel update available (already on $CURRENT_KERNEL). Continuing with standard package updates..."
    echo "----------------------------------------------------------------------------------------------------"
else
    echo "PASS: New kernel ($KERNEL_VER) and NVIDIA kernel module ($NVIDIA_KERNEL_VER) match."
    echo "--------------------------------------------------------------"
fi

# Step 5: All checks passed. Now we hand off to tmux
read -rp "All pre-flight checks passed! Press Enter to switch to a virtual terminal session (tmux) and start the update (or Ctrl+C to cancel...)"

# ****************************************************************
# Milestone 5: tmux handoff, Upgrade, Post-Checks, Reboot prompt
# ****************************************************************

if ! command -v tmux >/dev/null; then
    echo "FAIL: 'tmux' is not installed. Install it first with: sudo zypper in tmux"
    echo "-------------------------------------------------------------------------"
    exit 1
fi
# This part of the code relaunches the script with --stage2 as its argument and runs it inside a new tmux session.

# $0 holds the shortcut of the script
# realpath turns the shortcut into the exact address on the hard drive
# using command substitution we store the result into a varibale (SCRIPT_PATH)
SCRIPT_PATH=$(realpath "$0")

# systemd-run will supervise launching stage 2 of the script
# --scope attaches the second launch of the script to current konsole screen and puts it inside a protective bubble to avoid crashes
# --unit=safe-dup-session gives the protective bubble a custom name
#
# tmux new session -s safe-dup launches the terminal virtual wrapper in a new session, names it "safe-dup", and displays inside the konsole window
# "$SCRIPT_PATH --stage2" tells tmux to launch the script a second time with --stage 2 as its first argument ($1), which triggers the Stage 2 if block at the top
systemd-run --scope --unit=safe-dup-session \
    tmux new-session -s safe-dup "$SCRIPT_PATH --stage2"
