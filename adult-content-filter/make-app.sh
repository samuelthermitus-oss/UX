#!/bin/bash
#
# make-app.sh - builds "Adult Filter.app": a one-click ON/OFF toggle.
# Run once:  bash make-app.sh
# The app is placed in /Applications and added to your Dock.

set -e

APP_NAME="Adult Filter"
APP="/Applications/$APP_NAME.app"
RAW="https://raw.githubusercontent.com/samuelthermitus-oss/UX/claude/gracious-cray-03274q/adult-content-filter"
SRC_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" 2>/dev/null && pwd || echo /nonexistent)"

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# Get the filter script (local copy if available, else download it).
if [ -f "$SRC_DIR/adultfilter.sh" ]; then
    cp "$SRC_DIR/adultfilter.sh" "$tmp/"
elif [ -f "$HOME/Documents/adult-content-filter/adultfilter.sh" ]; then
    cp "$HOME/Documents/adult-content-filter/adultfilter.sh" "$tmp/"
else
    curl -fsSL "$RAW/adultfilter.sh" -o "$tmp/adultfilter.sh"
fi

cat > "$tmp/app.applescript" <<'EOF'
on run
	set p to quoted form of (POSIX path of (path to resource "adultfilter.sh"))
	set isOn to ((do shell script "grep -q 'ADULT-FILTER BEGIN' /etc/hosts && echo yes || echo no") is "yes")
	try
		if isOn then
			do shell script p & " off" with prompt "Enter your password to turn the Adult Filter OFF." with administrator privileges
			display dialog "Adult Filter is OFF." & return & return & "Click the app again to turn it back on." buttons {"OK"} default button "OK" with title "Adult Filter" with icon caution giving up after 6
		else
			do shell script p & " on" with prompt "Enter your password to turn the Adult Filter ON." with administrator privileges
			display dialog "Adult Filter is ON." & return & return & "Adult websites are now blocked in all browsers. Click the app again to turn it off." buttons {"OK"} default button "OK" with title "Adult Filter" with icon note giving up after 6
		end if
	on error errMsg number errNum
		if errNum is not -128 then
			display dialog "Something went wrong:" & return & errMsg buttons {"OK"} default button "OK" with title "Adult Filter" with icon stop
		end if
	end try
end run
EOF

# Build the app (fall back to ~/Applications if /Applications isn't writable).
if ! { rm -rf "$APP" && osacompile -o "$APP" "$tmp/app.applescript"; } 2>/dev/null; then
    mkdir -p "$HOME/Applications"
    APP="$HOME/Applications/$APP_NAME.app"
    rm -rf "$APP"
    osacompile -o "$APP" "$tmp/app.applescript"
fi

cp "$tmp/adultfilter.sh" "$APP/Contents/Resources/adultfilter.sh"
chmod 755 "$APP/Contents/Resources/adultfilter.sh"

# Use the macOS padlock icon.
LOCK_ICON="/System/Library/CoreServices/CoreTypes.bundle/Contents/Resources/LockedIcon.icns"
[ -f "$LOCK_ICON" ] && cp "$LOCK_ICON" "$APP/Contents/Resources/applet.icns"

# Re-sign locally after adding files, so macOS doesn't call the app "damaged".
codesign --force --deep -s - "$APP" >/dev/null 2>&1 || true
touch "$APP"

# Add to the Dock (once).
if ! defaults read com.apple.dock persistent-apps 2>/dev/null | grep -q "$APP_NAME.app"; then
    defaults write com.apple.dock persistent-apps -array-add \
        "<dict><key>tile-data</key><dict><key>file-data</key><dict><key>_CFURLString</key><string>$APP/</string><key>_CFURLStringType</key><integer>0</integer></dict></dict></dict>"
    killall Dock 2>/dev/null || true
fi

echo ""
echo "✔ Done! \"$APP_NAME\" is in your Dock and in $(dirname "$APP")."
echo "  Click it once to turn the filter ON, click again to turn it OFF."
