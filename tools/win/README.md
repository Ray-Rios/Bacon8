# tools\win: the Windows launchers

Everything in this folder is a tool: kept, tracked, safe to rely on. `tmp\` is scratch only: logs, status files and
`*_args.txt` (per-run input). Each launcher begins with `call "%~dp0paths.cmd"`, which sets `GODOT`, `UE`, `UNITY` and `BLENDER`
once: change a program's location there only.

Paths in these files are absolute `C:\Bacon8\...`. Docker runs are throwaway containers; nothing is installed on the PC.
No secrets here (the test database's `POSTGRES_PASSWORD=postgres` is a throwaway).

## Launchers (log or output in `tmp\`)

| Launcher | What it runs | Log / output |
|---|---|---|
| `hubtests.cmd` | `build_test.cmd` then `ex_test.cmd` | `build_test.log`, `ex_test.log` (both end `EXIT 0`); `hubtests.done` |
| `build_test.cmd` | Hub `mix test` (build/other suites) in Docker with Postgres | `build_test.log` |
| `ex_test.cmd` | Bacon World's Elixir tests in Docker with Postgres | `ex_test.log` |
| `checks.cmd` | three.js harness (`plugins\bacon_world\tools\harness`), then `tob_check.cmd` | `js_test.log`, `JOB_STATUS.txt` |
| `wh_build.cmd` | bundles the harness (`plugins\bacon_world\tools\harness\build.mjs`) | `wh_build.log` |
| `cc_js.cmd [prefix]` | Bacon World's TypeScript tests (esbuild + `node --test`) in Docker | `cc_js.log` |
| `cc_mix.cmd` | Mix compile + tests in Docker | `cc_mix.log` |
| `cc_wasm.cmd` (+ `wasm_build.sh`) | builds `box3d.wasm` in the wasi-sdk image | `cc_wasm.log`, `wasm_out\` |
| `tob_check.cmd` | Godot headless import + `tests/run_tests.gd`; ends `DONE 0` when clean | `tob_check.log` |
| `gd_check.cmd` | Godot `--check-only` on a list of scripts | `gd_check.log` |
| `hair_shots.cmd` | Godot hair renders; reads `hair_shots_args.txt` (`<body> <v1\|v2> <Style,Style>`) | `hair_shots\`, `hair_shots.log` |
| `mouth_shots.cmd` | Godot mouth renders; reads `mouth_shots_args.txt` | `ms3\`, `mouth_shots.log` |
| `godot_chest.cmd` | Godot chest renders; optional `godot_chest_mode.txt` | `godot_chest\`, `godot_chest.log` |
| `godot_jiggle.cmd` | Godot jiggle renders | `godot_jiggle\`, `godot_jiggle.log` |
| `hairprev.cmd` | Blender hair previews (`art\pipeline\hair\preview.py`, `tmp\hairprev\jobs.json`) | `hairprev\preview.log` |
| `stance_shots.cmd` (+ `.py`) | Blender stance renders | `stance_shots.log`, `JOB_STATUS.txt` |
| `arsenal.cmd` | Blender: rebuilds Bacon World's arsenal (`build_arsenal.py`) into `art\models\Weapons`; then `build.cmd` | `arsenal.log`, `art\pipeline\scripts\out\arsenal\` |
| `rss_full_build.cmd` | RaysSpaceSim `RSSEditor` build; waits for the editor to close; ends `EXIT 0` | `rss_full_build.log`, `RSS_BUILD_STATUS.txt` |
| `rss_compile.cmd`, `rss_build_compile.cmd` | per-file C++ compile checks (`-SingleFile`, editor can stay open) | `rss_compile.log`, `rss_build_compile.log` |
| `rss_rebuild.bat` | rebuilds after the editor closes, then reopens it (stashes source on failure) | `rss_build.log` |
| `import_b8_headless.cmd` | RaysSpaceSim: garments, covers, materials and empty material slots, **the editor closed** | `import_b8_headless.log` |
| `import_body_headless.cmd <Body>`, `import_hair_headless.cmd` | RaysSpaceSim: a body (before its garments), or hair, **the editor closed**. Hair with nothing after it: of every body the styles in the game whose file is newer than there, the usual way after an art build. `<Body> ["<styles>"]`: that body, all styles or those the regular expression names | the same name, `.log` |
| `merge_skeletons_headless.cmd` | RaysSpaceSim: saves each body's skeleton with every bone its garments and hair need; after any body or hair import, the editor closed | `merge_skeletons.log` |
| `b8_cpu_access.cmd [<Body> ...]` | RaysSpaceSim: CPU access on every body and garment (or the bodies named), the editor closed; one process a body, about 3 GB of memory; ends `EXIT 0`, or names the body that didn't finish | `b8_cpu_access.log` |
| `build_cpu_access_headless.cmd` | RaysSpaceSim: CPU access on every building piece, prop, tree and bush, or a smashed one leaves no bits in the released game; after an import of new ones, the editor closed; ends `EXIT 0` | `build_cpu_access.log` |
| `b8_preview.cmd <scene> <body> <garments>` | RaysSpaceSim: a dressed figure on a floor, pictures, quit (its header has the arguments) | see its header |
| `make_{lake_assets,land_material,night_sky}_headless.cmd`, `ism_usage_headless.cmd`, `no_nanite_humans_headless.cmd`, `unmask_covered_headless.cmd` | RaysSpaceSim: makes or repairs those assets, the editor closed (each header says when) | a log of the same name |
| `import_anims_headless.cmd [<Body> ...]` | RaysSpaceSim: the bodies' clips and montages, after an art build that changed the animation packs, the editor closed; all six bodies when none is named | `import_anims_headless.log` |
| `import_{hats,icons,kit,mobs,grown_trees}_headless.cmd`, `import_audio_headless.cmd [<Event> ...]` | RaysSpaceSim: those assets, the editor closed (sounds from `Saved\AudioImport`; every event when none is named, which is slow) | a log of the same name |
| `b8_fix_materials.cmd`, `covered_masters_headless.cmd`, `hair_masters_headless.cmd`, `*_empty_slots_headless.cmd`, `diag_*_headless.cmd` | RaysSpaceSim: one-off repairs and checks of imported assets | a log of the same name |
| `art_build.cmd` | `art\pipeline\build.cmd` with a log. If it can't find `build.cmd` (from Claude's shell it doesn't), call that by its full path | `art_build.log` |
| `compact_docker_disk.ps1` | as administrator: gives Docker's freed space back to Windows; the hub is down for a few minutes | console |
| `compress_unreal.ps1` (`-Undo`) | compresses the debugging data and compiler leftovers of the engine and RaysSpaceSim in place; nothing is deleted and nothing rebuilds. Again after an engine rebuild, not while Unreal runs | console |
| `unreal_names.cmd` | renames Unreal morph names in the Unreal copies | `unreal_names.log` |
| `cleanup.cmd` | empties `_to_delete`, RaysSpaceSim staged builds, prunes ALL unused Docker images (not while `deploy-game.sh` runs: its new server image is unused until rolled out); keeps `Intermediate\Build\Linux`, the server's compiled engine | `cleanup.log` |
| `cleanup_space.cmd`, `disk_scan.cmd` (+ `.py`) | disk space cleanup / report (the report also covers the engine, Docker's and Claude's virtual disks, Zen) | `cleanup_space.log`; `tmp\disk.txt` and a dated copy `tmp\disk_<date>_<time>.txt` to compare runs |
| `admin_space.cmd` | run as administrator: shrinks Docker's disk, sets the page file | console |
| `disk_audit.py` | every folder of a drive sized to a depth, links skipped, as JSON: `python tools\win\disk_audit.py "C:\\" 6 <out.json>` (4.5 min for C:) | the JSON |

## Scheduled tasks (Task Scheduler, all `conhost.exe --headless cmd.exe /c <launcher>`)

These point at `tools\win\`: `B8_ccjs`, `B8_checks`, `B8_cleanup`, `B8_cleanup_space`, `B8_disk_scan`, `B8_ex_test`,
`B8_gd_check`, `B8_godot_chest`, `B8_godot_jiggle`, `B8_gtest`, `B8_hairprev`, `B8_hairshots`, `B8_hubtests`,
`B8_rss_build_compile`, `B8_rss_compile`, `B8_rss_full_build`, `B8_stance_shots`, `B8_tob_check`, `B8_wh_build`
(each runs the launcher of the same name; `B8_ccjs` = `cc_js.cmd`, `B8_hairshots` = `hair_shots.cmd`).
`B8_checks` and `B8_hairshots` are the ones in use. Run one with `schtasks /run /tn B8_hubtests`.
To re-point: `schtasks /change /tn "\B8_x" /tr "conhost.exe --headless cmd.exe /c C:\Bacon8\tools\win\x.cmd"`.
Other tasks: "Bacon8 backup" (03:10, `scripts\backup.ps1`, a true sync to D: and E:; `docs/UPDATING.md` section 8). It was made as administrator, so only one can change it.
Its `-Destination E:\Backups` does nothing any more.
