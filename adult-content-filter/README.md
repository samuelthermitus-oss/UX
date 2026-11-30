# Adult Content Filter for macOS

A small tool to block adult websites on your Mac. You can switch it on and off.

## Easiest: menu bar switch (recommended)

Paste this once in Terminal:
```bash
bash -c "$(curl -fsSL https://raw.githubusercontent.com/samuelthermitus-oss/UX/claude/gracious-cray-03274q/adult-content-filter/make-app.sh)"
```
A sign appears at the top-right of your screen, e.g. **🟢 Adult  🔴 Ads** (🟢 = on, 🔴 = off).
Click it to turn each filter on or off. It starts automatically when your Mac starts.

- **Adult filter**: blocks adult websites (filtered DNS + blocklist + SafeSearch).
- **Ad filter**: blocks ~80,000 ad, pop-up, redirect and malware domains, and turns on
  browsers' pop-up and abusive-ad protection. If a site you need breaks, add its domain to
  `/Library/Application Support/AdultFilter/ad-allowlist.txt` and turn the Ad filter off and on.

## Manual install (Terminal)

1. Copy this `adult-content-filter` folder to your Mac (e.g. into `Documents`).
2. Open **Terminal** once and allow the files to run:
   ```bash
   cd ~/Documents/adult-content-filter && chmod +x *.command adultfilter.sh
   ```

## Use

| Action | Double-click in Finder | Or in Terminal |
|---|---|---|
| Activate | `Turn Filter ON.command` | `sudo ./adultfilter.sh on` |
| Deactivate | `Turn Filter OFF.command` | `sudo ./adultfilter.sh off` |
| Check | `Filter Status.command` | `./adultfilter.sh status` |
| Refresh blocklist | — | `sudo ./adultfilter.sh update` |

You'll be asked for your Mac password, because changing network settings needs admin rights.
If macOS says the file "cannot be opened", right-click it, choose **Open**, then click **Open** again.

## How it blocks

1. **Filtered DNS:** every network connection (Wi-Fi, Ethernet, adapters) uses
   [CleanBrowsing's Adult Filter](https://cleanbrowsing.org/filters/) DNS. It blocks adult domains,
   including new ones, and forces SafeSearch on Google, Bing and YouTube.
2. **Hosts blocklist:** about 77,000 adult domains from the
   [StevenBlack/hosts](https://github.com/StevenBlack/hosts) porn list go into `/etc/hosts`.
   If that list can't be downloaded, a built-in list is used.

Turning the filter off puts your earlier DNS settings back exactly as they were and removes the blocklist.
A copy of your original hosts file is saved at `/Library/Application Support/AdultFilter/hosts.original`.

**Block extra sites:** add domains, one per line, to
`/Library/Application Support/AdultFilter/custom-blocklist.txt`, then run `sudo ./adultfilter.sh update`.

## Important: stop browsers from bypassing it

Some browsers use their own "secure DNS", which skips the filter. Turn it off:

- **Chrome / Edge / Brave:** Settings → Privacy and security → Security → turn off **Use secure DNS**
- **Firefox:** Settings → Privacy & Security → DNS over HTTPS → **Off**
- **Safari:** nothing to change.

Restart the browser afterwards. Also turn off any VPN, because a VPN brings its own DNS.

## Limits

Anyone with your Mac's admin password can turn this off. For stronger protection that needs a separate password,
also turn on **System Settings → Screen Time → Content & Privacy → Store/Web Content → Limit Adult Websites**,
with a Screen Time passcode that someone else keeps.
