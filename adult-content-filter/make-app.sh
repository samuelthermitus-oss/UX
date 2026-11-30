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

# Get the latest filter scripts (download; fall back to a local copy if offline).
for f in adultfilter.sh adfilter.sh; do
    if ! curl -fsSL "$RAW/$f" -o "$tmp/$f"; then
        if [ -f "$SRC_DIR/$f" ]; then cp "$SRC_DIR/$f" "$tmp/"
        else cp "$HOME/Documents/adult-content-filter/$f" "$tmp/"; fi
    fi
done

cat > "$tmp/app.applescript" <<'EOF'
use AppleScript version "2.4"
use framework "Foundation"
use framework "AppKit"
use scripting additions

property statusItem : missing value
property adultLine : missing value
property adultToggle : missing value
property adsLine : missing value
property adsToggle : missing value

on run
	my performSelectorOnMainThread:"buildMenu:" withObject:(missing value) waitUntilDone:true
end run

on makeItem(theTitle, theAction)
	set itm to current application's NSMenuItem's alloc()'s initWithTitle:theTitle action:theAction keyEquivalent:""
	if theAction is missing value then
		itm's setEnabled:false
	else
		itm's setTarget:me
	end if
	return itm
end makeItem

on buildMenu:sender
	set statusItem to current application's NSStatusBar's systemStatusBar()'s statusItemWithLength:-1.0
	set theMenu to current application's NSMenu's alloc()'s initWithTitle:"Filters"
	theMenu's setAutoenablesItems:false
	set adultLine to my makeItem("", missing value)
	set adultToggle to my makeItem("", "toggleAdult:")
	set adsLine to my makeItem("", missing value)
	set adsToggle to my makeItem("", "toggleAds:")
	theMenu's addItem:adultLine
	theMenu's addItem:adultToggle
	theMenu's addItem:(current application's NSMenuItem's separatorItem())
	theMenu's addItem:adsLine
	theMenu's addItem:adsToggle
	theMenu's addItem:(current application's NSMenuItem's separatorItem())
	theMenu's addItem:(my makeItem("Hide this sign (filters keep their state)", "quitApp:"))
	statusItem's setMenu:theMenu
	my refreshStatus()
end buildMenu:

on isOn(marker)
	return ((do shell script "grep -q '" & marker & "' /etc/hosts && echo yes || echo no") is "yes")
end isOn

on dot(flag)
	if flag then return (character id 128994)
	return (character id 128308)
end dot

on refreshStatus()
	if statusItem is missing value then return
	set a to my isOn("ADULT-FILTER BEGIN")
	set b to my isOn("AD-FILTER BEGIN")
	(statusItem's button())'s setTitle:((my dot(a)) & " Adult  " & (my dot(b)) & " Ads")
	if a then
		adultLine's setTitle:((my dot(a)) & " Adult filter is ON - adult sites blocked")
		adultToggle's setTitle:"Turn Adult Filter OFF"
	else
		adultLine's setTitle:((my dot(a)) & " Adult filter is OFF")
		adultToggle's setTitle:"Turn Adult Filter ON"
	end if
	if b then
		adsLine's setTitle:((my dot(b)) & " Ad filter is ON - ads & redirects blocked")
		adsToggle's setTitle:"Turn Ad Filter OFF"
	else
		adsLine's setTitle:((my dot(b)) & " Ad filter is OFF")
		adsToggle's setTitle:"Turn Ad Filter ON"
	end if
end refreshStatus

on runFilter(scriptName, marker, label)
	set p to quoted form of (POSIX path of (path to resource scriptName))
	if my isOn(marker) then
		set act to "off"
	else
		set act to "on"
	end if
	try
		do shell script p & " " & act with prompt "Enter your password to turn the " & label & " " & act & "." with administrator privileges
	on error errMsg number errNum
		if errNum is not -128 then
			activate
			display dialog "Something went wrong:" & return & errMsg buttons {"OK"} default button "OK" with title "Filters" with icon stop
		end if
	end try
	my refreshStatus()
end runFilter

on toggleAdult:sender
	my runFilter("adultfilter.sh", "ADULT-FILTER BEGIN", "Adult Filter")
end toggleAdult:

on toggleAds:sender
	my runFilter("adfilter.sh", "AD-FILTER BEGIN", "Ad Filter")
end toggleAds:

on quitApp:sender
	quit
end quitApp:

on idle
	my refreshStatus()
	return 5
end idle

on quit
	set statusItem to missing value
	set adultLine to missing value
	set adultToggle to missing value
	set adsLine to missing value
	set adsToggle to missing value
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

cp "$tmp/adultfilter.sh" "$tmp/adfilter.sh" "$APP/Contents/Resources/"
chmod 755 "$APP/Contents/Resources/adultfilter.sh" "$APP/Contents/Resources/adfilter.sh"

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
echo "✔ Done! Look at the top-right of your screen (menu bar):  🟢 Adult  🔴 Ads"
echo "    🟢 = filter ON,  🔴 = filter OFF"
echo "  Click it to turn each filter on or off."
