#!/bin/bash
#
# make-app.sh - builds "Safe Browsing.app", a menu bar switch for:
#   • Safe Mode  - blocks adult websites (adultfilter.sh)
#   • Ad Shield  - blocks ads, pop-ups and redirects (adfilter.sh)
# Run once:  bash make-app.sh
# The app goes in /Applications, starts at login, and lives in the menu bar.

set -e

APP_NAME="Safe Browsing"
APP="/Applications/$APP_NAME.app"
RAW="https://raw.githubusercontent.com/samuelthermitus-oss/UX/claude/gracious-cray-03274q/adult-content-filter"
SRC_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" 2>/dev/null && pwd || echo /nonexistent)"

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# Get the latest files (download; fall back to a local copy if offline).
for f in adultfilter.sh adfilter.sh icon.png; do
    if ! curl -fsSL "$RAW/$f" -o "$tmp/$f"; then
        if [ -f "$SRC_DIR/$f" ]; then cp "$SRC_DIR/$f" "$tmp/"
        elif [ -f "$HOME/Documents/adult-content-filter/$f" ]; then cp "$HOME/Documents/adult-content-filter/$f" "$tmp/"
        fi
    fi
done

cat > "$tmp/app.applescript" <<'EOF'
use AppleScript version "2.4"
use framework "Foundation"
use framework "AppKit"
use scripting additions

property statusItem : missing value
property safeItem : missing value
property adsItem : missing value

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
	set theMenu to current application's NSMenu's alloc()'s initWithTitle:"Safe Browsing"
	theMenu's setAutoenablesItems:false
	set safeItem to my makeItem("Safe Mode", "toggleSafe:")
	set adsItem to my makeItem("Ad Shield", "toggleAds:")
	theMenu's addItem:safeItem
	theMenu's addItem:(my makeItem("Blocks adult websites · SafeSearch on", missing value))
	theMenu's addItem:(current application's NSMenuItem's separatorItem())
	theMenu's addItem:adsItem
	theMenu's addItem:(my makeItem("Blocks ads, pop-ups & redirects", missing value))
	theMenu's addItem:(current application's NSMenuItem's separatorItem())
	theMenu's addItem:(my makeItem("Hide icon", "quitApp:"))
	statusItem's setMenu:theMenu
	my refreshStatus()
end buildMenu:

on isOn(marker)
	return ((do shell script "grep -q '" & marker & "' /etc/hosts && echo yes || echo no") is "yes")
end isOn

on setIcon(symbolName, fallbackText, tip)
	set btn to statusItem's button()
	set img to missing value
	try
		set img to current application's NSImage's imageWithSystemSymbolName:symbolName accessibilityDescription:tip
	end try
	if img is missing value then
		btn's setTitle:fallbackText
	else
		img's setTemplate:true
		btn's setImage:img
		btn's setTitle:""
	end if
	btn's setToolTip:tip
end setIcon

on refreshStatus()
	if statusItem is missing value then return
	set a to my isOn("ADULT-FILTER BEGIN")
	set b to my isOn("AD-FILTER BEGIN")
	if a then
		safeItem's setState:1
	else
		safeItem's setState:0
	end if
	if b then
		adsItem's setState:1
	else
		adsItem's setState:0
	end if
	if a and b then
		my setIcon("checkmark.shield.fill", "Safe: ON", "Safe Browsing - Safe Mode and Ad Shield are on")
	else if a or b then
		my setIcon("shield.lefthalf.filled", "Safe: 1/2", "Safe Browsing - one protection is on")
	else
		my setIcon("shield.slash", "Safe: OFF", "Safe Browsing - all protections are off")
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
		do shell script p & " " & act with prompt "Safe Browsing wants to turn " & label & " " & act & "." with administrator privileges
	on error errMsg number errNum
		if errNum is not -128 then
			activate
			display dialog "Something went wrong:" & return & errMsg buttons {"OK"} default button "OK" with title "Safe Browsing" with icon stop
		end if
	end try
	my refreshStatus()
end runFilter

on toggleSafe:sender
	my runFilter("adultfilter.sh", "ADULT-FILTER BEGIN", "Safe Mode")
