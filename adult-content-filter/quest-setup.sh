#!/bin/bash
#
# quest-setup.sh - puts a "Quest Shield" folder in Documents with
# double-click ON / OFF / Status buttons for a Meta Quest headset.

set -e
RAW="https://raw.githubusercontent.com/samuelthermitus-oss/UX/claude/gracious-cray-03274q/adult-content-filter"
DIR="$HOME/Documents/Quest Shield"

mkdir -p "$DIR"
curl -fsSL "$RAW/quest-shield.sh" -o "$DIR/.quest-shield.sh"
chmod 755 "$DIR/.quest-shield.sh"

make_button() {  # $1 = file name, $2 = arguments
    cat > "$DIR/$1.command" <<EOF
#!/bin/bash
# Double-click in Finder. Connect the Quest by USB-C first.
"\$(dirname "\$0")/.quest-shield.sh" $2
echo
read -n 1 -s -r -p "Press any key to close..."
EOF
    chmod 755 "$DIR/$1.command"
}

make_button "Quest Shield ON"             "on"
make_button "Quest Shield ON (ads only)"  "on ads"
make_button "Quest Shield OFF"            "off"
make_button "Quest Shield Status"         "status"

echo "✔ Done! A \"Quest Shield\" folder is now in your Documents."
echo "  Plug in the Quest, then double-click \"Quest Shield ON\"."
open "$DIR"
