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

