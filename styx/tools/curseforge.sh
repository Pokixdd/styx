#!/bin/bash
# Uploads a built release to CurseForge: styx-<version>-all.zip as the main file (what the CurseForge app installs),
# every module zip as an additional file of it. Usage: curseforge.sh <dist dir> <version>. Needs CF_API_KEY and CF_PROJECT_ID.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
DIST="$1"
VERSION="$2"
API="${CF_API:-https://wow.curseforge.com/api}"

interface=$(sed -n -E 's/^## Interface: *([0-9]+).*/\1/p' "$ROOT/styx/styx.toc")
game_version="$((interface / 10000)).$((interface / 100 % 100)).$((interface % 100))"
game_version_id=$(curl -sSf -H "X-Api-Token: $CF_API_KEY" "$API/game/versions" |
    jq --arg name "$game_version" 'map(select(.name == $name)) | first | .id // empty')
if [ -z "$game_version_id" ]; then
    echo "CurseForge has no game version $game_version (from ## Interface: $interface)" >&2
    exit 1
fi

previous=$(git -C "$ROOT" tag --list 'v*' --sort=-v:refname | grep -v -x "v$VERSION" | head -1 || true)
changelog=$(git -C "$ROOT" log ${previous:+"$previous"..HEAD} --pretty='- %s' | perl -pe 's/\s*(#minor|#major|\[skip ci\])//gi')
[ -n "$changelog" ] || changelog="styx $VERSION"

upload() {
    curl -sSf -H "X-Api-Token: $CF_API_KEY" --form-string "metadata=$2" -F "file=@$1" \
        "$API/projects/$CF_PROJECT_ID/upload-file" | jq -r .id
}

main="$DIST/styx-$VERSION-all.zip"
main_id=$(upload "$main" "$(jq -n -c --arg log "$changelog" --arg name "styx $VERSION" --argjson game "$game_version_id" \
    '{changelog: $log, changelogType: "markdown", displayName: $name, gameVersions: [$game], releaseType: "release"}')")
echo "$(basename "$main") -> CurseForge file $main_id (game version $game_version)"

for zip in "$DIST"/styx-"$VERSION"-*.zip; do
    [ "$zip" = "$main" ] && continue
    id=$(upload "$zip" "$(jq -n -c --arg log "$changelog" --argjson parent "$main_id" \
        '{changelog: $log, changelogType: "markdown", parentFileID: $parent, releaseType: "release"}')")
    echo "$(basename "$zip") -> CurseForge file $id"
done
