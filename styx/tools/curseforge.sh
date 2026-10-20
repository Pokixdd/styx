#!/bin/bash
# Uploads styx-<version>-all.zip of a built release to CurseForge. WoW projects take no additional files, so the module
# zips stay on the GitHub release. Usage: curseforge.sh <dist dir> <version>. Needs CF_API_KEY and CF_PROJECT_ID.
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

release_end=HEAD
git -C "$ROOT" rev-parse -q --verify "refs/tags/v$VERSION" > /dev/null && release_end="v$VERSION"
previous=$(git -C "$ROOT" tag --list 'v*' --sort=v:refname | sed "/^v$VERSION\$/,\$d" | tail -1)
changelog=$(git -C "$ROOT" log ${previous:+"$previous"..}"$release_end" --pretty='- %s' | perl -pe 's/\s*(#minor|#major|\[skip ci\])//gi')
[ -n "$changelog" ] || changelog="styx $VERSION"

zip="$DIST/styx-$VERSION-all.zip"
metadata=$(jq -n -c --arg log "$changelog" --arg name "styx $VERSION" --argjson game "$game_version_id" \
    '{changelog: $log, changelogType: "markdown", displayName: $name, gameVersions: [$game], releaseType: "release"}')
if ! response=$(curl -sS --fail-with-body -H "X-Api-Token: $CF_API_KEY" --form-string "metadata=$metadata" -F "file=@$zip" \
    "$API/projects/$CF_PROJECT_ID/upload-file"); then
    echo "CurseForge rejected $(basename "$zip"): $response" >&2
    exit 1
fi
echo "$(basename "$zip") -> CurseForge file $(jq -r .id <<< "$response") (game version $game_version)"
