# styx

Guild addon suite for WoW Forever: the `styx` core plus optional modules. Every module needs the core; install all of
them or only the ones you want.

| Folder | What it is |
| --- | --- |
| `styx` | Core: the styx window, minimap button, guild roster and data sync. Required. |
| `styx_soundboard` | `/sb` sounds for group, raid and nearby guild members, with distance volume and 3D direction. |
| `styx_mapdots` | Guild members as class-colored dots on the world map. |
| `styx_professions` | Professions, skill levels, recipes and lockpicking of every guild member, plus craft orders between styx users. |
| `styx_inspect` | Inspect a guild member's gear from anywhere. |
| `styx_raidplanner` | 10-man and 20-man raid teams with buff/debuff coverage and invites. Officers edit, everyone views. |

## Downloads

Every push to `main` publishes a GitHub release with:

- `styx-<version>-all.zip` — the core and every module
- `styx-<version>-<module>.zip` — the core and one module

Unzip into `World of Warcraft/<game folder>/Interface/AddOns`.

## CurseForge

One project with the all-in-one zip, like EllesmereUI. Modules can be switched off in styx → Settings. CurseForge
takes no additional files for WoW projects, so the single-module zips are only on the GitHub releases (linked from
the CurseForge description).

Setup, once:

1. Create the project in the [author console](https://authors.curseforge.com) (World of Warcraft → Addons). The
   project ID is in the address bar of its overview page.
2. Create an API token under [API tokens](https://authors.curseforge.com/#/settings/api-tokens).
3. On GitHub: Settings → Secrets and variables → Actions → secret `CF_API_KEY` (the token) and variable
   `CF_PROJECT_ID` (the project ID).

From then on every release is uploaded by `styx/tools/curseforge.sh`, tagged with the game version from the first
`## Interface` of `styx/styx.toc` (16001 → 1.60.1, WoW Forever). If an upload failed, run the `curseforge` workflow
under Actions with the version to send it again.

The project page text lives in `CURSEFORGE.md`; paste it with CurseForge's Markdown editor.

## Versions

Never edit `## Version` in a toc by hand. The tocs say `@project-version@`; the release build stamps the real
version into the zips. Each push to `main` bumps the patch number (1.0.3 → 1.0.4). Put `#minor` or `#major` in a
commit message to bump those instead (1.0.4 → 1.1.0, 1.1.0 → 2.0.0), or `[skip ci]` to push without a release. A
copy running straight from git shows `dev` in game.

## Development

- Link each addon folder into the game's `Interface/AddOns` folder instead of copying it (`ln -s` on macOS/Linux,
  `mklink /J` on Windows), so the game runs this repo directly.
- The 3D sound variants in `styx_soundboard/sounds/3d` are generated, not committed:
  `python3 styx_soundboard/tools/make_3d_sounds.py` (needs ffmpeg and oggenc from vorbis-tools). Run it again after
  adding a sound to `styx_soundboard/sounds/sounds.lua`.
- Tests run the real addon files in a fake WoW client (`styx/tools/test/wowenv.lua`) with LuaJIT:
  `cd styx/tools/test && for t in test_*.lua; do luajit "$t"; done`. The release workflow runs them too and stops
  on a failure.
- Local zips: `styx/tools/build.sh [output folder] [version]`.
- Media (logo, icons, font): `styx/tools/make_media.sh [logo file]` (needs curl, ffmpeg, rsvg-convert).

## Adding a module

1. Create `styx_<name>/styx_<name>.toc` with the same header as the other modules (`## Dependencies: styx`,
   `## Group: styx`, `## Version: @project-version@`, `## SavedVariables: styx_<name>DB`).
2. Register its page with `styx:RegisterPage({ module = true, key, title, icon, section, order, description, build })`.
3. Add `styx/tools/test/test_<name>.lua`. The build and the release pick up every `styx_*` folder automatically.

The brand is always written in lowercase: **styx**.
