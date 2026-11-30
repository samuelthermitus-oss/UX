#!/bin/bash
#
# adfilter.sh - Ad, pop-up, redirect and malware filter for macOS
#
# Usage:  sudo ./adfilter.sh on       # activate
#         sudo ./adfilter.sh off      # deactivate
#         sudo ./adfilter.sh update   # refresh the blocklist (while on)
#              ./adfilter.sh status
#
# How it works:
#   1. Hosts file: ~100k known ad, tracking, pop-under/redirect and malware
#      domains (StevenBlack/hosts unified list) are blocked system-wide, so
#      every browser and app stops loading them.
#   2. Browser policies: pop-up blocking, Chrome's "abusive experience" and
#      "intrusive ads" protection, and Firefox's strict tracking protection.
#
# Domains you want to allow again: add them (one per line) to
#   /Library/Application Support/AdultFilter/ad-allowlist.txt  then run "update".

set -u

BLOCKLIST_URL="https://raw.githubusercontent.com/StevenBlack/hosts/master/hosts"

HOSTS_FILE="${HOSTS_FILE:-/etc/hosts}"
STATE_DIR="${STATE_DIR:-/Library/Application Support/AdultFilter}"
ALLOW_LIST="$STATE_DIR/ad-allowlist.txt"
EXTRA_LIST="$STATE_DIR/ad-custom-blocklist.txt"
MANAGED_DIR="${MANAGED_DIR:-/Library/Managed Preferences}"
CHROMIUM_IDS="com.google.Chrome com.microsoft.Edge com.brave.Browser com.vivaldi.Vivaldi com.operasoftware.Opera org.chromium.Chromium"

# Browser ad-blocker auto-installed by policy (free, open source, by Raymond Hill).
UBOL_CHROME="ddkjiahejlhfcafbddmgiahcphecmpfh;https://clients2.google.com/service/update2/crx"
UBO_FIREFOX='{"uBlock0@raymondhill.net":{"installation_mode":"force_installed","install_url":"https://addons.mozilla.org/firefox/downloads/latest/ublock-origin/latest.xpi"}}'

BEGIN_MARK="# >>> AD-FILTER BEGIN (managed by adfilter.sh - do not edit) >>>"
END_MARK="# <<< AD-FILTER END <<<"

# Fallback list (ad networks known for pop-ups, pop-unders and forced redirects).
BUILTIN_DOMAINS="
doubleclick.net googlesyndication.com pagead2.googlesyndication.com adservice.google.com
googleadservices.com ad.doubleclick.net securepubads.g.doubleclick.net
popads.net popcash.net propellerads.com propellerclick.com onclickads.net onclkds.com
adsterra.com adsterratools.com exoclick.com exosrv.com juicyads.com trafficjunky.net
trafficjunky.com adcash.com hilltopads.net clickadu.com mgid.com revcontent.com
taboola.com outbrain.com zedo.com adnxs.com criteo.com criteo.net pubmatic.com
rubiconproject.com openx.net advertising.com adform.net smartadserver.com
a-ads.com bidvertiser.com admaven.com ad-maven.com richpartners.co monetag.com
galaksion.com clickaine.com trafficstars.com tsyndicate.com plugrush.com
adskeeper.com adskeeper.co.uk realsrv.com magsrv.com pushame.com pushnami.com
notix.io push.express
"

red()   { printf '\033[31m%s\033[0m\n' "$*"; }
green() { printf '\033[32m%s\033[0m\n' "$*"; }
info()  { printf '  • %s\n' "$*"; }

need_root() {
    if [ "$(id -u)" -ne 0 ]; then
        red "This command needs administrator rights. Run:  sudo $0 $1"
        exit 1
    fi
}

is_on() { grep -qF "$BEGIN_MARK" "$HOSTS_FILE" 2>/dev/null; }

flush_dns() {
    dscacheutil -flushcache 2>/dev/null
    killall -HUP mDNSResponder 2>/dev/null
}

