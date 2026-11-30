#!/bin/bash
#
# adultfilter.sh - Adult content filter for macOS
#
# Usage:  sudo ./adultfilter.sh on       # activate the filter
#         sudo ./adultfilter.sh off      # deactivate and restore previous settings
#         sudo ./adultfilter.sh update   # refresh the blocklist (while on)
#              ./adultfilter.sh status   # show whether the filter is active
#
# How it works (two layers):
#   1. DNS: every network service (Wi-Fi, Ethernet, USB/Thunderbolt adapters...)
#      is pointed at CleanBrowsing's "Adult Filter" DNS, which blocks adult
#      domains (incl. brand-new ones) and forces SafeSearch on Google/Bing/YouTube.
#      Your previous DNS settings are backed up and restored on "off".
#   2. Hosts file: a large community-maintained list of adult domains
#      (StevenBlack/hosts "porn-only") is added to /etc/hosts, so sites stay
#      blocked even if an app ignores the system DNS. A built-in list is used
#      if the download fails.
#
# Compatible with the bash 3.2 that ships with macOS. No dependencies.

set -u

# ---------------------------------------------------------------- settings ---
# CleanBrowsing Adult Filter (free). Alternative: Cloudflare for Families
#   DNS_V4="1.1.1.3 1.0.0.3"  DNS_V6="2606:4700:4700::1113 2606:4700:4700::1003"
DNS_V4="185.228.168.10 185.228.169.11"
DNS_V6="2a0d:2a00:1::1 2a0d:2a00:2::1"

BLOCKLIST_URL="https://raw.githubusercontent.com/StevenBlack/hosts/master/alternates/porn-only/hosts"

HOSTS_FILE="${HOSTS_FILE:-/etc/hosts}"
STATE_DIR="${STATE_DIR:-/Library/Application Support/AdultFilter}"
DNS_BACKUP="$STATE_DIR/dns-backup.txt"
HOSTS_BACKUP="$STATE_DIR/hosts.original"
EXTRA_LIST="$STATE_DIR/custom-blocklist.txt"   # add your own domains here, one per line

BEGIN_MARK="# >>> ADULT-FILTER BEGIN (managed by adultfilter.sh - do not edit) >>>"
END_MARK="# <<< ADULT-FILTER END <<<"

# DNS-over-HTTPS endpoints used by browsers to bypass system DNS, plus
# iCloud Private Relay hosts. Blocking these forces use of the filtered DNS.
BYPASS_DOMAINS="
mask.icloud.com mask-h2.icloud.com
dns.google dns.google.com 8888.google dns64.dns.google
cloudflare-dns.com mozilla.cloudflare-dns.com chrome.cloudflare-dns.com
one.one.one.one 1dot1dot1dot1.cloudflare-dns.com security.cloudflare-dns.com
doh.opendns.com dns.opendns.com doh.familyshield.opendns.com
dns.quad9.net dns9.quad9.net dns10.quad9.net dns11.quad9.net
dns.nextdns.io firefox.dns.nextdns.io chromium.dns.nextdns.io
dns.adguard.com dns.adguard-dns.com unfiltered.adguard-dns.com
doh.dns.sb dns.sb
doh.xfinity.com doh.mullvad.net dns.mullvad.net dns.controld.com freedns.controld.com
"

# Fallback list used when the online blocklist can't be downloaded.
BUILTIN_DOMAINS="
pornhub.com xvideos.com xnxx.com xhamster.com redtube.com youporn.com tube8.com
spankbang.com eporner.com txxx.com hqporner.com porn.com porntrex.com beeg.com
tnaflix.com drtuber.com sunporno.com motherless.com thumbzilla.com pornone.com
youjizz.com 4tube.com porn300.com fuq.com ixxx.com perfectgirls.net
onlyfans.com fansly.com manyvids.com clips4sale.com justfor.fans
chaturbate.com stripchat.com bongacams.com livejasmin.com cam4.com camsoda.com
myfreecams.com flirt4free.com imlive.com streamate.com jerkmate.com
brazzers.com realitykings.com bangbros.com naughtyamerica.com mofos.com
digitalplayground.com teamskeet.com vixen.com blacked.com tushy.com
playboy.com hustler.com penthouse.com adultfriendfinder.com fling.com
xxxbunker.com xtube.com nuvid.com vporn.com efukt.com rule34.xxx
rule34.paheal.net e-hentai.org exhentai.org nhentai.net hanime.tv hentaihaven.xxx
gelbooru.com literotica.com f95zone.to xart.com
"

