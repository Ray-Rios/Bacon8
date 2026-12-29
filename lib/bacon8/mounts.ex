defmodule Bacon8.Mounts do
  @moduledoc """
  The mounts of every game: what there is, who owns what, which one a character rides. (The list and the ownership
  were Bacon World's until 2026-12-28; the owner: mounts belong to the account and are ridden in every game that has a
  sign-in, through its stablemaster.)

  A mount is a boss's model and rig scaled down (`model`: "dragon" is `Mobs/B8_Dragon.glb`, tinted by `colors`; "kraken"
  is `Mobs/B8_Kraken.glb`). One that `swims` crosses deep water at `swim_speed` instead of its rider swimming. Each
  has two moves of its own (`attacks`), on the left and right attack buttons while riding: `dmg` (Bacon World's scale;
  a game with other healths multiplies it), `dly` in tenths of a second, `reach` and `arc` in metres and degrees, up to
  `targets` creatures, `root_ms` they're held. Creatures only, not players.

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
    }
  ]

  @by_id Map.new(@mounts, &{&1.id, &1})

  @doc "The entitlement kind a mount purchase grants."
  def kind, do: @kind

  @doc "Every mount, in the stables' order."
  def all, do: @mounts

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

  @doc "What a game is told of the mounts: the list, the ones `user` may ride, the one `character` (or nil) chose."
  def json(user, character) do
    %{mounts: @mounts, owned: owned(user), chosen: chosen(character), store: store_paths()}
  end

  defp admin?(%{role: "admin"}), do: true
  defp admin?(%{is_admin: true}), do: true
  defp admin?(_), do: false
end
