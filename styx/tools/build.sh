#!/bin/bash
# Zips styx for sharing: styx-<version>-all.zip (core + every module) and styx-<version>-<module>.zip (core + that module).
# Usage: build.sh [output dir] [version]. Without a version: latest git tag + "-dev".
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
OUT="${1:-$HOME/Desktop/styx-builds}"
VERSION="${2:-}"
if [ -z "$VERSION" ]; then
    last="$(git -C "$ROOT" describe --tags --abbrev=0 2>/dev/null || true)"
    last="${last#v}"
    VERSION="${last:-1.0.0}-dev"
fi
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT

cd "$ROOT"
sounds=$(find styx_soundboard/sounds -maxdepth 1 -name "*.ogg" | wc -l)
variants=$(find styx_soundboard/sounds/3d -name "*.ogg" 2>/dev/null | wc -l)
if [ "$variants" -ne $((sounds * 8)) ]; then
    echo "3D sounds missing ($variants of $((sounds * 8))): run styx_soundboard/tools/make_3d_sounds.py first" >&2
    exit 1
fi

MODULES=()
for dir in styx_*/; do MODULES+=("${dir%/}"); done
for addon in styx "${MODULES[@]}"; do
    rsync -a --exclude "tools/" --exclude ".DS_Store" --exclude "._*" --exclude "__pycache__/" "$addon/" "$STAGE/$addon/"
    perl -pi -e "s/\@project-version\@/$VERSION/g" "$STAGE/$addon/$addon.toc"
done

mkdir -p "$OUT"
OUT="$(cd "$OUT" && pwd)"
rm -f "$OUT"/styx-*.zip
cd "$STAGE"
zip -r -X -q "$OUT/styx-$VERSION-all.zip" styx "${MODULES[@]}"
for module in "${MODULES[@]}"; do
    zip -r -X -q "$OUT/styx-$VERSION-${module#styx_}.zip" styx "$module"
done

for file in "$OUT"/styx-"$VERSION"-*.zip; do
    if zipinfo -1 "$file" | grep -q -i -E "tools/|ds_store|__macosx|/\._|pycache"; then
        echo "dev or Mac files leaked into $file" >&2
        exit 1
    fi
    if unzip -p "$file" "*.toc" | grep -q "@project-version@"; then
        echo "version not stamped in $file" >&2
        exit 1
    fi
    echo "$(basename "$file")  $(du -h "$file" | cut -f1)"
done