# ------------------------------------------------------------------ helpers ---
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

# List enabled network services, one per line (names may contain spaces).
network_services() {
    networksetup -listallnetworkservices 2>/dev/null | tail -n +2 | grep -v '^\*'
}

flush_dns() {
    dscacheutil -flushcache 2>/dev/null
    killall -HUP mDNSResponder 2>/dev/null
}

# Remove our managed block from the hosts file (if present).
strip_hosts_block() {
    local tmp
    tmp="$(mktemp)"
    awk -v b="$BEGIN_MARK" -v e="$END_MARK" '
        $0 == b {skip=1; next}
        $0 == e {skip=0; next}
        !skip   {print}
    ' "$HOSTS_FILE" > "$tmp"
    cat "$tmp" > "$HOSTS_FILE"   # cat keeps the original file's owner/permissions
    rm -f "$tmp"
}

# Print "0.0.0.0 domain" lines for the full blocklist.
build_blocklist() {
    local dl
    dl="$(mktemp)"
    if curl -fsSL --max-time 60 "$BLOCKLIST_URL" -o "$dl" 2>/dev/null \
        && [ "$(grep -c '^0\.0\.0\.0 ' "$dl")" -gt 1000 ]; then
        info "Downloaded online blocklist ($(grep -c '^0\.0\.0\.0 ' "$dl") domains)" >&2
        grep '^0\.0\.0\.0 ' "$dl" | awk '$2 != "0.0.0.0" {print "0.0.0.0 " $2}'
    else
        info "Could not download the online blocklist - using the built-in list" >&2
    fi
    rm -f "$dl"

    for d in $BUILTIN_DOMAINS; do
        echo "0.0.0.0 $d"
        echo "0.0.0.0 www.$d"
    done

    if [ -f "$EXTRA_LIST" ]; then
        grep -v '^[[:space:]]*#' "$EXTRA_LIST" | while read -r d; do
            [ -n "$d" ] || continue
            echo "0.0.0.0 $d"
            echo "0.0.0.0 www.$d"
        done
    fi

    # Tell Firefox not to use its own DNS-over-HTTPS (which would bypass the filter).
    echo "0.0.0.0 use-application-dns.net"

    # Block browsers' built-in "secure DNS" servers so they fall back to the
    # filtered system DNS, and disable iCloud Private Relay (Apple-documented).
    for d in $BYPASS_DOMAINS; do
        echo "0.0.0.0 $d"
    done
}

apply_hosts_block() {
    local list
    list="$(mktemp)"
    build_blocklist | awk '!seen[$2]++' > "$list"
    strip_hosts_block
    {
        echo ""
        echo "$BEGIN_MARK"
        cat "$list"
        echo "$END_MARK"
    } >> "$HOSTS_FILE"
    info "Hosts blocklist installed ($(wc -l < "$list" | tr -d ' ') entries)"
    rm -f "$list"
}

# Turn off "secure DNS" in browsers via system policies (re-enabled on "off").
CHROMIUM_IDS="com.google.Chrome com.microsoft.Edge com.brave.Browser com.vivaldi.Vivaldi com.operasoftware.Opera org.chromium.Chromium"
MANAGED_DIR="/Library/Managed Preferences"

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
        defaults write "$MANAGED_DIR/$id" DnsOverHttpsMode -string off 2>/dev/null
        defaults write "$MANAGED_DIR/$id" BuiltInDnsClientEnabled -bool false 2>/dev/null
        chmod 644 "$MANAGED_DIR/$id.plist" 2>/dev/null
    done
    # Firefox enterprise policy: DNS over HTTPS off and locked.
    defaults delete /Library/Preferences/org.mozilla.firefox DNSOverHTTPS 2>/dev/null
    ff_policy set DNSOverHTTPS '{"Enabled":false,"Locked":true}'
    info "Browser 'secure DNS' disabled (Chrome, Edge, Brave, Opera, Vivaldi, Firefox)"
}

