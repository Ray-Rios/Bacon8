# CLAUDE.md: start here

The first file for an assistant opening `C:\Bacon8`. Claude Code reads it by itself; any other session reads it before anything else. It says where
things are and what holds in every session. This repository is public: no hostnames, addresses, credentials or personal details in here.

## 1. What to read, in order

1. **`TODO.md`** beside this file. "Where things stand" says what is live, what waits and what is not committed; then the section you are asked about.
   It is on the development PC only, not in git.
2. **`BACON8.md`**: the hub, the owner's decisions in force (§2), and the rules that break things silently (§6).
3. **The doc of what you are about to change.** One project, one folder, one `.md` for its state, decisions and lessons:

| Project | Folder | Read |
|---|---|---|
| Bacon8.net: the site and hub (Phoenix/LiveView) | this folder; public repository | `BACON8.md`, `README.md`, `docs/` |
| Bacon World: MMO in the browser (three.js) | `plugins/bacon_world`; its own repository | `BACON_WORLD.md`, then `README.md` |
| Tears of Babylon: open-world shooter (Godot) | `plugins/tears_of_babylon`; its own repository | `TEARS_OF_BABYLON.md`, then its `godot/README.md` |
| RaysSpaceSim: space sim (Unreal) | `plugins/rays_space_sim`; its own repository | `unreal/RAYSSPACESIM.md` |
| City Builder: blueprints to walkable houses (Unity) | `plugins/city_builder`; its own repository | `CITY_BUILDER.md`, then `CLIENT_TOOL.md` |
| The art of all four games, and its build | `art/` (in no repository); `art/pipeline` is its own | `art/README.md`, then `art/pipeline/README.md` |
| Building, releasing, backups, disk space | `docs/`, `scripts/` | `docs/UPDATING.md` |
| The development PC's scripts | `tools/win/` | `tools/win/README.md` |

Why something is as it is, and what was already tried: `docs/journal/` and each project's `journal/`, newest at the end. Search there before trying a fix
that seems obvious; many were tried.

## 2. What holds in every session

**The owner's steps**

- The owner commits and pushes, in every repository. End by saying which ones have changes.
- Deploys, game releases, the live model sync and anything on the live databases: only on the owner's word for that step. `docs/UPDATING.md` has the order.
- The owner compiles Unreal and drives its editor, unless they ask you to. Headless imports only with the editor closed.
- Ask before deleting what can't be made again: masters, sources, the only undo copy, licences, git history. Ignored by git doesn't mean disposable:
  Unreal's imported content and all the art are in no repository. The backups on D: and E: are true syncs: what goes from C: goes from them the next night.
- Never read `backups/` (production data). Never `docker system prune --volumes` or `docker volume prune`: the volumes are the live site.

**The work**

- "Change one, change all": bodies, looks, clothes, cloth, items and PvP follow the same rules in every game (`BACON8.md` §2).
- Art is changed once, in `art/models` or `art/pipeline`, never in a game's copy. Copy a master into `art/snapshots/<date>_<topic>` before changing it
  (older ones are in `F:\Bacon8_archive\snapshots`).
- Assets are ours, CC0, or licensed for commercial use and credited. Never a ripped model, also when something should look like a known character:
  sculpt our own. Never open or copy the shapes of a bought morph without an interactive licence.
- Meshes made from Daz figures are never served as plain files.
- Characters are always dressed in anything rendered or opened as a picture; judge skin by numbers, not by opening body textures.
- One heavy job at a time on the PC: an Unreal import, cook or engine build can take most of its memory, and a second one beside it starves both.
- Say what was measured or seen, and what wasn't. "Compiles" and "tests pass" are not "seen in the game".

**The docs**

- The rules are at the top of `BACON8.md`: edit the section a change belongs to, dated notes only in the `journal/`, open work only in `TODO.md`.
- **These files are the only memory every session shares.** A claude.ai project's chat, memory and files are not seen from another account, and a cloud
  session's own disk goes away. A decision, a lesson or a script worth keeping goes in here before the session ends.
- End a session with: the project's doc true, a short journal note, `TODO.md` updated ("Where things stand" too).

## 3. Working on the PC

- **On Windows** (Claude Code there): the launchers in `tools\win`, logs in `tmp\`. Call `art\pipeline\build.cmd` by its full path: `art_build.cmd` may not
  find it from Claude's shell.
- **From a cloud session linked to the PC**: the folder is mounted in a Linux shell. A call ends after 180 seconds and takes its background jobs with it,
  so work one repository or one body at a time. It can't run Windows programs, so no Unreal, Unity or full art build, and `art/pipeline/gltf/node_modules` holds
  Windows builds (`sharp` fails). RaysSpaceSim's C++ can still be checked, in the session's own container: `plugins/rays_space_sim/unreal/Scripts/cloud_check/README.md`.
  Its `/tmp` is shared with other sessions: keep scripts in a folder of your own.
- `git status` there, per repository, or every line looks changed: `git -c core.autocrlf=true -c core.fileMode=false status --short`. RaysSpaceSim's takes 90 s.
- Keep a file's line endings as they are (`BACON8.md` §6, 15).
- Nothing is installed on the PC for the hub: its tests and builds run in Docker (`tools\win\hubtests.cmd`).
- Bodies, garments and hair can be built away from the PC with `pip install bpy==5.1.2` (`art/pipeline/README.md`).
