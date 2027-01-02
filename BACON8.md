# BACON8.md: engineering reference for the Bacon8 hub

What you read before changing this repository: how the hub is built, the decisions in force, and the rules that
break things silently when violated. `README.md` is the front door (what Bacon8 is, how to run it).

| Looking for | Read |
|---|---|
| Where to start, and what holds in every session | [`CLAUDE.md`](CLAUDE.md) |
| Where things stand, and what is left to do, everywhere | `TODO.md` beside this file, the only list (not committed: it names open security work, and this repository is public) |
| How to deploy, update and back up the hub and every game; disk space | [`docs/UPDATING.md`](docs/UPDATING.md) |
| A game | its own file: `plugins/bacon_world/BACON_WORLD.md`, `plugins/tears_of_babylon/TEARS_OF_BABYLON.md`, `plugins/rays_space_sim/unreal/RAYSSPACESIM.md`, `plugins/city_builder/CITY_BUILDER.md` |
| The art and its build | `art/README.md`, `art/pipeline/README.md` |
| Why something was decided, and when | `docs/journal/`, each game's `journal/`, `git log` |

**Rules for this file, and for every project doc**

- It says what is true now. A change edits the section it belongs to; it does not add a dated entry. Session notes
  go in the `journal/` folder beside the doc, and nobody needs them to work.
- Open work goes in `TODO.md` and nowhere else, and comes out when it ships.
- This file is public: no hostnames, addresses, credentials or cluster names. Operator notes are in `docs/UPDATING.md`
  and `tools/win/README.md`.
- No handoff files. A session ends with these docs true, and the claude.ai Project's copies refreshed if it has one. They are the only memory every
  session shares: a Project's own chat, memory and files are not seen from another account.

---

## Contents

