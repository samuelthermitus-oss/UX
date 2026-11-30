#!/bin/bash
# Double-click in Finder to run. You'll be asked for your Mac password.
cd "$(dirname "$0")"
sudo ./adultfilter.sh status
echo
read -n 1 -s -r -p "Press any key to close..."
