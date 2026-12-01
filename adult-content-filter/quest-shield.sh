#!/bin/bash
#
# quest-shield.sh - turn ad + adult-site filtering on/off on a Meta Quest headset,
# from a Mac, over USB. Uses Android's "Private DNS" with AdGuard DNS (free).
#
# Usage:  ./quest-shield.sh on          # ads + adult sites blocked, SafeSearch (AdGuard Family)
#         ./quest-shield.sh on ads      # ads only (AdGuard Default)
#         ./quest-shield.sh off
#         ./quest-shield.sh status
#
# Needs once: Developer Mode enabled on the headset (Meta Horizon phone app),
# and "Allow USB debugging" accepted inside the headset.
# Android's adb tool is downloaded automatically from Google (no install needed).

set -u

DNS_FAMILY="family.adguard-dns.com"
DNS_ADS="dns.adguard-dns.com"

TOOLS_DIR="$HOME/Library/Application Support/SafeBrowsing"
ADB="$TOOLS_DIR/platform-tools/adb"
PT_URL="https://dl.google.com/android/repository/platform-tools-latest-darwin.zip"

red()   { printf '\033[31m%s\033[0m\n' "$*"; }
green() { printf '\033[32m%s\033[0m\n' "$*"; }
info()  { printf '  • %s\n' "$*"; }

get_adb() {
    if command -v adb >/dev/null 2>&1; then ADB="$(command -v adb)"; return; fi
    [ -x "$ADB" ] && return
    echo "Downloading Android connection tool (adb) from Google - one time only..."
    mkdir -p "$TOOLS_DIR"
    if ! curl -fsSL "$PT_URL" -o "$TOOLS_DIR/pt.zip"; then
        red "Download failed. Check your internet connection and try again."
        exit 1
    fi
    unzip -qo "$TOOLS_DIR/pt.zip" -d "$TOOLS_DIR" && rm -f "$TOOLS_DIR/pt.zip"
    xattr -dr com.apple.quarantine "$TOOLS_DIR/platform-tools" 2>/dev/null
}

wait_for_quest() {
    "$ADB" start-server >/dev/null 2>&1
    local tries=0 state
    while :; do
        state="$("$ADB" devices | awk 'NR>1 && $2!="" {print $2; exit}')"
        case "$state" in
            device) return 0 ;;
            unauthorized)
                [ $tries -eq 0 ] && echo "👉 Put on your headset and click \"Allow\" (tick \"Always allow from this computer\")." ;;
            *)
                [ $tries -eq 0 ] && echo "👉 Connect your Quest to this Mac with a USB-C cable and turn the headset on." ;;
        esac
        tries=$((tries + 1))
        if [ $tries -gt 60 ]; then
            red "No headset found."
            echo "  Check: cable plugged in, headset awake, Developer Mode ON in the Meta Horizon app."
            exit 1
        fi
        sleep 2
    done
}

q() { "$ADB" shell "$@" 2>/dev/null | tr -d '\r'; }

cmd_on() {
    local host="$DNS_FAMILY" label="ads + adult sites blocked, SafeSearch on"
    if [ "${1:-}" = "ads" ]; then host="$DNS_ADS"; label="ads blocked"; fi
    get_adb; wait_for_quest
    q settings put global private_dns_mode hostname
    q settings put global private_dns_specifier "$host"
    if [ "$(q settings get global private_dns_specifier)" = "$host" ] \
        && [ "$(q settings get global private_dns_mode)" = "hostname" ]; then
        green "✔ Quest Shield is ON ($label)."
        echo "  Restart the Quest browser (close it fully) so it picks up the filter."
        echo "  It works on every Wi-Fi network. You can unplug the cable now."
    else
        red "The headset did not accept the setting. Send a screenshot of this window."
        exit 1
    fi
}

cmd_off() {
    get_adb; wait_for_quest
    q settings put global private_dns_mode opportunistic
    q settings delete global private_dns_specifier >/dev/null
    green "✔ Quest Shield is OFF."
}

cmd_status() {
    get_adb; wait_for_quest
    local mode host
    mode="$(q settings get global private_dns_mode)"
    host="$(q settings get global private_dns_specifier)"
    if [ "$mode" = "hostname" ] && [ "$host" = "$DNS_FAMILY" ]; then
        green "Quest Shield: ON (ads + adult sites blocked)"
    elif [ "$mode" = "hostname" ] && [ "$host" = "$DNS_ADS" ]; then
        green "Quest Shield: ON (ads blocked)"
    else
        red "Quest Shield: OFF"
    fi
}

case "${1:-}" in
    on)     cmd_on "${2:-}" ;;
    off)    cmd_off ;;
    status) cmd_status ;;
    *)      echo "Usage: $0 {on [ads]|off|status}"; exit 1 ;;
esac
