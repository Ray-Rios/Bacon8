# Bacon World sounds

All effects are CC0 (public domain) recordings. Most cuts come from the GodotFall project's
assets/audio (https://github.com/bonesvt/GodotFall), which trims and levels the original packs;
the female voice is taken straight from its pack, and the grass steps are mixed here from the
original takes (Fantozzi's grass/sand steps over a soft heel thump from Kenney's Impact Sounds).
build_audio.py converts them to MP3 with small gain changes. CC0 needs no credit, but here are
the people who recorded them.

`node_on_*`, `node_off_*` (the skill tree) and `dodge_*` (the side-step) are nobody's recordings: designed from oscillators and
noise by `art/pipeline/scripts/audio/build_tree_sounds.py` (2026-12-28); RaysSpaceSim and Tears of Babylon have the same takes.

| Pack | By | Used for |
|---|---|---|
| [female rpg voice starter pack](https://opengameart.org/content/female-rpg-voice-starter-pack) | cicifyre | voice_f_* |
| [15 vocal male strain/hurt/pain/jump sounds](https://opengameart.org/content/15-vocal-male-strainhurtpainjump-sounds) | qubodup | voice_m_hurt_* |
| [Male Grunt/Yelling sounds](https://opengameart.org/content/male-gruntyelling-sounds) | HaelDB | voice_m_jump_*, voice_m_attack_* |
| [grunts of male death and pain](https://opengameart.org/content/grunts-male-death-and-pain) | thebardofblasphemy | voice_m_death_* |
| [Fantasy Weapons and Apparel SFX Library](https://opengameart.org/content/fantasy-weapons-and-apparel-sfx-library) | Vehicle | land_*, draw |
| [Fantozzi's Footsteps (Grass/Sand & Stone)](https://opengameart.org/content/fantozzis-footsteps-grasssand-stone) | Fantozzi (submitted by qubodup) | step_grass_*, step_stone_* |
| [Impact Sounds](https://kenney.nl/assets/impact-sounds) | Kenney | the heel under step_grass_*, land_2 |
| [42 Snow and Gravel Footsteps](https://opengameart.org/content/42-snow-and-gravel-footsteps) | qubodup | step_gravel_* |
| [Swish - bamboo stick weapon swhoshes](https://opengameart.org/content/swish-bamboo-stick-weapon-swhoshes) | qubodup | swing_1 |
| [Swishes Sound Pack](https://opengameart.org/content/swishes-sound-pack) | artisticdude | swing_2, swing_3 |
| [100 CC0 metal and wood SFX](https://opengameart.org/content/100-cc0-metal-and-wood-sfx) | rubberduck | hit_bone_1 |
| [37 hits/punches](https://opengameart.org/content/37-hitspunches) | qubodup | hit_flesh_*, hit_bone_1 |
| [75 CC0 breaking / falling / hit sfx](https://opengameart.org/content/75-cc0-breaking-falling-hit-sfx) | rubberduck | hit_bone_2, bone_collapse |
| [40 wet towel club/pound/hit/attack sounds](https://opengameart.org/content/40-wet-towel-clubpoundhitattack-sounds) | qubodup | hit_bone_3 |
| [Deep Bone Crack/Break SFX](https://opengameart.org/content/deep-bone-crackbreak-sfx) | Zane Little Music | bone_break |
| [Footsteps Leather, Cloth, Armor](https://opengameart.org/content/footsteps-leather-cloth-armor) | HaelDB | loot, equip, bag_open |
| [RPG Audio](https://kenney.nl/assets/rpg-audio) | Kenney | coins |
| [Bell dings/chimes](https://opengameart.org/content/bell-dingschimes) | pwl | level_up, respawn |
| [16 button clicks](https://opengameart.org/content/16-button-clicks) | qubodup | click |
| [AMB Outside 1](https://opengameart.org/content/amb-outside-1) | Kresiek The Furry | amb_day |
| [Park ambiences](https://opengameart.org/content/park-ambiences) | thimras | amb_birds |
| [Mild Wind Background Noise](https://opengameart.org/content/mild-wind-background-noise) | Bashar3A | amb_wind |
| [Fire Crackling](https://opengameart.org/content/fire-crackling) | AntumDeluge | amb_campfire |

The first pass's generated music bed (`music_ambient.mp3`) was retired on 2026-10-25 for the tracks below.

## 2026-10-25: the second sound pass (build_audio_v2.py)

All of it is CC0 (public domain): recordings and music from OpenGameArt.org (each page's
licence checked as CC0 when it was fetched, 2026-10-25) and kenney.nl, cut, layered, filtered,
levelled and looped by `library/pipeline/scripts/build_audio_v2.py`. Lasers, the photon torpedo,
spell charges and shimmers, bells, wing beats, drones and the beds' tones are synthesised there
from scratch. CC0 needs no credit; these are the people who made the sources.

### Effects and beds

| Pack | By |
|---|---|
| [100 CC0 SFX #2](https://opengameart.org/content/100-cc0-sfx-2) | rubberduck |
| [20 Rustles of dry leaves](https://opengameart.org/content/20-rustles-dry-leaves) | qubodup |
| [20 Sword Sound Effects (Attacks and Clashes)](https://opengameart.org/content/20-sword-sound-effects-attacks-and-clashes) | StarNinjas |
| [50 CC0 Sci-Fi SFX](https://opengameart.org/content/50-cc0-sci-fi-sfx) | rubberduck |
| [50 Free SciFi SoundFX - 192kHz, 64-bit 24,576kbps WAV](https://opengameart.org/content/50-free-scifi-soundfx-192khz-64-bit-24576kbps-wav) | blacklodgegames |
| [80 CC0 creature SFX](https://opengameart.org/content/80-cc0-creature-sfx) | rubberduck |
| [80 CC0 creture SFX #2](https://opengameart.org/content/80-cc0-creture-sfx-2) | rubberduck |
| [80 CC0 RPG SFX](https://opengameart.org/content/80-cc0-rpg-sfx) | rubberduck |
| [Ambient Bird Sounds](https://opengameart.org/content/ambient-bird-sounds) | isaiah658 |
| [Big scary troll sounds](https://opengameart.org/content/big-scary-troll-sounds) | Darsycho |
| [Catching fire](https://opengameart.org/content/catching-fire) | themightyglider |
| [Dripping water loop](https://opengameart.org/content/dripping-water-loop) | qubodup |
| [Energy Drain](https://opengameart.org/content/energy-drain) | qubodup |
| [Fantasy Sound Effects (Tinysized SFX)](https://opengameart.org/content/fantasy-sound-effects-tinysized-sfx) | Vehicle |
| [Flare ignition](https://opengameart.org/content/flare-ignition) | qubodup |
| [Freeze Spell](https://opengameart.org/content/freeze-spell-0) | artisticdude |
| [Ghost breath](https://opengameart.org/content/ghost-breath) | qubodup |
| [Ice spells](https://opengameart.org/content/ice-spells) | bart |
| [Jump Landing Sound](https://opengameart.org/content/jump-landing-sound) | qubodup |
| [Loopable Dungeon Ambience](https://opengameart.org/content/loopable-dungeon-ambience) | JaggedStone |
| [Magic Spell SFX](https://opengameart.org/content/magic-spell-sfx) | JaggedStone |
| [Muffled Distant Explosion](https://opengameart.org/content/muffled-distant-explosion) | NenadSimic |
| [RPG Sound Pack](https://opengameart.org/content/rpg-sound-pack) | artisticdude |
| [Space Ship Shield Sounds](https://opengameart.org/content/space-ship-shield-sounds) | bart |
| [Space Sound Effects](https://opengameart.org/content/space-sound-effects) | messersm |
| [Space Winds](https://opengameart.org/content/space-winds) | aquinn |
| [Teleport Spell](https://opengameart.org/content/teleport-spell) | Ogrebane |
| [Warp Engine Engage Sound](https://opengameart.org/content/warp-engine-engage-sound) | bart |
| [Wind, hit, time morph](https://opengameart.org/content/wind-hit-time-morph) | qubodup |
| [wind1](https://opengameart.org/content/wind1) | Luke.RUSTLTD |
| [Sci-Fi Sounds](https://kenney.nl/assets/sci-fi-sounds) | Kenney |
| [Interface Sounds](https://kenney.nl/assets/interface-sounds) | Kenney |
| [UI Audio](https://kenney.nl/assets/ui-audio) | Kenney |
| [Impact Sounds](https://kenney.nl/assets/impact-sounds) | Kenney |
| [RPG Audio](https://kenney.nl/assets/rpg-audio) | Kenney |

### Music (`music/<mood>_<n>.mp3`)

| File | Track | By |
|---|---|---|
| day_1 | [Town Theme RPG](https://opengameart.org/content/town-theme-rpg) | cynicmusic |
| day_2 | [A New Town (RPG Theme)](https://opengameart.org/content/a-new-town-rpg-theme) | cynicmusic |
| day_3 | [Another August](https://opengameart.org/content/another-august) | cynicmusic |
| day_4 | [Sirens in Darkness](https://opengameart.org/content/sirens-in-darkness) | cynicmusic |
| day_5 | [The Field Of Dreams](https://opengameart.org/content/the-field-of-dreams) | pauliuw |
| day_6 | [Icy Realm - (Seven and Eight)](https://opengameart.org/content/icy-realm-seven-and-eight) | cynicmusic |
| day_7 | [Medieval: The Bard's Tale](https://opengameart.org/content/medieval-the-bards-tale) | RandomMind |
| night_1 | [Fantasy: Rising Moon](https://opengameart.org/content/fantasy-rising-moon) | RandomMind |
| night_2 | [November Snow](https://opengameart.org/content/november-snow) | cynicmusic |
| night_3 | [Crystal Cave (song18)](https://opengameart.org/content/crystal-cave-song18) | cynicmusic |
| lair_1 | [Dungeon Ambience](https://opengameart.org/content/dungeon-ambience) | yd |
| lair_2 | [Forgoten tomb ambience](https://opengameart.org/content/forgoten-tomb-ambience) | kindland |
| lair_3 | [Dark Forest Theme](https://opengameart.org/content/dark-forest-theme) | cynicmusic |
| boss_1 | [Battle Theme A](https://opengameart.org/content/battle-theme-a) | cynicmusic |
| menu_1 | [Medieval: The Old Tower Inn](https://opengameart.org/content/medieval-the-old-tower-inn) | RandomMind |

## 2026-11-02: no more nature noises; much more music

The owner: "remove all ambient sounds ... they ALL are terrible. Just give me a more diverse set of ambient
background music, no more nature noises." Deleted: the whole `ambient/` folder (the procedural rain, wind,
water, fire and wildlife set of 2026-10-31), the nature beds `amb_day`, `amb_birds`, `amb_wind`,
`amb_campfire`, `amb_lair`, `amb_high` and the details `sw_bird_*`, `sw_leaves_*`, `sw_gust_*`, `sw_drip_*`
(the rows above for them are history). The music now plays nearly back to back.

Added below: 55 more tracks (day 8-27, night 4-23, lair 4-13, boss 2-6), all from OpenGameArt.org, each page's licences checked on 2026-11-02 to include
CC0 (some pages offer CC0 alongside CC-BY/OGA-BY; we take them as CC0). Levelled to -21 LUFS, 80 kbit/s
stereo, at most 5 minutes; short loops repeated to 2.5-4 minutes (`tmp/b8work/music/`: plan.json,
convert.sh, loop.sh, shrink.sh).

| File | Page | By |
|---|---|---|
| day_8 | [mythica](https://opengameart.org/content/mythica) | congusbongus |
| day_9 | [medieval-minstrel-dance](https://opengameart.org/content/medieval-minstrel-dance) | RandomMind |
| day_10 | [lost-in-the-meadows](https://opengameart.org/content/lost-in-the-meadows) | HaelDB |
| day_11 | [meadow-thoughts](https://opengameart.org/content/meadow-thoughts) | Écrivain |
| day_12 | [jrpg-piano](https://opengameart.org/content/jrpg-piano) | Joth |
| day_13 | [medieval-exploration](https://opengameart.org/content/medieval-exploration) | RandomMind |
| day_14 | [beautiful-forest-orchestra](https://opengameart.org/content/beautiful-forest-orchestra) | nene |
| day_15 | [ancient-fairytale](https://opengameart.org/content/ancient-fairytale) | obscure music |
| day_16 | [grasslands-theme](https://opengameart.org/content/grasslands-theme) | DST |
| day_17 | [green-hills](https://opengameart.org/content/green-hills) | Igor Gundarev |
| day_18 | [mirror-lake](https://opengameart.org/content/mirror-lake) | Joth |
| day_19 | [feel-good-island](https://opengameart.org/content/feel-good-island) | HaelDB |
| day_20 | [medieval-market-day](https://opengameart.org/content/medieval-market-day) | RandomMind |
| day_21 | [desert-theme](https://opengameart.org/content/desert-theme) | yd |
| day_22 | [chill-lofi-inspired](https://opengameart.org/content/chill-lofi-inspired) | omfgdude |
| day_23 | [bossa-nova](https://opengameart.org/content/bossa-nova) | Joth |
| day_24 | [egyptian-meditation-music](https://opengameart.org/content/egyptian-meditation-music) | HaelDB |
| day_25 | [apple-cider](https://opengameart.org/content/apple-cider) | Zane Little Music |
| day_26 | [spaghetti-western](https://opengameart.org/content/spaghetti-western) | Spring Spring |
| day_27 | [a-sailors-chant](https://opengameart.org/content/a-sailors-chant) | Thimras |
| night_4 | [mysterious-ambience-song21](https://opengameart.org/content/mysterious-ambience-song21) | cynicmusic |
| night_5 | [snowfall](https://opengameart.org/content/snowfall) | Kistol |
| night_6 | [moon-chime](https://opengameart.org/content/moon-chime) | obscure music |
| night_7 | [dream-ambience](https://opengameart.org/content/dream-ambience) | TokyoGeisha |
| night_8 | [dream-2-ambience](https://opengameart.org/content/dream-2-ambience) | TokyoGeisha |
| night_9 | [contemplation-0](https://opengameart.org/content/contemplation-0) | Joth |
| night_10 | [lonelyhood](https://opengameart.org/content/lonelyhood) | yd |
| night_11 | [cold-silence](https://opengameart.org/content/cold-silence) | Eponasoft |
| night_12 | [calm-piano-1-vaporware](https://opengameart.org/content/calm-piano-1-vaporware) | cynicmusic |
| night_13 | [calm-ambient-1-synthwave-4k](https://opengameart.org/content/calm-ambient-1-synthwave-4k) | cynicmusic |
| night_14 | [calm-ambient-3-lifewave-2k](https://opengameart.org/content/calm-ambient-3-lifewave-2k) | cynicmusic |
| night_15 | [ambient-relaxing-loop](https://opengameart.org/content/ambient-relaxing-loop) | isaiah658 |
| night_16 | [mystical-enigmatic-background-music](https://opengameart.org/content/mystical-enigmatic-background-music) | CleytonKauffman |
| night_17 | [haunting-piano](https://opengameart.org/content/haunting-piano) | Emma_MA |
| night_18 | [tragic-ambient-main-menu](https://opengameart.org/content/tragic-ambient-main-menu) | HaelDB |
| night_19 | [shrine](https://opengameart.org/content/shrine) | yd |
| night_20 | [underwater-theme](https://opengameart.org/content/underwater-theme) | CleytonKauffman |
| night_21 | [emptycity-background-music](https://opengameart.org/content/emptycity-background-music) | yd |
| night_22 | [happy-lullaby-song17](https://opengameart.org/content/happy-lullaby-song17) | cynicmusic |
| night_23 | [fantasy-lament-for-a-warriors-soul](https://opengameart.org/content/fantasy-lament-for-a-warriors-soul) | RandomMind |
| lair_4 | [creepy-forest-f](https://opengameart.org/content/creepy-forest-f) | HaelDB |
| lair_5 | [cave-theme](https://opengameart.org/content/cave-theme) | HaelDB |
| lair_6 | [dark-shrine-loop](https://opengameart.org/content/dark-shrine-loop) | qubodup |
| lair_7 | [evil-temple-ambiance-loop](https://opengameart.org/content/evil-temple-ambiance-loop) | HaelDB |
| lair_8 | [dark-cavern-ambient](https://opengameart.org/content/dark-cavern-ambient) | Paul Wortmann |
| lair_9 | [menace](https://opengameart.org/content/menace) | yd |
| lair_10 | [spooky-dungeon](https://opengameart.org/content/spooky-dungeon) | You're Perfect Studio |
| lair_11 | [the-9th-circle](https://opengameart.org/content/the-9th-circle) | Joth |
| lair_12 | [horror-atmosphere](https://opengameart.org/content/horror-atmosphere) | SubspaceAudio |
| lair_13 | [where-was-i](https://opengameart.org/content/where-was-i) | yd |
| boss_2 | [great-boss](https://opengameart.org/content/great-boss) | Spring Spring |
| boss_3 | [prepare-your-swords](https://opengameart.org/content/prepare-your-swords) | bojidar-bg |
| boss_4 | [boss-battle-theme](https://opengameart.org/content/boss-battle-theme) | CleytonKauffman |
| boss_5 | [boss-battle-music](https://opengameart.org/content/boss-battle-music) | SubspaceAudio |
| boss_6 | [determined-pursuit-epic-orchestra-loop](https://opengameart.org/content/determined-pursuit-epic-orchestra-loop) | Emma_MA |

## 2026-11-03: 30 new ambient music tracks

Added 30 tracks to broaden exploration, night, lair, and boss encounters. The tracks are loaded lazy on demand (`preload="metadata"`) and streamed progressively without browser cache bloat.

| File | Original Title | Category |
|---|---|---|
| day_28 | Silverleaf Sanctuary Harp | Day |
| day_29 | Candlelight at Oakhaven Lute | Day |
| day_30 | Vespers of the Old Abbey | Day |
| day_31 | Minstrel's Evening Ballad | Day |
| day_32 | Reflection on Mirror Lake | Day |
| day_33 | Cobblestone Morning Prelude | Day |
| day_34 | Slumber of the Elder Trees | Day |
| day_35 | Warm Mead and Hearthstone | Day |
| day_36 | Woodland Brook and Celtic Harp | Day |
| day_37 | Mossy Stream Wandering Lute | Day |
| night_24 | Warm Rain on Ancient Stones | Night |
| night_25 | Pine Valley Breeze and Lyre | Night |
| night_26 | Crackling Campfire Night Lute | Night |
| night_27 | Cascade Pool Sanctuary Harp | Night |
| night_28 | Coastal Cliffs Ocean Surf Lute | Night |
| night_29 | Distant Thunder Over the Moor | Night |
| lair_14 | High Road to Valgarda | Lair |
| lair_15 | Sails of the Western Isles | Lair |
| lair_16 | Banners of the Free March | Lair |
| lair_17 | Catacombs of the First Kings | Lair |
| lair_18 | Spice Caravan of the Dunes | Lair |
| lair_19 | Ridge of the Sky Watch | Lair |
| lair_20 | Tournament at Highgarden | Lair |
| boss_7 | Clash of Broadswords Skirmish | Boss |
| boss_8 | Wolves of the Black Briar | Boss |
| boss_9 | Battering Rams at the Gate | Boss |
| boss_10 | Whirlwind of Steel Duel | Boss |
| boss_11 | Maw of the Cinder Drake | Boss |
| boss_12 | Oathbreaker Titan (5/4 Boss) | Boss |
| boss_13 | Twilight of the Immortals | Boss |

## 2026-12-29: the farm animals (`art/pipeline/scripts/audio/build_animal_sounds.py`)

`horse_*`, `cow_*`, `goat_*`, `sheep_*`, `duck_*`, `goose_*`, `peacock_*`: real animals, every recording CC0 (read on its own page). The cow's and one sheep's
are the clips [ESC-50](https://github.com/karolpiczak/ESC-50) took from the recordings named here.

| Recording | By | Used for |
|---|---|---|
| [Renill de cavall / Horse Neigh](https://freesound.org/s/826753/) | Salsero_classic | horse_* |
| [Horse_Whinny.wav](https://freesound.org/s/149024/) | foxen10 | horse_* |
| [G38-15-Perfect Horse Whinny.wav](https://freesound.org/s/437110/) | craigsmith | horse_* |
| [G38-16-Four Horse Snorts.wav](https://freesound.org/s/437111/) | craigsmith | horse_* |
| [Horse_neighing.wav](https://freesound.org/s/510903/) | Lydmakeren | horse_* |
| [Cow mooing in south of France (Limousin)](https://freesound.org/s/163727/) | felix.blume | cow_* |
| [Distressed Mother Cow and Calves.wav](https://freesound.org/s/194899/) | lolamadeus | cow_* |
| [ANMLFarm_Kuh-Bulle-Agressiv 19](https://freesound.org/s/610801/) | JakobGille | cow_* |
| [Goat bleating](https://freesound.org/s/842964/) | papimre | goat_* |
| [Nigerian Dwarf Buck Goat](https://freesound.org/s/677220/) | satoristudios3 | goat_* |
| [goat.mp3](https://freesound.org/s/683259/), [goat2.mp3](https://freesound.org/s/691476/) | saha213131 | goat_* |
| [Ewe Shetland Sheep Baa](https://freesound.org/s/692900/) | satoristudios3 | sheep_* |
| [Ewe baa](https://freesound.org/s/677221/) | satoristudios3 | sheep_* |
| [Sheep bleat.wav](https://freesound.org/s/414342/) | mikewest | sheep_* |
| [Sheep_in_field.aiff](https://freesound.org/s/200329/) | zwier | sheep_* |
| [Mallard Duck Quack Flying Away.wav](https://freesound.org/s/456770/) | WavJunction.com | duck_* |
| [quack](https://freesound.org/s/791152/) | Mari0411 | duck_* |
| [Waterfowl - Various](https://freesound.org/s/843475/) | TheKingOfGeeks360 | duck_* |
| [Waterfowl - White Chinese Goose; Hiss](https://freesound.org/s/844558/) | TheKingOfGeeks360 | goose_* |
| [Goose 1.wav](https://freesound.org/s/474945/) | sarena6487528 | goose_* |
| [Geese Honking](https://freesound.org/s/554039/) | Navadaux | goose_* |
| [goose honk](https://freesound.org/s/805297/) | jahjahjahjah | goose_* |
| [Goose Hiss Short.aiff](https://freesound.org/s/581157/) | ChunaawChika09 | goose_* |
| [Bird, Peacock Call](https://freesound.org/s/688203/) | Kinoton | peacock_* |
| [Peacock July 2022.mp3](https://freesound.org/s/646948/) | Lexana.uk | peacock_* |
| [S29-22 Peacock calls.wav](https://freesound.org/s/675965/) | craigsmith | peacock_* |
| [Peacock call](https://freesound.org/s/810711/) | richwise | peacock_* |
| [Peacock scream](https://opengameart.org/content/peacock-scream) | popthebubbles4 (submitted by qubodup) | peacock_* |
| [36 Bar Chimes Sweep Ascend Long Ring Out 01](https://freesound.org/s/874687/) | loganzsound | gold_* (the golden ram's shimmer) |
| [Five Bar Chimes Samples.wav](https://freesound.org/s/495327/) | tosha73 | gold_* |
| [MAGShim_Atonal Crystal Chime Transition.Short x20_EM](https://freesound.org/s/773403/) | newlocknew | gold_* |
