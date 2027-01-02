defmodule Bacon8.Ground.Keeper do
  @moduledoc """
  What a game's plugin does for its zones' ground (2027-01-02, `c:Bacon8.Plugin.ground_keeper/0`), so that landscape mode's window can save a
  zone and bring a save back in every game (`Bacon8Web.Api.LandscapeController`; Bacon World's window asks its own page's process).

  `zone` is the zone as the game names it for its land (`Bacon8.Landscape`): a zone with ground from the hub is `<zone>@<ground>` there, so
  that what was changed of one ground never lies on another (`zone/1`).
  """

  alias Bacon8.Ground.Save

  @doc "What was kept of a zone, newest first, and whether landscape mode changed it since."
  @callback kept(zone :: String.t()) :: {[Save.t()], boolean()}

  @doc "Keeps the zone as it is under a name. `who`: `%{id, name}`."
  @callback keep(zone :: String.t(), name :: String.t(), who :: map()) :: {:ok, Save.t()} | {:error, String.t()}

  @doc "Makes a save the zone's ground again, for everybody in it."
  @callback bring_back(zone :: String.t(), save_id :: term(), who :: map()) :: {:ok, term()} | {:error, String.t()}

  @doc "The zone itself, without which ground it has."
  def zone(name), do: name |> String.split("@") |> hd()

  @doc "For a window: `%{unsaved, saves: [%{id, name, who, at, auto}]}`, the last twelve."
  def view({saves, unsaved}) do
    %{unsaved: unsaved, saves: for(s <- Enum.take(saves, 12), do: %{id: s.id, name: s.name, who: s.who, at: Calendar.strftime(s.inserted_at, "%-d %b %Y, %H:%M"), auto: s.kind == "auto"})}
  end
end