1. [What Bacon8 is](#1-what-bacon8-is)
2. [Decisions in force](#2-decisions-in-force)
3. [Architecture](#3-architecture)
4. [Repository layout](#4-repository-layout)
5. [Naming: code names vs stored names](#5-naming-code-names-vs-stored-names)
6. [Invariants: break these and something fails silently](#6-invariants)
7. [Subsystems](#7-subsystems)
8. [Desktop shell and start menu](#8-desktop-shell-and-start-menu)
9. [Chat channels](#9-chat-channels)
10. [Development workflow](#10-development-workflow)

---

## 1. What Bacon8 is

A self-hostable Phoenix/LiveView server for running an online community around games:

- accounts, authentication and account security
- real-time chat channels with presence
- a windowed "desktop" UI shell
- user file storage
- a storefront with a hub-wide virtual currency, subscriptions and two payment providers
- a **games platform**: a backend that game clients and dedicated servers talk to
  (accounts, characters, server registry, client release distribution with a
  self-updating launcher)

Games plug into the hub as **plugins** (§7), WordPress-style: Bacon World (in the browser, the reference
implementation of the plugin API), Tears of Babylon (Godot), RaysSpaceSim (Unreal) and City Builder (Unity). They live
in their own repositories and depend on the hub; nothing in this repository may depend on them.

It is a monolith you fork and keep, not a generator. Subsystems are separated so that a
fork can delete the ones it doesn't want; `README.md` lists what removing each costs.

### What it is not

- Not a game engine. Game clients and servers are separate programs that use the hub's
  HTTP API.
- Not multi-tenant. One deployment is one community.

---

## 2. Decisions in force

The owner's, unless a reason is given. The dated log they were distilled from is `docs/journal/2026.md`.

### Core and plugins

| Decision | Why |
|---|---|
| The hub is a reusable core; games and commerce are plugins, in-tree folders `plugins/<slug>/` compiled into the app and switched on at `/admin/plugins`. A private plugin is its own repository cloned there and gitignored by the hub. Accounts, content (pages, blog) and the plugin framework stay in the core; anything a site might not want is a plugin. | A site that sells nothing or runs no games shouldn't carry the code. A Mix-package model would be circular. |
| One game, one folder, one repository, with the engine project inside its plugin. `bacon_world`, `rays_space_sim`, `tears_of_babylon` and `city_builder` are private; `bacon_store`, `chat_channels` and `feedback` ship with the hub. | Two folders with one name was confusing; sellable games stay out of the public repo. |
| The plugin slug (folder name) and the game slug are separate: RaysSpaceSim stays `rays-space-sim` on the wire. Plugins declare `previous_slugs/0`, and old links answer 301. | Existing clients keep working. |
| `BACON8_ACTIVE_PLUGINS` sets which plugins are active until an admin toggles them. | A private plugin is on from the first boot without the hub naming it. |
| Plugin data hooks ask every installed plugin and fail safe (a crash means keep the user's data). | Switching a plugin off must not delete what it owns. |
| No Git LFS anywhere. Unreal's binary assets and the art masters are in no repository; the nightly sync to D: and E: is their other copy, and it deletes what C: deleted (`docs/UPDATING.md` section 8). | Owner's choice: rely on backups. |
| Nothing is built on the development PC by hand (no `npm`, no watchers); images are built in Docker. There is no CI: tests run in throwaway containers before a commit, and production images come only from `deploy-prod.sh`. | CI had never passed, and couldn't see the private plugins. |
| One baseline migration per database, new migrations after it; web pods wait for migrations. | A fresh install builds the real schema; new code never serves the old one. |

### Accounts, storage, safety

| Decision | Why |
|---|---|
| Storage tiers: Free 1 GB, 10, 25, 50, 100, custom to 1000, at $0.50/GB/month; a paid tier replaces the free one (`Bacon8.Drive.Plans`). Guest and Banned have none; admins are unlimited. Largest upload: members 25 MB, moderators 50 MB, editors and GMs 1 GB (`Drive.Policy`). | |
| Banning deletes posts, messages and reactions at once, and locks the drive, purged after 30 days unless the role comes back. Deleting an account that has bought anything anonymizes it. | A mistaken ban must be recoverable; sales records outlive the account. |
| Illegal content: hide first, keep the evidence a year, report, then ban. Removed files' SHA-256s are refused on every upload path. | US law; `docs/trust-and-safety.md`. |
| The browser session is set only by the sign-in page's hand-off (invariant 20). A visitor's address is read once, by `Bacon8Web.ClientIP` (invariant 19), and private addresses are never blocked. | Both were open doors. |
| Visitors' real addresses are not stored (the owner, 2027-01-01): behind Docker Desktop all have the same one, and that stays. | `docs/visitor-addresses.md` |
| Secrets are rotated by one script, on a schedule and after any exposure; a webhook's secret travels in a header. | `docs/secrets-rotation.md`. |
| Phone notifications are Web Push, not an app; the worker is `/push/sw.js` with scope `/push/`. | No store accounts or review; `/` belongs to Bacon World's worker. |
| Suggestions & Bugs reach Claude through a runner on the development PC. A fix deploys by itself only when the owner has switched that on, its tests and a second review pass, and it touches nothing security-sensitive. | A member's text can't steer a sensitive change into production. |

### Store

| Decision | Why |
|---|---|
| Stripe first, PayPal after, both behind a provider behaviour and hosted checkouts. The store sells Gems, in-game items, access passes, downloads, license keys, plugins and subscriptions; no physical goods. | Card data never touches the hub. |
| Gems: 100 = US$1, hub-wide, no bundle bonuses; packs of $5 to $100. A cart gives one receipt with one order number. | |
| All sales are final. Cancelling a subscription stops the next renewal. The one refund is a duplicate payment, flagged for the owner to make in Stripe. While a payment is disputed, everything it delivered is taken back. | |
| One open card checkout per buyer, 31 minutes; an unpaid one is not a purchase. | Back from Stripe left "Pending" orders. |
| Plugins are sold from `release/<plugin>/<version>` branches, packaged by `scripts/release/package_plugin.py` from the commit, never the working tree. | |

### Games platform

| Decision | Why |
|---|---|
| Games tables can't reference `users` (another database); every query is scoped by the authenticated user id. | §3. |
| Building pieces, placements, item/creature/zone definitions and the 100-slot bank are hub services every game shares (`Bacon8.Building`, `GameContent`, `GameBank`). Bacon World's Studio edits its own rows of the same tables. | One catalogue, one set of rules. |
| Each download game has its own page in code (`Bacon8Web.Components.GamePage`): pitch, pictures, requirements, and the live build's size. Browser games open the game. | A CMS page can't show whether a build is live. |
| Deployments and client releases keep the live build and one previous one (`Releases.@keep_others`, each `deploy-game.sh`'s `KEEP_OTHERS`, `bacon8:previous`), and every deploy script clears Docker before and after (`scripts/docker-tidy.sh`). | Disk; each build is gigabytes, and Docker's file on C: only grows. |
| The download games' launchers ask where the game goes, suggest a folder in `C:\Program Files`, show where it is, and can move it. RaysSpaceSim's and City Builder's are one program with one file of differences (`Game.cs`); City Builder's needs an account only to download, never to play. | |
| **PvP is one switch a character, kept by the hub** (`Bacon8.Games.Pvp`): off at first, and ten minutes between uses in every game. | So nobody turns it on for a blow and off again, nor gets round it in another game's client. |

### Rules shared by every game ("change one, change all")

| Rule | Where |
|---|---|
| Assets are ours, CC0, or licensed for commercial use and credited, with the source files never redistributed. DAZ-derived meshes are allowed; the owner buys the interactive licences before a game that ships them launches. | `art/source/*/LICENSES.md` |
| Characters use the B8 skeleton and six bodies (`Male`, `Male_v2`, `Male_v3`, `Female`, `Female_v2`, `Female_v3`), and one look data model (`appearance.ts`/`.ex`/`.gd`, `FB8Look`). New characters start as v2; a saved look without a model stays v1. The creators work alike: the same sliders, left-drag turns, right-drag pans, the wheel zooms, no presets. No two sliders do nearly the same; an older look's that are gone are put into the ones that are left (`mergeOld`). Everyone starts in underwear, which is equipment. | `art/pipeline/README.md` |
| **"No nudity"** is in every game's options that has a sign-in, and on for everybody until they turn it off, which asks whether they are 18 or older (the owner, 2027-01-01; nothing asks at sign-up any more). On, everybody one sees wears the plain starter underwear at least. It is the account's, for all games at once, and changes what is drawn for that person alone. | `Bacon8.Accounts.Nudity`; `nudity.ts`, `nudity.gd`, `B8LookComponent` `Decent` |
| **The skin's gloss** is one slider in every creator (`gloss` in the look, 0 to 1; 0.4 until somebody moves it, on every body and on every character made before there was a slider): 0 is the muted shine of the other five bodies, 1 the v2 woman's own, on all six. | `appearance.ts` `skinRoughness`, `appearance.gd`, `B8Look.cpp`, `B8Look.cs` |
| **On the move with a weapon in the hands the chest is held steady over the hips**, at the ready or not: 0.1 of the run's swing with one-handers and pistols up, 0.15 with both hands on it (a long gun too), 0.35 carried by the side. Empty-handed the run is its own. | `anim-driver.ts` `steadyClip`, `b8_steady.gd`, `B8AnimInstance.cpp` |
| **Long hair and a plate helm**: in Bacon World and Tears of Babylon it comes out from under the rim; RaysSpaceSim hides all of it. Kept as it is in each. | `human-factory.ts`, `b8_character.gd`; the helms' numbers: `gltf/helm_hair.mjs` |
| One set of 20 equipment slots, one paper doll, EverQuest coins (10 copper = 1 silver ...). | each game's doc |
| Merchants, the bank and selling are Bacon World's: the inventory opens beside the window, right-click moves an item either way. | |
| **Animals on four legs share one skeleton**, 33 bones, and one maker of clips; new ones go on it. Deaths are worked out by physics when the model is built. | `art/pipeline/README.md` |
| **Mounts**: horse, cow, goat, sheep, duck, goose, giant peacock, the drakes, the Kraken and rideable dinosaurs, bought in the store or won off a boss, belong to the account and are ridden in every game that has a sign-in, through its stablemaster. They fight with their own two attacks. RaysSpaceSim allows them only in single-planet Holo-sims; solar systems keep the ships. The list and who owns what are the hub's (`Bacon8.Mounts`). So far: the three drakes and the Kraken, in Bacon World, Tears of Babylon and RaysSpaceSim; the seven animals in Bacon World: horse, cow, goat and ram $5, the duck $7 (it swims as fast as the Kraken), the goose $10 and the peacock $12 (both fly). **Bacon World's bosses leave one**: Baconator, the Kraken, the dinosaurs' and the farm animals'; who did 2% of its hit points in damage, and their group near by, has 5% each. The rest follows. City Builder has no sign-in, so no mounts. The Kraken goes ashore too. | `docs/games-platform.md`, `TODO.md` |
| **The same keys in every game**: X puts the weapons away and takes them out, V is the PvP switch, B is Break ("Break objects", never "Smash"), M calls or dismisses the mount, N is the map, and Space jumps higher the longer it is held. None of them is given to a skill. Shift with A or D, weapons out, is a side-step in Bacon World, RaysSpaceSim and Tears of Babylon. Each game's options list them. City Builder has only the jump: no weapons, mounts or PvP, and its V changes the view. Bacon World and Tears of Babylon have the night's wisp on L, and a chat: Enter writes in it, / begins a command. | each game's key list |
| **Skills are done at once and cost stamina; spells take a casting time and mana.** In Bacon World and RaysSpaceSim skills sit on seventeen triggers: Q, E and F, each alone, with Shift, with W and with D; Shift + left or right click, W + left or right click, D + left click. T and Z are free. **The skills' bar is two rows of ten, like the spells'**: the bare buttons and Shift, then W and D, each half a row (left, right, Q, E, F), every place with its keys written on it. **Each player moves and sizes both bars**, and the game remembers it. Tears of Babylon has one row of ten each: skills on E, F, G, Z, H and the same with Shift, spells on 1 to 0. | `skill-triggers.ts`, `CosmicSkills.h`; `window-drag.ts` `makeBar`, `CosmicHUD.cpp` `DrawBarGrip`; `ability_bars.gd` |
| **Creatures chase far, and go home untouched** (2027-01-01): at least five times as far as they did. Whatever makes one give up (its leash, nobody left to fight, somebody it can't reach), it is whole again at once, runs home half as fast again as it chased, and until it is there it notices nobody and nothing touches it: no blow, spell, hold or call. When the one it is after falls or gets away it turns first on the next who hurt it. What bites reaches no further up than its own back and a metre; what shoots, as far up as along. | `mobs/brain.ex` (World tuning `mob_chase_mult`), `B8HullCreature.cpp` (`ChaseFar`), `creature.gd` (`CHASE`) |
| **Landscape mode is Shift+`, beside build mode's `**, for admins only: its tools, what they do to the ground, the changes and their undo are the hub's, one list for every game. Changes lie over a zone's ground and never rewrite it, so "as made" is always there. Rivers and lakes hold water in Bacon World; Tears of Babylon has no water yet; in RaysSpaceSim the ground to shape is a Holo-sim's that was made on a zone's land. **A zone's ground is saved under a name and brought back**, in landscape mode's window and on the admin's World pages (Bacon World, Tears of Babylon), which also send it to World Creator and take it back. Explosions dig nothing, and there are no caves. | `Bacon8.Landscape`, `Bacon8.Ground` (docs/games-platform.md), `land-mode.ts` |
| **One skill and spell tree for Bacon World and RaysSpaceSim**, which have the same abilities; Bacon World's costs, waits and damage hold. Tears of Babylon has a tree of its own, of six branches (Ranger, Hunter, Cleric, Tank, Assassin, Arcane), and twenty skills and spells of its own, three or four on each branch. In all three: **everyone starts with Recall and nothing else** (the owner, 2027-01-01), two points a level, and a point can be taken back. | `abilities.ex` and `skill_tree.ex`, exported to `b8_skills.txt`; `progress/abilities.ex` and `progress/tree.ex`, to `data/progress.json` |
| **Six attributes, STA, STR, DEX, AGI, INT, WIS**, ten of each at the start and none given by a level: they stand on the trees, and weapons and armour add to them. Strength is behind every melee weapon, dexterity behind bows and guns, intelligence behind spells and energy weapons, agility behind dodging, wisdom behind whatever heals, stamina behind health. | `attributes.ex`, `CosmicSkills.h`, `progress.gd` |
| **Weapons and armour are Bacon World's in every game**, on one scale of levels: no kind is far better than another of its level. The end-game ones carry an effect, written once in Bacon World and exported to the others. **Creatures leave them by their own level**, in all three, and **a skill made for a weapon needs it in the hand** in Bacon World and RaysSpaceSim |
| **Fifty levels that take real time**, each longer than the last: minutes for the first, hours for the twentieth, about 175 hours for all by estimate. | `BaconWorld.Balance`, `TEARS_OF_BABYLON.md` §3 |
| **The trees' icons are painted by code from our own models**, one source for all the games; a node lights up and goes out with an animation and a sound in each. | `art/pipeline/icons/README.md` |
| **The camera looks over the right shoulder** for as long as a one-handed gun is in hand, so the crosshair is beside the head. **With any gun, crossbow or bow in the main hand the right button is the focused aim**: held, the camera comes in over the shoulder and zooms, and the left button shoots. What takes both hands has nothing else on that button: skills that sit on a right click rest until another weapon is out. A bow stays up while it is aimed, a pistol's sights come up before the eyes. Only with a second gun in the other hand does the right button fire that one; a blade or a shield there waits. A shot goes where the crosshair points. | `controls-math.ts` `gunShoulder` and `AIM`, `third_person_player.gd`, `CockpitCameraComponent`, `CosmicMeleeComponent` `AimsWithRight` |
| Cloth (capes, skirts) is one simulation written three times, line for line: `cloth-sim.ts`, `b8_cloth.gd`, `B8Cloth.cpp`. A change to one goes to all. | `art/pipeline/README.md` "Cloth" |
| A garment never cuts a hole at its edge: what is under it goes on under the edge. Art faults (weights, cracks, slider keys, covers) are fixed in the art build, so every game gets the fix. | `art/pipeline/README.md` |
| Lamps, fires and crystals give light, from one table of 13. | `lamp-lights.ts`, `lamps.gd`, `B8Placement.cpp` |
| **Display settings, in the three download games.** A new window mode or size is picked, changed by an Apply, and kept only if the player says so within 15 seconds; else the last one comes back. Only sizes the screen can show. The first time a player stands in the world the graphics card is timed and one of four qualities chosen, the highest that draws in 14 ms (60 frames a second with some to spare); the player's own choice ends the test, and a button runs it again. The test is written three times, number for number: a change to one goes to all. Bacon World has no window of its own, and its Resolution on "auto" measures all the time. | `CosmicQualityTest.h`, `quality_test.gd`, `QualityTest.cs` |
| No browser pop-ups: `b8Confirm` / `b8Prompt` / `b8Alert` (`assets/js/b8_dialog.ts`). Site backgrounds are SVG and CSS, never WebGL. Menus take the profile's glass colour and opacity; `glass_theme.ts` and the script in `root.html.heex` do the same sums. | |

---

## 3. Architecture

```
                 ┌──────────────────────────── Bacon8Web ──────────────────────────────┐
 browser ──────▶ │ Endpoint ─ UploadsGuard ─ Plug.Static ─ Session ─ Router            │
                 │   LiveViews (pages, admin, and the plugins': store, chat, games)                     │
                 │   DesktopLive (global live_component on authed pages)               │
                 │   Channels (chat, presence)                                         │
 game client ──▶ │   /api/auth/*  /api/games/:slug/*  (JSON, Guardian bearer)          │
 game server ──▶ │   /api/games/:slug/*  with X-API-Key (server key)                   │
                 └───────────────────────────────┬─────────────────────────────────────┘
                                                 │
                 ┌──────────────────────────── Bacon8 (contexts) ──────────────────────┐
                 │ Accounts  Security  Content  Files  Scheduler  Settings             │
                 │ Notifications  Email  Moderation/Audit  Desktop                     │
                 │ Games (platform core)   Drive   Entitlements   Plugins              │
                 └──────────┬──────────────────────────────────────┬───────────────────┘
                            │                                      │
                  Bacon8.Repo (site DB)               Bacon8.GamesRepo (games DB)

 plugins/: Bacon Store (/store: products, Gems, payments), Bacon World (/games/bacon_world),
           and any private plugin; each reaches core only through its public contexts.
```

### Two databases

| Repo | Holds | Migrations |
|---|---|---|
| `Bacon8.Repo` | users, content, forum/chat, store and wallet, files and drive, scheduler, plugin states | `priv/repo/migrations` |
| `Bacon8.GamesRepo` | games platform: games, characters, servers, releases; plugins' tables | `priv/games_repo/migrations`, `plugins/*/priv/games_repo/migrations` |

Games tables cannot foreign-key to `users`, because that table is in the other database.
Their `user_id` columns are bare `binary_id` **by design**. Integrity is enforced in the
context functions, which always scope by the authenticated user id.

### Authentication

- **Browser:** the signed session cookie holds the user's id (`user_id`), read by `Bacon8Web.Auth`
  (plug) and `Bacon8Web.UserAuth` (LiveView `on_mount`, which also turns away banned and inactive
  accounts on every mount). `Bacon8Web.Auth.put_user/2` sets it, and only two places call that, both after the
  password was checked: `AuthController.login_success`, which the sign-in page (`AuthLive`, a LiveView, which can't
  write a cookie) sends the browser to with a hand-off token it signed for that user (invariant 20), and `POST /api/auth/login`.
- **API / game clients:** Guardian JWT bearer tokens (`Bacon8.Auth.Guardian`).
- **Ending sign-ins** (`Bacon8.Accounts.Sessions`): the cookie and the token both carry the account's
  `session_version` from when they were made, and are good only while the account still has it. A new
  password counts it up, and so does "Sign out everywhere" on the profile. Read a session only through
  `Sessions.user/1`; `Accounts.get_user(session["user_id"])` would let an ended one in.
- **Two-factor sign-in** (`Bacon8.Accounts.TwoFactor`), off until a person turns it on in the profile's security tab:
  `authenticate_user_secure/3` then answers `{:two_factor, user}`, which signs nobody in; `finish_two_factor/3` does, with
  the authenticator app's code or a backup code. The API answers 401 with `error_code: "two_factor_required"` until the
  login carries `code`. An admin turns it off for someone locked out (`/admin/user-management`).
- **A new mail address** (`Bacon8.Accounts.EmailChange`) counts only once the person has typed in the code mailed to it and their password. Until then it
  waits in `users.new_email` and the account keeps the one it has; then the old address gets a letter. `User.profile_changeset/2` doesn't take an address: no other way round it.
- **Sign in with Google** (`Bacon8.Accounts.Google`), off until its two keys are set: known by Google's own id, linked to the account that confirmed the same address, two-factor asked for as
  well. Whose account it is, and what the owner has to set up: `docs/google-sign-in.md`.
- **Wrong passwords** are throttled per address and account (`Bacon8.Accounts.RateLimit`); no account is
  ever locked by them, so nobody can lock another person out.
- **Dedicated game servers:** `X-API-Key` matching `GAMES_SERVER_API_KEY`, always
  together with an explicit `user_id`. This key can act as any user, so it is read only
  from the environment and never from a file that could be shipped to a client.

**The load-bearing property of the games API: a client never asserts who it is.** It
presents a token; the server asks the hub to turn that into a user id, then asks for
records *scoped to that user id*. A forged or borrowed id returns 404 from the hub.

---

## 4. Repository layout

```
lib/bacon8/                contexts (business logic, Ecto schemas)
  games/                   games platform core
  plugin.ex, plugins/      plugin behaviour, discovery, active state, runtime
  drive.ex, drive/         user storage (§7)
  building.ex, landscape.ex, game_content.ex, game_bank.ex   services every game shares
  safe_path.ex             path confinement, used for every client-supplied path
lib/bacon8_web/
  endpoint.ex              plug order matters, see §6
  live/                    LiveViews; admin_live/ for /admin; desktop_live.ex is the desktop shell
  plugs/uploads_guard.ex   authorises /uploads
  controllers/api/         JSON API
priv/repo/migrations       site DB
priv/games_repo/migrations games DB (plugins add their own folders)
assets/                    esbuild + tailwind
plugins/                   one folder per plugin; the private ones are their own repositories
art/                       its own repository for the pipeline; everything else in it is gitignored (art/README.md)
  models/                  THE MASTERS, the only models anyone edits
  pipeline/                the build that writes the web pack and every game's copies
  source/                  licensed and CC0 sources, never redistributed (`library` is a link to it)
  build/                   what the art build makes per engine; regenerable
k3s/                       kustomize base + overlays (dev, prod)
config/runtime.exs         all deploy-time configuration, from env vars
tools/win/                 the development PC's scripts (its README lists them)
backups/                   nightly database dumps and the site's uploads: production data, never read by an assistant
docs/                      one file per subsystem; docs/journal/ has the history
```

The hub ignores every plugin folder it doesn't ship. `.dockerignore` keeps the engine projects (`plugins/*/unreal`,
`plugins/*/unity`, `plugins/*/godot`), `art/` and `_to_delete/` out of the web image; the deploy builds from the working
tree, so check `git status` for unfinished work first.

---

## 5. Naming: code names vs stored names

Every name is **Bacon8**, stored names included. Code
names (modules, functions) can change in any commit. The names below are **stored**
somewhere outside the source tree, so changing one is a migration with downtime and a
runbook, not a find-and-replace:

| Name | Where | What renaming it would do |
|---|---|---|
| session cookie `_bacon8_key`, salt `bacon8_session` | `endpoint.ex` session options | Invalidates every session cookie. Everyone is logged out. |
| release `bacon8` (`bin/bacon8`, `rel/bacon8`) | `mix.exs` `releases/0`, Dockerfiles, k8s jobs, scripts | Every job and script that runs `bin/bacon8 eval ...` must change in the same deploy. |
| node name `bacon8@<pod ip>`, libcluster `kubernetes_node_basename` | deployment manifest, `runtime.exs` | Pods from old and new builds cannot cluster during a rollout. |
| database names `bacon8_*`, `bacon8_games_*` | config defaults, configmap | A dump and restore into the new names. |
| namespace `bacon8`, objects `bacon8-*`, PersistentVolumes and their host directories | `k3s/` | Volumes are bound by name; renaming one orphans its data unless the data is copied across first. |
| container user `bacon8`, uid 100 / gid 101 | Dockerfiles; the deployment's init container (`chown 100:101`) | Files already on the volumes keep their owner. The ids are pinned so a rebuilt image can still write them. |
| Postgres `application_name` labels | `runtime.exs` | Cosmetic (`pg_stat_activity`), but monitoring queries match on them. |
| a plugin's slug, e.g. `city_builder` | the plugin folder and `lib/city_builder/plugin.ex` (discovery needs both to match: a folder renamed without the code makes the hub skip the plugin), `slug:`, `/games/city_builder` and `/admin/city_builder`, the games database's `city_builder_*` tables, the GitHub repository City_Builder | Links and bookmarks break; the tables need a migration; the plugin is found under a new id, so its active state and any store entitlement keyed on the slug are lost unless migrated. |

**Game clients and servers carry names too.** They are separate builds with their own
copies of the names they use: command-line flags, environment variables, module paths.
Renaming anything a game reads means rebuilding and shipping every client and server in
step, and an Unreal game also needs CoreRedirects for renamed modules and types, or its
Blueprints lose their parent classes.

**Ecto telemetry follows the app name.** Repo events are `[:bacon8, :repo, :query]`, so
metric names in `telemetry.ex` are `bacon8.repo.query.*`.

---

## 6. Invariants

Each of these has already cost a build, an outage, or a security hole.

1. **Every client-supplied path goes through `Bacon8.SafePath`.** `Path.join/2` does not
   resolve `..`; `Path.join(user_root, "../other_user/x")` escapes. Use `SafePath.resolve/2`
   for paths and `SafePath.filename/1` for single names (upload `client_name`, folder
   names).

   **SafePath confines; it does not decide ownership.** `Uploads.delete_file/1` deletes anything
   under uploads/ except the drive's blobs, so a URL or path that came from a browser, or from a
   column a form can set, must first be checked against what that user may touch: compare it with
   the user's own listing (`ProfileLive.own_avatar?/2`), or match the exact folder it must be in
   (`ChatChannels.Channel.icon_path?/2`, `Content.InlineMedia.remove/2`). Never cast a stored file
   path from form params.

2. **`UploadsGuard` sits directly before the `/uploads` `Plug.Static` in `endpoint.ex`.**
   It is what keeps `users/<id>/` and `<id>/files/` private and what adds
   `nosniff` / sandbox headers. Moving it after `Plug.Static`, or adding another static
   mount over the same directory, makes private files public again. Nothing will error.

3. **`Plug.Static` options are evaluated at compile time.** `@uploads_root` in
   `endpoint.ex` is decided when the release is built (`/app/uploads` if it exists in the
   build environment, else `uploads`). The guard and the static plug must use the same
   value, so both read the module attribute.

4. **Never serve active content inline from our origin.** HTML, SVG, XML and JS uploads are
   refused (`SafePath.active_content?/1`), and `/uploads` opens only a short list of types
   inline (`SafePath.inline_safe?/1`: pictures, video, sound, PDF, text); every other one is sent with
   `Content-Security-Policy: sandbox` and `Content-Disposition: attachment`. A user-uploaded `.svg` rendered inline can steal
   sessions. **Any XML type can run script**, not only SVG: `.rss` and `.atom` can too. The list of
   refused uploads names extensions; when the MIME library learns a new XML or HTML type, add it (`safe_path_test.exs` checks).

5. **Signed URLs carry their lifetime inside the token.** `Uploads.signed_url_for/2`
   signs `max_age` into the token, capped at one day; the controller verifies without
   passing `max_age`. Never accept a lifetime from the query string.

6. **In HEEx and conditionals, use `&&` `||` `!`, not `and` `or` `not`, on anything that
   can be nil.** `and` raises `BadBooleanError` on nil and takes the whole page down with
   a bare 500.

7. **`POST /api/auth/dev-verify` must 404 in prod.** It marks any email verified without
   authentication. It is enabled only by `:allow_dev_verify` in `dev.exs`/`test.exs`.
   Do not "fix" the prod 404.

8. **The games server key is environment-only.** See §3. A missing key makes every game
   server join look like a broken join gate. The log says the variable is not set.

9. **Login rate limiting is per IP.** Local testing from `127.0.0.1` with rapid restarts
   produces `429`, which looks like a wrong password.

10. **Elixir version is pinned (`~> 1.19.0` in `mix.exs`).** `elixir:latest` images are
    newer and refuse to build. Pin Docker base images to `elixir:1.19*`.

11. **The drive blob store lives on the uploads volume but must never be served by path.**
    `Storage.Local` defaults to `<uploads>/_drive`, which is inside the directory
    `Plug.Static` serves at `/uploads`. `UploadsGuard` answers 404 for every
    `/uploads/_drive/...` request. Bodies are only served by `DriveController` after
    `Drive.can_read?/3`. If you move the root, keep it out of every static mount.

12. **Change roles only through `Accounts.change_role/3`.** It is what locks the drive,
    revokes tiers and cancels subscriptions. `role` is no longer cast by the profile or
    admin changesets, so `update_user/2` cannot change it.

13. **The desktop is a LiveComponent.** It never receives `handle_info`, and
    `send(self(), ...)` from it goes to whatever page LiveView is mounted, which doesn't
    handle the message. Update component state directly (see
    `refresh_file_manager/2`). In the browser, a hook inside it sends with
    `pushEventTo('#bacon8-desktop', ...)`: a plain `pushEvent` goes to the page, which crashes on it.

14. **Run migrations with `mix bacon8.migrate`**, not `mix ecto.migrate`: only the
    former includes installed plugins' migration folders. Releases use
    `Bacon8.Release.migrate/0`, which does too.

    Each database (and each plugin) starts from one baseline migration generated from
    production's schema; schema changes are new migrations after it. Never edit a baseline.

    In Kubernetes the `db-init` job migrates, and the web pods' `wait-for-migrations` init
    container (`Bacon8.Release.await_migrations/0`) holds the app back until nothing is
    pending, so new code never serves the old schema. A pod whose image brings migrations
    that were never run stays in `Init` while the old pods keep serving; run `db-init`.

15. **Line endings.** The repo stores LF. Windows checkouts use `core.autocrlf=true`,
    except shell scripts: `.gitattributes` keeps `*.sh` LF on every checkout, because they
    run inside Linux containers and a CRLF shebang (`/bin/bash\r`) cannot be executed.
    `bacon8-start.sh` is the web pod's entrypoint, so a CRLF copy stops the pod starting.
    Tools that rewrite files must preserve the working-tree line endings and must not leave
    a lone `\r` (a bare CR at end of file does not parse in Elixir). If a non-Windows git
    reads a Windows checkout it shows every line as changed; compare with
    `git diff --ignore-cr-at-eol`.

16. **The `:api` pipeline has no authentication.** Anything that returns account data or
    checks a password belongs in `:api_auth`, `:api_authenticated` or `:games_api`, or
    checks the caller itself. Passwords are checked only through
    `Accounts.authenticate_user_secure/3`, which applies the IP rate limit, the lockout and
    the banned/disabled/unverified checks; `authenticate_user/2` has none of them.

17. **`/models` serves runtime formats only.** `ModelsGuard` answers 404 for anything that
    isn't a format a 3D client loads (`.gltf`, `.glb`, `.bin`, `.fbx`, textures...). The
    volume also holds `.blend` scenes and `.zip` downloads, which many asset licences do
    not allow redistributing. Keep the guard directly before that `Plug.Static`. It also refuses
    what an installed plugin names in `private_models/0` (Bacon World's v2 and v3 bodies, whose
    licences forbid a plain download); the plugin hands those out itself.

18. **A page must notice a deploy itself.** LiveView reconnects an open tab to new code but keeps
    the old JavaScript, so every root LiveView mounts `Bacon8Web.StaticReload` (through
    `use Bacon8Web, :live_view`), which reloads when `static_changed?/1` says the tracked assets
    (`phx-track-static` on `app.js` and `app.css` in the root layout) changed. Keep those
    attributes, and don't give unversioned static files a long cache: the `/` `Plug.Static` keeps
    them an hour (`cache_control_for_etags`).

19. **The visitor's address is `conn.remote_ip`, set once by `Bacon8Web.ClientIP`.** Never read
    `x-forwarded-for` or `x-real-ip` yourself: the first `X-Forwarded-For` entry is whatever the
    visitor typed. `ClientIP` believes those headers only from a trusted (private) peer, i.e.
    the ingress; LiveViews use `Bacon8Web.ClientIP.from_socket/1` (connect info `:peer_data` and
    `:x_headers`). Keep the plug first in the endpoint, before anything logs or limits by address,
    and never add Docker Desktop's `192.168.65.0/24` to ingress-nginx's `proxy-real-ip-cidr` (`docs/visitor-addresses.md`).

20. **Only the sign-in page's hand-off sets the browser's session.** `GET /auth/login_success` signs the
    browser in as `user_id` only with `handoff`, a `Phoenix.Token` that `AuthLive` signs for that user
    after `Accounts.authenticate_user_secure/3` (and `finish_two_factor/3`, for an account with two-factor sign-in) has passed, or Google's answer (`Accounts.sign_in_vouched/2`) (`AuthController.handoff_token/1`, salt
    "login handoff", good for 60 seconds), and gives the session a new id. Any other code that wants to sign a browser in
    goes through the same hand-off; never `put_session(:user_id, ...)` from a value a request
    supplied. Tests: `test/bacon8_web/controllers/auth_controller_test.exs`.

21. **A named ETS table belongs to a process that lives as long as the application.** A table dies
    with the process that made it. A request that makes one takes it away a moment later.
    `Bacon8.Building.Tables`, a GenServer started in the application's tree before the plugins, owns
    `:bacon8_building_hp` and `:bacon8_building_rev`; the lazy `ensure_tables/0` stays for the tests. Make a new shared table the same way (as
    `Bacon8.GameStatus` does its cache).

22. **A game's LiveView never hands `assigns` whole to a function in `render/1`.** LiveView can't see
    which assigns such a call reads, so it re-renders it on every change and sends the result again,
    changed or not; the browser then rebuilds the LiveView's HTML and morph-patches the page. In Bacon World
    one such attribute cost ~22 ms of main thread per position update: 25 fps walking instead of 60. Pass the assigns themselves
    (`scene_state(@world_mode?, @current_character_payload, ...)`). Admin and editor pages still do it in
    places (`creatures(assigns)`, `status(assigns)`, `can_edit?(assigns)`); harmless at their rate.

23. **LiveView's own ways that fail without a warning.** It hears clicks on the window, so `event.stopPropagation()` beside
    or around a `phx-click` makes a button that does nothing; only the nearest `phx-click` runs anyway. The assign names
    `uploads`, `streams` and `flash` are its own: a page that sets one answers 500. `test/bacon8_web/live/every_page_test.exs`
    opens every page of the site and its plugins as an admin, a member and a visitor; run it after updating Phoenix.

---

## 7. Subsystems

Read the full text before changing one.

| Subsystem | What it is | Full text |
|---|---|---|
| User storage and the file explorer | Each user's drive (`drive_files`, `drive_folders`, `drive_blobs`), quotas, share links, the desktop explorer | [docs/storage.md](docs/storage.md) |
| Store, payments, Gems, entitlements | The `bacon_store` plugin at `/store`; tables `store_*`, `wallet_*`, `payment_events` | [docs/store.md](docs/store.md) |
| Games platform and plugins | Characters, servers, releases and launchers, session claims, entitlements; the plugin API; shared building, content, bank and physics | [docs/games-platform.md](docs/games-platform.md), [plugins/Bacon8_Plugin_Integration.md](plugins/Bacon8_Plugin_Integration.md) |
| Pages and blog | The in-place page builder | [docs/pages-blog-builder.md](docs/pages-blog-builder.md) |
| Trust and safety | Reports, takedowns, evidence, what the law asks | [docs/trust-and-safety.md](docs/trust-and-safety.md) |
| Phone and desktop notifications | Web Push for every notification | [docs/notifications.md](docs/notifications.md) |
| Sign in with Google | Whose account it is, how it is kept safe, setting it up | [docs/google-sign-in.md](docs/google-sign-in.md) |
| Secrets | What each costs to change, how often, and the script | [docs/secrets-rotation.md](docs/secrets-rotation.md) |
| Visitor addresses | Why Docker Desktop hides them, what the hub does about it, and the choices | [docs/visitor-addresses.md](docs/visitor-addresses.md) |

Code comments and commits cite this file's old section numbers. Up to §6 they still match; after that: §7 storage, §8 store,
§9 games platform, §13 pages and blog, §15 trust and safety, §16 notifications, §17 secrets and §18 visitor addresses are the pages
above; §10 desktop is now §8, §11 chat §9, and §14 development workflow §10.

---

## 8. Desktop shell and start menu

`DesktopLive` is a global `live_component` on every signed-in page: a taskbar, a start menu and draggable windows. It is
not a route. Its one built-in app is the File Explorer, which opens files in preview and text windows of their own.

The start menu's entries are data, `Bacon8.Desktop.Apps.sections/1`: "Explore" (the site's pages) and, signed in, "Yours" (Files,
Orders, Library, Notifications, Calendar, Profile, Security, Admin). Each opens a real part of the site, by its address or by one of the
desktop's own events. Active plugins add theirs with `nav_links/1`, `profile_tabs/1` and `desktop_apps/1`: each takes the user (nil when
signed out) and returns `%{label, path, icon}` maps, leaving out what that person may not open. An address is listed once.

---

## 9. Chat channels

The `chat_channels` plugin (`ChatChannels`; tables `chat_channels`, `channel_members`, `chat_messages`,
`chat_message_attachments`) with Phoenix Channels for real time and presence, and an optional Redis bridge between nodes. Its
README has the module reference.

**VIP channels are not built.** The design: a nullable `required_entitlement` on channels; only admins create them; users
without the entitlement don't see them in the listing query, and joining, history and the socket topic all check it on
the server. Attachments are ready for it: `/uploads/...` refuses a chat attachment to anyone who can't open its channel.

---

## 10. Development workflow

- **Elixir 1.19.** If you don't have it locally, compile in Docker without touching the
  host tree (deps and build in throwaway volumes):

  ```sh
  docker run --rm -v "$PWD:/app" -v bacon8_deps:/app/deps -v bacon8_build:/app/_build \
    -w /app -e MIX_ENV=dev elixir:1.19 \
    sh -c 'mix local.hex --force && mix local.rebar --force && mix deps.get && mix compile --warnings-as-errors'
  ```

  Warnings printed while compiling *dependencies* (e.g. Phoenix struct-update type
  warnings on 1.19) do not fail the build; only `==> bacon8` output matters.
- **Tests** need Postgres and nothing else. `runtime.exs` uses fixed
  dev/test secrets and the `*_test` databases when `MIX_ENV=test`:

  ```sh
  docker network create bacon8chk
  docker run -d --rm --name bacon8chk-pg --network bacon8chk -e POSTGRES_PASSWORD=postgres postgres:16
  docker run --rm --network bacon8chk -v "$PWD:/app" -v bacon8_deps:/app/deps -v bacon8_build:/app/_build \
    -w /app -e MIX_ENV=test -e DB_HOST=bacon8chk-pg elixir:1.19 \
    sh -c 'mix local.hex --force && mix local.rebar --force && mix deps.get && mix test'
  docker stop bacon8chk-pg && docker network rm bacon8chk
  ```

  In a cloud session, without Docker's images: Erlang 28 from conda-forge, Elixir's zip from its GitHub releases, Postgres is there. Where `repo.hex.pm` isn't allowed, every library but one is on GitHub under its version's tag
  (libcluster 3.5.0 isn't: 3.6.0 did): clone them, and in a copy of `mix.exs` name each with `path:` and `override: true`. About 15 minutes the first time, then six for the whole suite.
- **Before committing:** `mix compile --warnings-as-errors` and the test suite, in Docker as above.
  There is no CI; nothing checks a push after the fact.
  `mix lint` runs format, credo, sobelow and dialyzer.
- **Security-sensitive areas** (anything touching paths, uploads, auth, payments,
  webhooks, the games server key) get a second reviewer, human or tool, who did not write
  the change.
- **Deployment** is via the kustomize overlays in `k3s/`. `README.md` covers it; anything
  specific to one installation stays out of this repo. A plugin's settings are in its own
  `k3s/hub-env.yaml`, all of them one ConfigMap (`docs/games-platform.md`, "Files and settings"). `deploy-prod.sh` backs up both
  databases before it touches anything, and on an empty install restores both.
- **Assistant tooling (MCP).** Three MCP servers run on the development PC, and a Claude
  session linked to it (Claude Code there, or a cloud session through the desktop app) uses
  them alongside a shell. Nothing in the hub or a game depends on them.

  | Server | What it is | Used for |
  |---|---|---|
  | `unreal` | Epic's `ModelContextProtocol` editor plugin (HTTP on loopback port 8000, `.mcp.json` at the repo root) plus RaysSpaceSim's `UnrealMCPPython`, which adds `run_python` (Python inside the running editor) | Editing the Unreal project; and, because it runs on Windows, launching Windows jobs (`subprocess` on a `.cmd`: Blender headless, Docker builds and tests). Tools run on the game thread with a 60 s budget: start long jobs in a thread and poll a log. RaysSpaceSim's `RAYSSPACESIM.md` has the details. |
  | `Blender` | The Blender Lab MCP extension in the interactive Blender 5.1 | Inspecting and editing scenes live (`execute_blender_code`, object summaries, screenshots, renders, API and manual search). The asset pipeline itself still runs headless (`blender -b --factory-startup` with `art/pipeline/jobs/`), so builds are repeatable. |
  | `MCP_DOCKER` | Docker's MCP gateway: a Playwright browser, fetch and more | Rendering the headless three.js harness (Bacon World's look checks) and other pages |

  The web game is where characters and assets are developed first (fast to change and
  check); the same B8 skeleton and assets then go to Unreal, Unity or Godot. `art/pipeline` builds both the web GLBs and the engine exports.
- **Brand assets**: replace a master in `brand/` (see its README), then regenerate every
  icon, favicon, manifest and splash in a throwaway container:

  ```sh
  docker run --rm -v "$PWD:/work" -w /work python:3.12-slim \
    sh -c "pip install -q pillow && python scripts/brand/build_brand_assets.py"
  ```
