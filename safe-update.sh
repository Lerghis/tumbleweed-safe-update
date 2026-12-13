#!/bin/bash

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