end toggleSafe:

on toggleAds:sender
	my runFilter("adfilter.sh", "AD-FILTER BEGIN", "Ad Shield")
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
	set safeItem to missing value
	set adsItem to missing value
	continue quit
end quit
EOF

# Remove the previous version ("Adult Filter") if present.
osascript -e 'quit app "Adult Filter"' >/dev/null 2>&1 || true
osascript -e "quit app \"$APP_NAME\"" >/dev/null 2>&1 || true
sleep 1
osascript -e 'tell application "System Events" to if exists login item "Adult Filter" then delete login item "Adult Filter"' >/dev/null 2>&1 || true
rm -rf "/Applications/Adult Filter.app" "$HOME/Applications/Adult Filter.app" 2>/dev/null || true

# Build the app (fall back to ~/Applications if /Applications isn't writable).
if ! { rm -rf "$APP" && osacompile -s -o "$APP" "$tmp/app.applescript"; } 2>/dev/null; then
    mkdir -p "$HOME/Applications"
    APP="$HOME/Applications/$APP_NAME.app"
    rm -rf "$APP"
    osacompile -s -o "$APP" "$tmp/app.applescript"
fi

cp "$tmp/adultfilter.sh" "$tmp/adfilter.sh" "$APP/Contents/Resources/"
chmod 755 "$APP/Contents/Resources/adultfilter.sh" "$APP/Contents/Resources/adfilter.sh"

# App icon: build an .icns from icon.png with macOS's own sips + iconutil.
if [ -f "$tmp/icon.png" ]; then
    iconset="$tmp/AppIcon.iconset"
    mkdir -p "$iconset"
    for s in 16 32 128 256 512; do
        sips -z $s $s "$tmp/icon.png" --out "$iconset/icon_${s}x${s}.png" >/dev/null 2>&1 || true
        d=$((s * 2))
        sips -z $d $d "$tmp/icon.png" --out "$iconset/icon_${s}x${s}@2x.png" >/dev/null 2>&1 || true
    done
    if iconutil -c icns "$iconset" -o "$APP/Contents/Resources/applet.icns" 2>/dev/null; then
        # Newer macOS applets also carry an asset-catalog icon that would win; remove it.
        rm -f "$APP/Contents/Resources/Assets.car"
        defaults delete "$APP/Contents/Info" CFBundleIconName >/dev/null 2>&1 || true
        defaults write "$APP/Contents/Info" CFBundleIconFile -string applet
    fi
fi

# Menu-bar-only app (no Dock icon while running), nicer name in dialogs.
defaults write "$APP/Contents/Info" LSUIElement -bool true
defaults write "$APP/Contents/Info" CFBundleName -string "$APP_NAME"
defaults write "$APP/Contents/Info" CFBundleIdentifier -string "local.safebrowsing.app"
plutil -convert xml1 "$APP/Contents/Info.plist" 2>/dev/null || true

# Re-sign locally after changes, so macOS doesn't call the app "damaged".
codesign --force --deep -s - "$APP" >/dev/null 2>&1 || true
touch "$APP"

# If filters are already on, re-apply them with the new version.
if grep -q 'ADULT-FILTER BEGIN' /etc/hosts 2>/dev/null || grep -q 'AD-FILTER BEGIN' /etc/hosts 2>/dev/null; then
    echo "Applying the new version to your active protections (enter your Mac password):"
    grep -q 'ADULT-FILTER BEGIN' /etc/hosts && sudo "$APP/Contents/Resources/adultfilter.sh" update || true
    grep -q 'AD-FILTER BEGIN' /etc/hosts && sudo "$APP/Contents/Resources/adfilter.sh" update || true
fi

# Start automatically at login, and start it now.
osascript -e "tell application \"System Events\" to if not (exists login item \"$APP_NAME\") then make login item at end with properties {path:\"$APP\", hidden:false}" >/dev/null 2>&1 || true
open "$APP"

echo ""
echo "✔ Done! Safe Browsing is in your menu bar (shield icon, top-right of the screen)."
echo "  Click it and choose Safe Mode or Ad Shield to switch each one on or off (✓ = on)."
