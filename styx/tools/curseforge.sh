#!/bin/bash
# Uploads a built release to CurseForge: styx-<version>-all.zip as the main file (what the CurseForge app installs),
# every module zip as an additional file of it. Usage: curseforge.sh <dist dir> <version>. Needs CF_API_KEY and CF_PROJECT_ID.
# With CF_PARENT_FILE_ID set the main file is already on CurseForge and only the module zips are uploaded.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
DIST="$1"
VERSION="$2"
API="${CF_API:-https://wow.curseforge.com/api}"

release_end=HEAD
git -C "$ROOT" rev-parse -q --verify "refs/tags/v$VERSION" > /dev/null && release_end="v$VERSION"
previous=$(git -C "$ROOT" tag --list 'v*' --sort=v:refname | sed "/^v$VERSION\$/,\$d" | tail -1)
changelog=$(git -C "$ROOT" log ${previous:+"$previous"..}"$release_end" --pretty='- %s' | perl -pe 's/\s*(#minor|#major|\[skip ci\])//gi')
[ -n "$changelog" ] || changelog="styx $VERSION"

upload() {
    local response
    if ! response=$(curl -sS --fail-with-body -H "X-Api-Token: $CF_API_KEY" --form-string "metadata=$2" -F "file=@$1" \
        "$API/projects/$CF_PROJECT_ID/upload-file"); then
        echo "CurseForge rejected $(basename "$1"): $response" >&2
        return 1
    fi
    jq -r .id <<< "$response"
}

main="$DIST/styx-$VERSION-all.zip"
main_id="${CF_PARENT_FILE_ID:-}"
if [ -z "$main_id" ]; then
    interface=$(sed -n -E 's/^## Interface: *([0-9]+).*/\1/p' "$ROOT/styx/styx.toc")
    game_version="$((interface / 10000)).$((interface / 100 % 100)).$((interface % 100))"
    game_version_id=$(curl -sSf -H "X-Api-Token: $CF_API_KEY" "$API/game/versions" |
        jq --arg name "$game_version" 'map(select(.name == $name)) | first | .id // empty')
    if [ -z "$game_version_id" ]; then
        echo "CurseForge has no game version $game_version (from ## Interface: $interface)" >&2
        exit 1
    fi
    main_id=$(upload "$main" "$(jq -n -c --arg log "$changelog" --arg name "styx $VERSION" --argjson game "$game_version_id" \
        '{changelog: $log, changelogType: "markdown", displayName: $name, gameVersions: [$game], releaseType: "release"}')")
    echo "$(basename "$main") -> CurseForge file $main_id (game version $game_version)"
fi

for zip in "$DIST"/styx-"$VERSION"-*.zip; do
    [ "$zip" = "$main" ] && continue
    id=$(upload "$zip" "$(jq -n -c --arg log "$changelog" --argjson parent "$main_id" \
        '{changelog: $log, changelogType: "markdown", parentFileID: $parent, releaseType: "release"}')")
    echo "$(basename "$zip") -> CurseForge file $id"
done
