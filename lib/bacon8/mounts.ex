defmodule Bacon8.Mounts do
  @moduledoc """
  The mounts of every game: what there is, who owns what, which one a character rides. (The list and the ownership
  were Bacon World's until 2026-12-28; the owner: mounts belong to the account and are ridden in every game that has a
  sign-in, through its stablemaster.)

  A mount is a boss's model and rig scaled down (`model`: "dragon" is `Mobs/B8_Dragon.glb`, tinted by `colors`; "kraken"
  is `Mobs/B8_Kraken.glb`), or a farm animal's (2026-12-30: "horse", "cow", "goat", "sheep", "duck", "goose" and "peacock",
  `Mobs/B8_Horse.glb` and so on, in the saddle and bridle of `Mobs/B8_Tack_Horse.glb`). A mount with `games` is known in
  those games only (`for_game/1`): the animals are Bacon World's until Tears of Babylon's client can draw them. One that `swims` crosses deep water at `swim_speed` instead of its rider swimming. Each
  has two moves of its own (`attacks`), on the left and right attack buttons while riding: `dmg` (Bacon World's scale;
  a game with other healths multiplies it), `dly` in tenths of a second, `reach` and `arc` in metres and degrees, up to
  `targets` creatures, `root_ms` they're held. Creatures only, not players.

  One that is `unlisted` isn't shown for sale until its product is published on `/admin/bacon_store/products`
  (`BaconWorld.Mounts.stable_order/1`): its `price_cents` here is a suggestion the product starts with.

  Owning one is an entitlement of kind `kind/0` whose key is the mount's id (`"*"` for all). The kind keeps the name it
  had when only Bacon World sold them, so what was bought carries over. Admins ride every mount, to test them.

  Games read it through `GET /api/games/:game_slug/mounts` and choose through `POST .../characters/:id/mount`
  (`Bacon8Web.Api.MountsController`); Bacon World calls it directly (`BaconWorld.Mounts`). A game shows those whose
  `model` it can draw and says so of the rest.
  """

  alias Bacon8.Entitlements

  @kind "bacon_world_mount"

  # The moves (see the moduledoc). A dragon claws (left) and breathes fire in a cone (right).
  @dragon_attacks %{
    "left" => %{move: "claw", name: "Claw Swipe", dmg: 14, dly: 20, reach: 3.2, arc: 110, targets: 2},
    "right" => %{move: "fire", name: "Fire Breath", dmg: 17, dly: 45, reach: 10.0, arc: 50, targets: 6}
  }
  # The Kraken lashes with its arms (left) and drags everything round it into a maelstrom, holding
  # it there (right).
  @kraken_attacks %{
    "left" => %{move: "lash", name: "Tentacle Lash", dmg: 16, dly: 22, reach: 6.0, arc: 140, targets: 3},
    "right" => %{move: "maelstrom", name: "Maelstrom", dmg: 13, dly: 60, reach: 7.5, arc: 360, targets: 8, root_ms: 3_000}
  }

  # The farm animals strike as their monsters do (left) and have the monsters' big move (right; tools/content_animals in
  # Bacon World). Reach is from the rider, who sits over the middle: a horse's hooves are 1.5 m ahead of that. None
  # strikes as far as a drake's fire. The goose and the peacock fly, a little slower than a drake (the owner, 2027-01-01).
  @horse_attacks %{
    "left" => %{move: "hoof", name: "Hoof Strike", dmg: 13, dly: 20, reach: 3.2, arc: 90, targets: 2},
    "right" => %{move: "stampede", name: "Stampede", dmg: 15, dly: 50, reach: 7.0, arc: 70, targets: 5}
  }
  @cow_attacks %{
    "left" => %{move: "gore", name: "Gore", dmg: 14, dly: 23, reach: 3.2, arc: 80, targets: 1},
    "right" => %{move: "charge", name: "Charge", dmg: 17, dly: 55, reach: 5.5, arc: 65, targets: 4}
  }
  @goat_attacks %{
    "left" => %{move: "butt", name: "Butt", dmg: 12, dly: 19, reach: 3.0, arc: 80, targets: 1},
    "right" => %{move: "leap", name: "Leap", dmg: 19, dly: 45, reach: 5.0, arc: 60, targets: 2}
  }
  @sheep_attacks %{
    "left" => %{move: "butt", name: "Butt", dmg: 11, dly: 19, reach: 3.0, arc: 80, targets: 1},
    "right" => %{move: "headbutt", name: "Headbutt", dmg: 20, dly: 45, reach: 4.0, arc: 60, targets: 1, root_ms: 1_000}
  }
  @duck_attacks %{
    "left" => %{move: "peck", name: "Peck", dmg: 10, dly: 16, reach: 3.0, arc: 80, targets: 1},
    "right" => %{move: "quack", name: "Thunder Quack", dmg: 11, dly: 45, reach: 6.0, arc: 360, targets: 6}
  }
  @goose_attacks %{
    "left" => %{move: "peck", name: "Peck", dmg: 12, dly: 18, reach: 3.2, arc: 80, targets: 1},
    "right" => %{move: "wing_storm", name: "Wing Storm", dmg: 14, dly: 48, reach: 6.0, arc: 100, targets: 6}
  }
  @peacock_attacks %{
    "left" => %{move: "spur", name: "Spur", dmg: 14, dly: 20, reach: 3.0, arc: 90, targets: 2},
    "right" => %{move: "dazzle", name: "Dazzle", dmg: 10, dly: 60, reach: 7.5, arc: 360, targets: 8, root_ms: 2_000}
  }

  # The games whose clients draw the animals.
  @bacon_world ["bacon_world"]

  # Speeds in metres per second; colours for the client's tint of the dragon's materials.
  @mounts [
    %{
      id: "ember_drake",
      model: "dragon",
      swims: false,
      attacks: @dragon_attacks,
      name: "Ember Drake",
      summary: "A young red dragon of Baconator's brood. Flies.",
      scale: 0.38,
      ground_speed: 10.0,
      fly_speed: 17.0,
      flies: true,
      colors: %{scales: "#A8341A", belly: "#D9A55C", membrane: "#6E1C10", horn: "#2B1F19", eye: "#FFB020"},
      price_cents: 1500
    },
    %{
      id: "verdant_drake",
      model: "dragon",
      swims: false,
      attacks: @dragon_attacks,
      name: "Verdant Drake",
      summary: "A green forest dragon. Flies.",
      scale: 0.38,
      ground_speed: 10.0,
      fly_speed: 17.0,
      flies: true,
      colors: %{scales: "#3E6B2A", belly: "#C9C27A", membrane: "#2E4A1E", horn: "#3A3026", eye: "#E8F05A"},
      price_cents: 1500
    },
    %{
      id: "frost_drake",
      model: "dragon",
      swims: false,
      attacks: @dragon_attacks,
      name: "Frost Drake",
      summary: "A pale dragon from the high peaks. Flies.",
      scale: 0.38,
      ground_speed: 10.0,
      fly_speed: 18.0,
      flies: true,
      colors: %{scales: "#9FB7C9", belly: "#E9EEF2", membrane: "#5D7E96", horn: "#2C3640", eye: "#7FE3FF"},
      price_cents: 1800
    },
    %{
      id: "abyssal_kraken",
      model: "kraken",
      name: "Abyssal Kraken",
      summary: "A kraken of the Crater Lake's brood. Can't fly; swims very fast. Slow on land.",
      scale: 0.4,
      ground_speed: 4.0,
      fly_speed: 0.0,
      swim_speed: 22.0,
      flies: false,
      swims: true,
      attacks: @kraken_attacks,
      colors: %{},
      price_cents: 2500
    },
    %{
      id: "horse",
      model: "horse",
      swims: false,
      attacks: @horse_attacks,
      name: "Horse",
      summary: "A tan horse with a black mane. The fastest thing on four legs.",
      scale: 1.05,
      ground_speed: 12.5,
      fly_speed: 0.0,
      flies: false,
      unlisted: true,
      games: @bacon_world,
      colors: %{},
      price_cents: 500
    },
    %{
      id: "cow",
      model: "cow",
      swims: false,
      attacks: @cow_attacks,
      name: "Cow",
      summary: "A black and white cow with a bell. In no hurry, and hard to stop.",
      scale: 1.05,
      ground_speed: 8.5,
      fly_speed: 0.0,
      flies: false,
      unlisted: true,
      games: @bacon_world,
      colors: %{},
      price_cents: 500
    },
    %{
      id: "goat",
      model: "goat",
      swims: false,
      attacks: @goat_attacks,
      name: "Mountain Goat",
      summary: "A goat grown big enough to ride, with horns to match.",
      scale: 1.65,
      ground_speed: 9.5,
      fly_speed: 0.0,
      flies: false,
      unlisted: true,
      games: @bacon_world,
      colors: %{},
      price_cents: 500
    },
    %{
      id: "sheep",
      model: "sheep",
      swims: false,
      attacks: @sheep_attacks,
      name: "Woolly Ram",
      summary: "A ram the size of a pony. The softest seat there is.",
      scale: 1.5,
      ground_speed: 8.5,
      fly_speed: 0.0,
      flies: false,
      unlisted: true,
      games: @bacon_world,
      colors: %{},
      price_cents: 500
    },
    %{
      id: "duck",
      model: "duck",
      swims: true,
      attacks: @duck_attacks,
      name: "Giant Duck",
      summary: "A mallard you can sit on. In the water it keeps up with the Kraken.",
      scale: 1.5,
      ground_speed: 8.5,
      fly_speed: 0.0,
      swim_speed: 22.0,
      flies: false,
      unlisted: true,
      games: @bacon_world,
      colors: %{},
      price_cents: 700
    },
    %{
      id: "goose",
      model: "goose",
      swims: true,
      attacks: @goose_attacks,
      name: "Giant Goose",
      summary: "Everyone gets out of its way. Flies, and swims fast.",
      scale: 1.45,
      ground_speed: 9.5,
      fly_speed: 15.0,
      swim_speed: 12.0,
      flies: true,
      unlisted: true,
      games: @bacon_world,
      colors: %{},
      price_cents: 1000
    },
    %{
      id: "peacock",
      model: "peacock",
      swims: false,
      attacks: @peacock_attacks,
      name: "Giant Peacock",
      summary: "Its tail opens in a fan behind you and holds whatever looks at it. Flies.",
      scale: 1.0,
      ground_speed: 10.5,
      fly_speed: 15.0,
      flies: true,
      unlisted: true,
      games: @bacon_world,
      colors: %{},
      price_cents: 1200
    }
  ]

  @by_id Map.new(@mounts, &{&1.id, &1})

  @doc "The entitlement kind a mount purchase grants."
  def kind, do: @kind

  @doc "Every mount, in the stables' order."
  def all, do: @mounts

  @doc "The mounts a game (its slug) can draw."
  def for_game(slug), do: Enum.filter(@mounts, &(slug in Map.get(&1, :games, [slug])))

  def get(id) when is_binary(id), do: Map.get(@by_id, id)
  def get(_), do: nil

  @doc "The ids of the mounts a user may ride (admins: all of them)."
  def owned(nil), do: []

  def owned(user) do
    if admin?(user) do
      Enum.map(@mounts, & &1.id)
    else
      keys = user |> Entitlements.active(@kind) |> Enum.map(& &1.key)
      if "*" in keys, do: Enum.map(@mounts, & &1.id), else: Enum.filter(Enum.map(@mounts, & &1.id), &(&1 in keys))
    end
  rescue
    _ -> []
  end

  def owns?(user, id), do: is_binary(id) and not is_nil(get(id)) and id in owned(user)

  @doc "Each mount's page in the Bacon Store (`/store/p/mount-<id>`), for the stables' \"Buy\" links."
  def store_paths, do: Map.new(@mounts, &{&1.id, "/store/p/" <> store_slug(&1.id)})

  @doc "Its product's slug in the store."
  def store_slug(id), do: "mount-" <> String.replace(id, "_", "-")

  @doc "The mount a character (`settings[\"mount\"]`) chose at a stable, or nil."
  def chosen(%{settings: %{"mount" => id}}), do: if(get(id), do: id)
  def chosen(_character), do: nil

  @doc "What a game (its slug) is told of the mounts: those it can draw, the ones `user` may ride, the one `character` (or nil) chose."
  def json(user, character, slug) do
    mounts = for_game(slug)
    ids = Enum.map(mounts, & &1.id)
    chosen = chosen(character)

    %{
      mounts: Enum.map(mounts, &Map.drop(&1, [:games, :unlisted])),
      owned: Enum.filter(owned(user), &(&1 in ids)),
      chosen: if(chosen in ids, do: chosen),
      store: Map.take(store_paths(), ids)
    }
  end

  defp admin?(%{role: "admin"}), do: true
  defp admin?(%{is_admin: true}), do: true
  defp admin?(_), do: false
end
