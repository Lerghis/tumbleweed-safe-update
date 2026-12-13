\#!/bin/bash

# the minimum acceptable available disk space for the update  
MIN_GB=10

# run program as super user check
if [ "$EUID" -ne 0 ]; then
    echo "FAIL: Run with sudo."
    exit 1
fi
echo "PASS: Running as root."

# rw privileges on root folder (/) check
if ! mount | grep " / " | grep -q "rw,"; then
    echo "FAIL: Disk is read-only (ro)!"
    exit 1
fi
echo "PASS: Disk is mounted read-write (rw)."

# using command substitution to extract the text output of df into a variable
FREE_SPACE=$(df -BG / | awk 'NR==2 {print $4}' | tr -d 'G')

# free disk space check
if [ $FREE_SPACE -lt $MIN_GB ]; then
    echo "FAIL: Not enough space on disk for the update."
    exit 1
fi
echo "PASS: Disk has enough space for the update."

# repository sync - mirror errors check
if ! zypper --non-interactive refresh; then
    echo "FAIL: The update servers are acting up right now. Try again later."
    exit 1
fi
echo "PASS: All latest updates are available."

# sort -V: sorts the result by version
# tail -n 1: grabs the latest version
# cut -d '-' -f1: splits text before the "-" and then keeps the first piece before the first - 
# kernel vs NVIDIA version match check
KERNEL_VER=$(zypper se -s -x kernel-default | awk -F '|' '/kernel-default/ {print $4}' | tr -d ' ' | sort -V | tail -n 1 | cut -d '-' -f1)

NVIDIA_KERNEL_VER=$(zypper se -s -x nvidia-open-driver-G07-signed-kmp-default | awk -F '|' '/nvidia.*default/ {print $4}' | awk -F'_k' '{print $2}' | tr -d ' ' | sort -V | tail -n 1 | cut -d '_' -f1)

#Guard against empty variables case
if [ -z "$KERNEL_VER" ] || [ -z "$NVIDIA_KERNEL_VER" ]; then
    echo "FAIL: Could not detect Kernel or NVIDIA version from repositories."
    exit 1
fi

if [ "$KERNEL_VER" != "$NVIDIA_KERNEL_VER" ]; then
    echo "FAIL: Kernel and the NVIDIA driver versions mismatch."
    exit 1
fi
echo "PASS: Kernel and NVIDIA driver versions match."
