#!/bin/bash
#
# make-app.sh - builds "Adult Filter.app": a menu bar ON/OFF sign and switch.
# Run once:  bash make-app.sh
# The app goes in /Applications, starts at login, and lives in the menu bar.

set -e

APP_NAME="Adult Filter"
APP="/Applications/$APP_NAME.app"
RAW="https://raw.githubusercontent.com/samuelthermitus-oss/UX/claude/gracious-cray-03274q/adult-content-filter"
SRC_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" 2>/dev/null && pwd || echo /nonexistent)"

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# Get the latest filter script (download; fall back to a local copy if offline).
if ! curl -fsSL "$RAW/adultfilter.sh" -o "$tmp/adultfilter.sh"; then
    if [ -f "$SRC_DIR/adultfilter.sh" ]; then
        cp "$SRC_DIR/adultfilter.sh" "$tmp/"
    else
        cp "$HOME/Documents/adult-content-filter/adultfilter.sh" "$tmp/"
    fi
fi

cat > "$tmp/app.applescript" <<'EOF'
use AppleScript version "2.4"
use framework "Foundation"
use framework "AppKit"
use scripting additions

property statusItem : missing value
property statusLine : missing value
property toggleItem : missing value

on run
	my performSelectorOnMainThread:"buildMenu:" withObject:(missing value) waitUntilDone:true
end run

on buildMenu:sender
	set statusItem to current application's NSStatusBar's systemStatusBar()'s statusItemWithLength:-1.0
	set theMenu to current application's NSMenu's alloc()'s initWithTitle:"Adult Filter"
	theMenu's setAutoenablesItems:false
	set statusLine to current application's NSMenuItem's alloc()'s initWithTitle:"" action:(missing value) keyEquivalent:""
	statusLine's setEnabled:false
	theMenu's addItem:statusLine
	theMenu's addItem:(current application's NSMenuItem's separatorItem())
	set toggleItem to current application's NSMenuItem's alloc()'s initWithTitle:"" action:"toggleFilter:" keyEquivalent:""
	toggleItem's setTarget:me
	theMenu's addItem:toggleItem
	theMenu's addItem:(current application's NSMenuItem's separatorItem())
	set quitItem to current application's NSMenuItem's alloc()'s initWithTitle:"Hide this sign (filter keeps its state)" action:"quitApp:" keyEquivalent:""
	quitItem's setTarget:me
	theMenu's addItem:quitItem
	statusItem's setMenu:theMenu
	my refreshStatus()
end buildMenu:

on filterIsOn()
	return ((do shell script "grep -q 'ADULT-FILTER BEGIN' /etc/hosts && echo yes || echo no") is "yes")
end filterIsOn

on refreshStatus()
	if statusItem is missing value then return
	if my filterIsOn() then
		(statusItem's button())'s setTitle:((character id 128994) & " Filter ON")
		statusLine's setTitle:"Adult websites are BLOCKED"
		toggleItem's setTitle:"Turn Filter OFF"
	else
		(statusItem's button())'s setTitle:((character id 128308) & " Filter OFF")
		statusLine's setTitle:"Adult websites are NOT blocked"
		toggleItem's setTitle:"Turn Filter ON"
	end if
end refreshStatus

on toggleFilter:sender
	set p to quoted form of (POSIX path of (path to resource "adultfilter.sh"))
	try
		if my filterIsOn() then
			do shell script p & " off" with prompt "Enter your password to turn the Adult Filter OFF." with administrator privileges
		else
			do shell script p & " on" with prompt "Enter your password to turn the Adult Filter ON." with administrator privileges
		end if
	on error errMsg number errNum
		if errNum is not -128 then
			activate
			display dialog "Something went wrong:" & return & errMsg buttons {"OK"} default button "OK" with title "Adult Filter" with icon stop
		end if
	end try
	my refreshStatus()
end toggleFilter:

on quitApp:sender
	quit
end quitApp:

on idle
	my refreshStatus()
	return 5
end idle

on quit
	set statusItem to missing value
	set statusLine to missing value
	set toggleItem to missing value
	continue quit
end quit
EOF

# Quit a running copy before rebuilding.
osascript -e 'quit app "Adult Filter"' >/dev/null 2>&1 || true
sleep 1

# Build the app (fall back to ~/Applications if /Applications isn't writable).
if ! { rm -rf "$APP" && osacompile -s -o "$APP" "$tmp/app.applescript"; } 2>/dev/null; then
    mkdir -p "$HOME/Applications"
    APP="$HOME/Applications/$APP_NAME.app"
    rm -rf "$APP"
    osacompile -s -o "$APP" "$tmp/app.applescript"
fi

cp "$tmp/adultfilter.sh" "$APP/Contents/Resources/adultfilter.sh"
chmod 755 "$APP/Contents/Resources/adultfilter.sh"

# Use the macOS padlock icon.
LOCK_ICON="/System/Library/CoreServices/CoreTypes.bundle/Contents/Resources/LockedIcon.icns"
[ -f "$LOCK_ICON" ] && cp "$LOCK_ICON" "$APP/Contents/Resources/applet.icns"

# Menu-bar-only app (no Dock icon while running).
defaults write "$APP/Contents/Info" LSUIElement -bool true
plutil -convert xml1 "$APP/Contents/Info.plist" 2>/dev/null || true

# Re-sign locally after adding files, so macOS doesn't call the app "damaged".
codesign --force --deep -s - "$APP" >/dev/null 2>&1 || true
touch "$APP"

# If the filter is already on, re-apply it with the new version.
if grep -q 'ADULT-FILTER BEGIN' /etc/hosts 2>/dev/null; then
    echo "The filter is ON - applying the new version (enter your Mac password):"
    sudo "$APP/Contents/Resources/adultfilter.sh" update || true
fi

# Start automatically at login, and start it now.
osascript -e "tell application \"System Events\" to if not (exists login item \"$APP_NAME\") then make login item at end with properties {path:\"$APP\", hidden:false}" >/dev/null 2>&1 || true
open "$APP"

echo ""
echo "✔ Done! Look at the top-right of your screen (menu bar):"
echo "    🟢 Filter ON   = adult websites blocked"
echo "    🔴 Filter OFF  = not blocked"
echo "  Click it to turn the filter on or off."