remove_browser_policies() {
    for id in $CHROMIUM_IDS; do
        defaults delete "$MANAGED_DIR/$id" DnsOverHttpsMode 2>/dev/null
        defaults delete "$MANAGED_DIR/$id" BuiltInDnsClientEnabled 2>/dev/null
    done
    defaults delete /Library/Preferences/org.mozilla.firefox DNSOverHTTPS 2>/dev/null
    ff_policy del DNSOverHTTPS
    info "Browser policies removed"
}

# ----------------------------------------------------------------- commands ---
cmd_on() {
    need_root on
    mkdir -p "$STATE_DIR"
    echo "Activating adult content filter..."

    [ -f "$HOSTS_BACKUP" ] || cp "$HOSTS_FILE" "$HOSTS_BACKUP"
    [ -f "$EXTRA_LIST" ] || printf '# Extra domains to block, one per line\n' > "$EXTRA_LIST"

    # Back up DNS only if we don't already have a backup (avoid saving our own filter DNS).
    if ! is_on || [ ! -f "$DNS_BACKUP" ]; then
        : > "$DNS_BACKUP"
        network_services | while IFS= read -r svc; do
            current="$(networksetup -getdnsservers "$svc" 2>/dev/null | tr '\n' ' ')"
            case "$current" in
                *"aren't any"*|*"Error"*|"") current="Empty" ;;
            esac
            printf '%s|%s\n' "$svc" "$current" >> "$DNS_BACKUP"
        done
    fi

    network_services | while IFS= read -r svc; do
        # shellcheck disable=SC2086
        if networksetup -setdnsservers "$svc" $DNS_V4 $DNS_V6 2>/dev/null; then
            info "Filtered DNS set on: $svc"
        fi
    done

    apply_hosts_block
    apply_browser_policies
    flush_dns
    green "✔ Adult content filter is ON."
    echo "  Quit and reopen your browsers (Cmd+Q) so they pick up the filter."
}

cmd_off() {
    need_root off
    echo "Deactivating adult content filter..."

    if [ -f "$DNS_BACKUP" ]; then
        while IFS='|' read -r svc servers; do
            [ -n "$svc" ] || continue
            # shellcheck disable=SC2086
            networksetup -setdnsservers "$svc" $servers 2>/dev/null \
                && info "Restored DNS on: $svc ($servers)"
        done < "$DNS_BACKUP"
        rm -f "$DNS_BACKUP"
    else
        network_services | while IFS= read -r svc; do
            networksetup -setdnsservers "$svc" Empty 2>/dev/null
        done
        info "No DNS backup found - reset DNS to automatic (router/DHCP)"
    fi

    strip_hosts_block
    info "Hosts blocklist removed"
    remove_browser_policies
    flush_dns
    green "✔ Adult content filter is OFF."
}

cmd_update() {
    need_root update
    if ! is_on; then
        red "The filter is not active. Run: sudo $0 on"
        exit 1
    fi
    echo "Updating blocklist..."
    apply_hosts_block
    apply_browser_policies
    flush_dns
    green "✔ Blocklist updated."
}

cmd_status() {
    if is_on; then
        green "Adult content filter: ON"
        count="$(awk -v b="$BEGIN_MARK" -v e="$END_MARK" '$0==b{f=1;next} $0==e{f=0} f' "$HOSTS_FILE" | wc -l | tr -d ' ')"
        info "Blocked domains in hosts file: $count"
    else
        red "Adult content filter: OFF"
    fi
    if command -v networksetup >/dev/null 2>&1; then
        network_services | while IFS= read -r svc; do
            info "$svc DNS: $(networksetup -getdnsservers "$svc" 2>/dev/null | tr '\n' ' ')"
        done
    fi
}

case "${1:-}" in
    on|enable|start)    cmd_on ;;
    off|disable|stop)   cmd_off ;;
    update)             cmd_update ;;
    status)             cmd_status ;;
    *)
        echo "Adult content filter for macOS"
        echo "Usage: sudo $0 {on|off|update|status}"
        exit 1
        ;;
esac
