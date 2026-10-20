#!/bin/bash
# Builds styx/Media from the logo, Lucide icons (ISC) and Poppins (OFL). Needs curl, ffmpeg, rsvg-convert.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
MEDIA="$ROOT/Media"
LOGO="${1:-$HOME/Downloads/OAzMkaJj_200x200.jpg}"
LUCIDE="https://unpkg.com/lucide-static@0.460.0"
FONTS="https://raw.githubusercontent.com/google/fonts/main/ofl/poppins"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$MEDIA/Icons" "$MEDIA/Fonts"

to_tga() { ffmpeg -nostdin -loglevel error -y -i "$1" -vf "scale=$3:$3:flags=lanczos,format=bgra" -c:v targa -rle 0 "$2"; }

to_tga "$LOGO" "$MEDIA/Logo.tga" 256
to_tga "$LOGO" "$MEDIA/LogoSmall.tga" 64

ICONS="house settings search x check chevron-down chevron-right rotate-ccw music map-pinned hammer shirt swords
users user user-plus lock star info grip-vertical trash-2 refresh-cw volume-2 circle-help"
for name in $ICONS; do
    curl -fsSL "$LUCIDE/icons/$name.svg" | sed 's/currentColor/#ffffff/g' > "$WORK/$name.svg"
    rsvg-convert -w 64 -h 64 "$WORK/$name.svg" -o "$WORK/$name.png"
    to_tga "$WORK/$name.png" "$MEDIA/Icons/$name.tga" 64
done
curl -fsSL "$LUCIDE/LICENSE" -o "$MEDIA/Icons/LICENSE.txt"

cat > "$WORK/circle.svg" <<'EOF'
<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64"><circle cx="32" cy="32" r="31" fill="#ffffff"/></svg>
EOF
rsvg-convert -w 64 -h 64 "$WORK/circle.svg" -o "$WORK/circle.png"
to_tga "$WORK/circle.png" "$MEDIA/Circle.tga" 64

for weight in Regular Medium SemiBold; do
    curl -fsSL "$FONTS/Poppins-$weight.ttf" -o "$MEDIA/Fonts/Poppins-$weight.ttf"
done
curl -fsSL "$FONTS/OFL.txt" -o "$MEDIA/Fonts/OFL.txt"
echo "media ok: $(find "$MEDIA" -type f | wc -l | tr -d ' ') files"