strip_hosts_block() {
    local tmp
    tmp="$(mktemp)"
    awk -v b="$BEGIN_MARK" -v e="$END_MARK" '
        $0 == b {skip=1; next}
        $0 == e {skip=0; next}
        !skip   {print}
    ' "$HOSTS_FILE" > "$tmp"
    cat "$tmp" > "$HOSTS_FILE"
    rm -f "$tmp"
}

build_blocklist() {
    local dl
    dl="$(mktemp)"
    if curl -fsSL --max-time 90 "$BLOCKLIST_URL" -o "$dl" 2>/dev/null \
        && [ "$(grep -c '^0\.0\.0\.0 ' "$dl")" -gt 10000 ]; then
        info "Downloaded online ad/malware blocklist ($(grep -c '^0\.0\.0\.0 ' "$dl") domains)" >&2
        grep '^0\.0\.0\.0 ' "$dl" | awk '$2 != "0.0.0.0" {print "0.0.0.0 " $2}'
    else
        info "Could not download the online blocklist - using the built-in list" >&2
    fi
    rm -f "$dl"

    for d in $BUILTIN_DOMAINS; do
        echo "0.0.0.0 $d"
    done

    if [ -f "$EXTRA_LIST" ]; then
        grep -v '^[[:space:]]*#' "$EXTRA_LIST" | while read -r d; do
            [ -n "$d" ] && echo "0.0.0.0 $d"
        done
    fi
}

apply_hosts_block() {
    local list allow
    list="$(mktemp)"
    allow="$(mktemp)"
    [ -f "$ALLOW_LIST" ] && grep -v '^[[:space:]]*#' "$ALLOW_LIST" | tr -d ' \t\r' | grep . > "$allow"
    build_blocklist | awk -v af="$allow" '
        BEGIN { while ((getline a < af) > 0) allow[a]=1 }
        !seen[$2]++ && !($2 in allow)
    ' > "$list"
    strip_hosts_block
    {
        echo ""
        echo "$BEGIN_MARK"
        cat "$list"
        echo "$END_MARK"
    } >> "$HOSTS_FILE"
    info "Ad/redirect blocklist installed ($(wc -l < "$list" | tr -d ' ') entries)"
    rm -f "$list" "$allow"
}

# Firefox policies via distribution/policies.json (Mozilla's documented method).
# Usage: ff_policy set <PolicyName> '<json>'   |   ff_policy del <PolicyName>
ff_policy() {
    local app dir f js
    # Make sure the (unreliable) macOS-preferences policy source is not used instead.
    defaults delete /Library/Preferences/org.mozilla.firefox EnterprisePoliciesEnabled 2>/dev/null
    for app in /Applications/Firefox*.app; do
        [ -d "$app" ] || continue
        dir="$app/Contents/Resources/distribution"
        f="$dir/policies.json"
        mkdir -p "$dir"
        js="$(mktemp)"
        cat > "$js" <<'JS'
function run(argv) {
    ObjC.import('Foundation');
    var f = argv[0], op = argv[1], key = argv[2], val = argv[3];
    var data = {};
    var txt = ObjC.unwrap($.NSString.stringWithContentsOfFileEncodingError(f, $.NSUTF8StringEncoding, null));
    if (txt) { try { data = JSON.parse(txt); } catch (e) { data = {}; } }
    if (!data.policies) { data.policies = {}; }
    if (op === 'set') { data.policies[key] = JSON.parse(val); } else { delete data.policies[key]; }
    $(JSON.stringify(data, null, 2)).writeToFileAtomicallyEncodingError(f, true, $.NSUTF8StringEncoding, null);
}
JS
        osascript -l JavaScript "$js" "$f" "$1" "$2" "${3:-}" >/dev/null 2>&1
        rm -f "$js"
        [ -f "$f" ] && chmod 644 "$f"
    done
}

