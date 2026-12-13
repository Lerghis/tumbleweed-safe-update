#!/bin/bash

MIN_GB=10

echo $EUID

if [ "$EUID" -ne 0 ]
then
 echo "You need root privileges in order to run this script."
 echo "Run it using sudo."
 exit 1
fi

echo "PASS: Running as root."

if mount | grep " / " | grep -q "rw,"
then
 echo "PASS: Root filesystem is mounted read-write (rw)."
else
 echo "FAIL: Root filesystem is read-only (ro)!"
 exit 1
fi

# using command substitution to extract the text output of df into a variable
FREE_SPACE=$(df -BG / | awk 'NR==2 {print $4}' | tr -d 'G')

# free disk space check
if [ $FREE_SPACE -lt $MIN_GB ]; then
    echo "FAIL: Not enough space on disk for the update."
    exit 1
fi
echo "PASS: Disk has enough space for the update."
