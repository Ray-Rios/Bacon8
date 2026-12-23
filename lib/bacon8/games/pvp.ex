defmodule Bacon8.Games.Pvp do
  @moduledoc """
  A character's PvP switch, the same in every game: on or off, and then ten minutes before it can be changed again (the
  owner: "so players can't turn on and off pvp quickly"). The hub keeps both the flag and the time, so a changed game
  client, a second one, or signing out and in gets round neither.

  Players hurt each other only when both have it on; that rule is each game's to apply.
  """

  import Ecto.Query, only: [from: 2]

  alias Bacon8.Games.GameCharacter
  alias Bacon8.GamesRepo

  @wait_seconds 600

  def wait_seconds, do: @wait_seconds

  @doc "Seconds until the switch can be used again; 0 when it can be now."
  def ready_in(character, now \\ DateTime.utc_now())
  def ready_in(%{pvp_changed_at: nil}, _now), do: 0
  def ready_in(%{pvp_changed_at: at}, now), do: max(0, @wait_seconds - DateTime.diff(now, at))

  @doc """
  Turns it on or off. `{:ok, character}` (also when it already was), `{:error, {:wait, seconds}}` or
  `{:error, :not_found}`. One UPDATE decides, so two requests at once can't both win.
  """
  def set(%GameCharacter{id: id}, on?) when is_boolean(on?) do
    now = DateTime.truncate(DateTime.utc_now(), :second)
    since = DateTime.add(now, -@wait_seconds)

    from(c in GameCharacter,
      where: c.id == ^id and c.pvp_flagged != ^on? and (is_nil(c.pvp_changed_at) or c.pvp_changed_at <= ^since)
    )
    |> GamesRepo.update_all(set: [pvp_flagged: on?, pvp_changed_at: now])

    case GamesRepo.get(GameCharacter, id) do
      nil -> {:error, :not_found}
      %{pvp_flagged: ^on?} = c -> {:ok, c}
      c -> {:error, {:wait, max(1, ready_in(c, now))}}
    end
  end

  @doc "What a game is told of it."
  def json(%GameCharacter{} = c), do: %{on: c.pvp_flagged, ready_in: ready_in(c)}

  @doc ~S'"9:05": a waiting time for a player to read.'
  def clock(seconds), do: "#{div(seconds, 60)}:#{seconds |> rem(60) |> Integer.to_string() |> String.pad_leading(2, "0")}"
end