apply_browser_policies() {
    mkdir -p "$MANAGED_DIR"
    for id in $CHROMIUM_IDS; do
        defaults write "$MANAGED_DIR/$id" DefaultPopupsSetting -int 2 2>/dev/null
        defaults write "$MANAGED_DIR/$id" AbusiveExperienceInterventionEnforce -bool true 2>/dev/null
        defaults write "$MANAGED_DIR/$id" AdsSettingForIntrusiveAdsSites -int 2 2>/dev/null
        # Auto-install uBlock Origin Lite (blocks in-page ads and click-hijack redirects).
        defaults write "$MANAGED_DIR/$id" ExtensionInstallForcelist -array "$UBOL_CHROME" 2>/dev/null
        chmod 644 "$MANAGED_DIR/$id.plist" 2>/dev/null
    done
    for k in ExtensionSettings PopupBlocking EnableTrackingProtection; do
        defaults delete /Library/Preferences/org.mozilla.firefox "$k" 2>/dev/null
    done
    # Auto-install the full uBlock Origin in Firefox.
    ff_policy set ExtensionSettings "$UBO_FIREFOX"
    ff_policy set PopupBlocking '{"Default":true,"Locked":true}'
    ff_policy set EnableTrackingProtection '{"Value":true,"Cryptomining":true,"Fingerprinting":true,"Locked":true}'
    info "Browser pop-up & abusive-ad protection enabled"
    info "uBlock Origin installed in Firefox, uBlock Origin Lite in Chrome/Edge/Brave"
}

remove_browser_policies() {
    for id in $CHROMIUM_IDS; do
        defaults delete "$MANAGED_DIR/$id" DefaultPopupsSetting 2>/dev/null
        defaults delete "$MANAGED_DIR/$id" AbusiveExperienceInterventionEnforce 2>/dev/null
        defaults delete "$MANAGED_DIR/$id" AdsSettingForIntrusiveAdsSites 2>/dev/null
        defaults delete "$MANAGED_DIR/$id" ExtensionInstallForcelist 2>/dev/null
    done
    for k in ExtensionSettings PopupBlocking EnableTrackingProtection; do
        defaults delete /Library/Preferences/org.mozilla.firefox "$k" 2>/dev/null
        ff_policy del "$k"
    done
    info "Browser ad policies removed"
}

cmd_on() {
    need_root on
    mkdir -p "$STATE_DIR"
    [ -f "$ALLOW_LIST" ] || printf '# Domains to ALLOW even though the ad filter blocks them, one per line\n' > "$ALLOW_LIST"
    [ -f "$EXTRA_LIST" ] || printf '# Extra ad/redirect domains to block, one per line\n' > "$EXTRA_LIST"
    echo "Activating ad & redirect filter..."
    apply_hosts_block
    apply_browser_policies
    flush_dns
    green "✔ Ad & redirect filter is ON."
    echo "  Quit and reopen your browsers (Cmd+Q) so they pick up the filter."
}

cmd_off() {
    need_root off
    echo "Deactivating ad & redirect filter..."
    strip_hosts_block
    info "Ad/redirect blocklist removed"
    remove_browser_policies
    flush_dns
    green "✔ Ad & redirect filter is OFF."
}

cmd_update() {
    need_root update
    if ! is_on; then
        red "The ad filter is not active. Run: sudo $0 on"
        exit 1
    fi
    apply_hosts_block
    apply_browser_policies
    flush_dns
    green "✔ Ad blocklist updated."
}

cmd_status() {
    if is_on; then
        green "Ad & redirect filter: ON"
        count="$(awk -v b="$BEGIN_MARK" -v e="$END_MARK" '$0==b{f=1;next} $0==e{f=0} f' "$HOSTS_FILE" | wc -l | tr -d ' ')"
        info "Blocked ad/redirect domains: $count"
    else
        red "Ad & redirect filter: OFF"
    fi
}

case "${1:-}" in
    on|enable|start)    cmd_on ;;
    off|disable|stop)   cmd_off ;;
    update)             cmd_update ;;
    status)             cmd_status ;;
    *)
        echo "Ad, pop-up & redirect filter for macOS"
        echo "Usage: sudo $0 {on|off|update|status}"
        exit 1
        ;;
esac
