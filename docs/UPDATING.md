# Building, updating and releasing

On the development PC, in `C:\Bacon8`. Work downwards: the art first, then each game. Steps marked **(owner)** happen only on the
owner's word. What is waiting on any of this is in `TODO.md`.

## 0. The repositories

| Repository | Folder |
|---|---|
| hub | `C:\Bacon8` |
| art pipeline | `C:\Bacon8\art\pipeline` |
| Bacon World | `C:\Bacon8\plugins\bacon_world` |
| Tears of Babylon | `C:\Bacon8\plugins\tears_of_babylon` |
| RaysSpaceSim (scripts, k8s and the Unreal project in `unreal\`) | `C:\Bacon8\plugins\rays_space_sim` |
| City Builder | `C:\Bacon8\plugins\city_builder` |

`git status` in each before a build changes anything. The owner commits. Built art and Unreal's binary assets are in no
repository: the art build makes the first again, and the nightly backup keeps the second.

## 1. The art

    cd C:\Bacon8\art\pipeline
    build.cmd --check      what is out of step; changes nothing
    build.cmd              must end with ALL IN STEP; the Godot editor closed

It writes every game's copy (`art/pipeline/README.md`).

## 2. The hub and Bacon World

- Tests, in throwaway Docker containers: `tools\win\hubtests.cmd`; `tmp\build_test.log` and `tmp\ex_test.log` end with `EXIT 0`.
  Bacon World's browser checks: `tools\win\checks.cmd`; its TypeScript tests: `tools\win\cc_js.cmd`.
- **Libraries**: `mix hex.audit` (in the test container) and `npm audit` in `assets` list the ones with published security holes. Update
  with `mix deps.update <names>`, then run the whole suite. Worth doing every month: the site is public.
- **(owner)** First `scripts/sync-models-to-k8s.sh`, after every art build and when `priv/static/models` changed otherwise: **the models before the site**. (A change that is code alone needs only the deploy below.) A new page asks for its new files at once, while the old page never asks for files it doesn't know, and the sync deletes nothing. The other way round,
  nobody had a weapon in hand until the sync was through (2026-12-30). A file that the old page reads in another form is the exception: give the new one a new name. It copies through the running site, so not during a deploy, nor beside a game's `deploy-game.sh`, which restarts the site.
  What only the live site still has (models we stopped using): `--extra` lists it and changes nothing; `--remove-extra` lists it, brings a copy into `tmp`, asks, and removes it there. Never `World/Zones`, which Bacon World's server makes there. After a deploy that no longer uses them, not before one.
- **(owner)** `scripts/deploy-prod.sh`: builds the hub and Bacon World from the working tree while the old version keeps serving, backs up both databases, then
  takes the site down and brings the new one up, and clears what the build leaves in Docker (§7). The site is down for that second part only; the script says for how long.
  If it stops, its last lines say whether the site was touched and what to type:
  - stopped before the takedown (the build, the checks, a backup): nothing has changed, mend it and run it again;
  - stopped after it: `scripts/deploy-prod.sh --no-build` tries again with the image that was built. Back to the version before: `docker tag bacon8:previous bacon8:prod`, then the same command.

  Not beside a game's `deploy-game.sh`, and nobody else writing into the tree during the build. Then open Bacon World signed in: its page is behind the sign-in, so an error there shows neither from outside nor in the tests (2026-12-29).

## 3. Tears of Babylon (Godot 4.7.2)

- `tools\win\tob_check.cmd` imports and runs the tests; `tmp\tob_check.log` ends with `DONE 0`.
- **(owner)** `./deploy-game.sh` in the plugin: zone server, client, launcher, publish. It uploads only the pieces of
  the game that changed (TEARS_OF_BABYLON.md §3) and deletes its `build/` once that is live. It needs about 25 GB free on C: (the export and its pieces take 19, and new pieces go into Docker's disk too).

## 4. RaysSpaceSim (Unreal 5.8)

- **(owner)** compiles, and releases with `./deploy-game.sh` in the plugin. Players download only what changed (RAYSSPACESIM.md §2).
- After changing the launcher: `python scripts\launcher_check\launcher_check.py` in the plugin.
- **New art goes in before the compile**, or the release goes out without it (RAYSSPACESIM.md, "Things that will bite you"): `tools\win\import_b8_headless.cmd` and its siblings, **the editor closed and no build running** (RAYSSPACESIM.md §7.1: it loads thousands of assets; the last step now runs one body at a time). An editor import is one
  body a session, and hair stalls 12-25 minutes while shaders compile: leave it alone.
- Never start an import from a Slate tick callback, nor hold a UWorld in Python across a level load.

## 5. City Builder (Unity)

`scripts\build.cmd`, then `scripts\check_build.cmd` and a look at its pictures. **(owner)** `./deploy-game.sh` in the plugin builds,
checks and publishes the game and its launcher (CITY_BUILDER.md §4). It uses the PC's Unity Personal licence. After the art files changed: `scripts\check_build.cmd "" -cbStyles all`, which loads every hairstyle too.

### An antivirus takes the launcher

Our launchers are new, unsigned programs that download programs, which is what an antivirus's guesswork looks for. Malwarebytes took City
Builder's away in the middle of a publish (`MachineLearning/Anomalous.100%`: "looks like nothing we know", not a known threat). Its
record: Malwarebytes, Detection History. Before trusting the file, compare its SHA-256 there with a fresh build's: the same source always makes
the same file.

1. **(owner)** Malwarebytes, Detection History, Allow List, Add, Allow a file or folder: the launcher's folder in the plugin
   (`plugins\city_builder\launcher`). Its own advice to developers. That folder is then not watched: nothing else goes in it.
2. `./deploy-game.sh --publish` again: it makes the launcher anew, and nothing was published before.
3. **(owner)** Report it as a false positive on Malwarebytes' forum (File Detections) with the file attached. Until they clear it, players with
   Malwarebytes lose the launcher too, and a changed launcher is a new file to it. Signing it is the lasting answer (TODO.md).

### Signing

One Azure Artifact Signing account and certificate profile sign every game's launcher and its own `.exe`: `scripts/release/sign_windows.py`,
called by each `deploy-game.sh` just before it publishes (its header explains it).

- **Settings**: `scripts/release/signing.json`, not in git (`signing.example.json`). While `profile` is empty nothing is signed: a release says
  "SIGNING IS OFF" and goes on. Once it is filled in, a failed signing stops the release before anything is live.
- **Is it ready?** `python scripts\release\sign_windows.py --check` signs a trial file for real. Every release does this first.
- **"Azure isn't signed in"**: `az login`, then again.
- **The signed copies** are in each plugin's `signed\` (City Builder's launcher: `launcher\signed\`, inside the folder Malwarebytes leaves
  alone). Keep them: every signing makes a different file, and a launcher that differs is an update for every player.
- After changing the script: `python scripts\release\sign_windows_test.py`, which needs no Azure.

## 6. What is kept of old releases

One previous release besides the live one: the hub's image (`bacon8:previous`), launcher builds on the hub, and the server images of
Tears of Babylon and RaysSpaceSim (`KEEP_OTHERS` in each `deploy-game.sh`). Rolling back:

- The hub: `docker tag bacon8:previous bacon8:prod`, then `kubectl -n bacon8 rollout restart deployment/bacon8-web`. Only when the
  release brought no database migration, or one that only adds columns. `bacon8:previous` is the last version that was running: a deploy that never came up doesn't replace it.
- RaysSpaceSim's server: `./deploy-game.sh --set <tag>`.
- Tears of Babylon's: the previous tag in `TOB_ZONE_IMAGE` in its `k3s/hub-env.yaml`, apply that file (its header has the line), then restart the hub.
- A client: "Make live" on the release in admin.

## 7. Disk space

C: fills from builds, not from the games. Look with `python tools\win\disk_audit.py "C:\\" 6 <out.json>`.

| What grows | How to get it back |
|---|---|
| A new body with its clothes and hair: 9 to 19 GB in all (measured 2026-12-27; 72 GB for the six), since it is kept in the shared art, the art build and every game. A round that also changes the other bodies leaves "before" copies beside it: 65 GB in the week that brought three bodies | Before adding one, make room; afterwards move the "before" copies to F: and empty its scratch in `art\work` |
| Docker's disk file (`docker_data.vhdx`): every build writes gigabytes into it | The deploy scripts run `scripts/docker-tidy.sh` before and after a build: it removes what nothing uses and tells the file which of its space is free, so the next build reuses it. Run it by hand after other Docker work |
| The same file never gets smaller by itself | After removing something big: **(owner)** `compact_docker_disk.ps1` as administrator. The hub is down for a few minutes |
| `plugins\city_builder\build` after a build by hand | Delete it; `deploy-game.sh` clears its own, as Tears of Babylon's does |
| `art\snapshots`: copies of masters before a change | Move to `F:\Bacon8_archive\snapshots` once the change has been seen in every game: compare the copy with the original, then delete the original. Those up to 2026-12-26 are there, except `2026-12-25_mens_hair`, which `men_install.py undo` reads. A project note that names a folder in `art\snapshots` you don't find: look there |
| Unreal's `Intermediate` folders: the engine's about 60 GB, the game's about 30 GB | Regenerable, but the next build is hours. Keep the game's `Intermediate\Build\Linux` |
| The engine's debugging data (`.pdb`, 136 GB) and compiler leftovers | `tools\win\compress_unreal.ps1` keeps them at a third of their size, in place (143 GB saved on 2026-12-26). A rebuild writes them full size again: run it after one. Its `-Undo` needs about 140 GB free |
| WSL crash dumps, `%TEMP%\wsl-crashes` | Delete |
| Visual Studio's updater: a 170 MB folder in `%TEMP%` every three hours, and its waiting updates (4 GB) | Delete the folders with eight-letter names; stop it with Visual Studio's "Automatically download updates" off (Options, Environment, Product Updates) |
| `_to_delete`: files taken out of the way by a session, in dated folders | **(owner)** `tools\win\cleanup.cmd`; look through it first, the deletion is permanent. Some of it is the only undo of a change (the journals say which): move that to `F:\Bacon8_archive\_to_delete`, where the folders of 2026-12-24 to 26 are |

**"There was a problem with WSL" in the middle of a build** (`wsl.exe ... exit status 0xc00000fd`; 2027-01-01, with VS Code closing in the same moment): restart Docker Desktop and run the script again; the volumes are not touched by it.
The code means that a program got no more stack, and when several go at once Windows had most likely run out of memory to give. WSL's own setting against that was never on: its message says `Unknown key 'wsl2.autoMemoryReclaim'`. In
`%UserProfile%\.wslconfig` put `[experimental]` on a line of its own just above it, and see that `[wsl2]` has a `memory=` of about half the PC's (without one Docker may take half anyway, and keep it). Then `wsl --shutdown`; the site is down until Docker Desktop is up again.
Close Unreal, Godot and City Builder's editor before a deploy.

**Never** `docker system prune --volumes` or `docker volume prune` (the volumes are the live databases and uploads), and never move
Docker's disk to a hard drive. RaysSpaceSim's build output is already on `F:\UnrealBuild` and stays there
(the owner, 2026-12-27). Otherwise the other drives hold only backups and what we can do without: anything a game or the site needs is on C:.

## 8. Backups

Every night at 03:10 `scripts\backup.ps1` dumps both databases to `backups/` (production data; every hub deploy does so too), copies what people
uploaded to the live site there as one `.tar` (since 2026-12-27; the newest 3 stay, and a night without a change makes none), then makes
`D:\Backups\Bacon8` and `E:\Backups\Bacon8` the same as `C:\Bacon8`: all of it, caches and built files included.

**What is deleted or overwritten on C: is gone from both copies after the next night.** A version worth keeping goes to `art\snapshots`, and later to
`F:\Bacon8_archive`, which is in no backup itself. `E:\Backups\archive` is outside the sync: nothing in it is ever deleted by it.

| | |
|---|---|
| Did it work? | `LAST_RUN.txt` in `Bacon8_backup_logs` on each drive; the logs beside it list every deleted file. A problem also shows a message on the PC's screen |
| It stopped | It changes nothing on a drive when a main folder of C:\Bacon8 is missing or nearly empty, when over 15% of the copy or 25% of a main folder would go (caches, build output, scratch and moved files don't count), when over half the files changed, or when the drive is wrong or full. Read the log. If it is right, after a big clean-up for instance: `powershell -ExecutionPolicy Bypass -File scripts\backup.ps1 -AllowDeletes` |
| What would it do? | The same with `-DryRun`: about 20 seconds, changes nothing |
| A release or an import over 03:10 | Put a later time in `tmp\backup_hold_until.txt` (`2026-12-27 06:10`): the run waits for it. A run by hand with `-Now` doesn't wait |
| A new drive | `-To G:\Backups -Setup`, then add it to `$To` in the script. It writes only to drives marked this way |
| Put a file back | Copy it from either drive |
| Put everything back | `robocopy D:\Backups\Bacon8 C:\Bacon8 /E`, then the commands in `D:\Backups\Bacon8_links.txt` as administrator |
| Put the uploads back | **(owner)** They go into the running site, over files of the same name: `cmd /c "kubectl exec -i -n bacon8 <web pod> -c bacon8 -- tar xf - -C /app/uploads < backups\uploads_<newest>.tar"`. Listing a copy this way was tested, putting one back wasn't |
| "The site has N files, the last copy has M" | Fewer than half the uploads are left on the site, so no new copy was made and the old ones stay. Find out why first; if it is right, run once with `-AllowDeletes` |
| Not in it | What links in the folder point to on F: (RaysSpaceSim's build output), and the live volumes in Docker other than the databases and the uploads: Bacon World's generated `World/Zones` (3.8 GB) are only there, and its server can make them again |

A file in use is skipped and taken by the next run. Never use `robocopy /MIR` here: it goes through a link inside the copy and deletes what the link points to.

## 9. The site's mail addresses

| Address | What it is for |
|---|---|
| `no-reply@bacon8.net` | Sends the site's mail (`SMTP_USER`, `FROM_EMAIL`) |
| `support@bacon8.net` | Help, account deletion, orders and billing, privacy requests: the Terms, Privacy, Refunds and Contact pages |
| `abuse@bacon8.net` | Abuse and security reports: the Contact page |
| `legal@bacon8.net` | Copyright (DMCA) notices: the Copyright page, and the agent's registration with the US Copyright Office |
| `admin@bacon8.net` | The operator's own, on no public page: for services that need a contact (`VAPID_SUBJECT`, Let's Encrypt) |

Billing and privacy have no mailbox of their own. The pages' text is in the database: change an address at `/pages/<slug>?edit=1`, and here.
