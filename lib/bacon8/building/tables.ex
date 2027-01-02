defmodule Bacon8.Building.Tables do
  @moduledoc """
  Owns the building tables (2026-12-06): `:bacon8_building_hp` (each placement's live HP) and
  `:bacon8_building_rev` (each zone's revision), made when the application starts.

  `Bacon8.Building.ensure_tables/0` used to make them the first time anything asked, in whichever
  process asked: often a request's (a Tears of Babylon damage POST, a LiveView event), which exits a
  moment later and takes its tables with it. The next caller found them gone between its check and
  its read: 29 `ArgumentError`s in `Bacon8.Building.damage/5` in one evening's log, and the HP of
  everything damaged forgotten each time. This process lives as long as the application; the tables
  live with it. (`ensure_tables/0` still makes them where this isn't running: the tests.)
  """
  use GenServer

  def start_link(_opts), do: GenServer.start_link(__MODULE__, nil, name: __MODULE__)

  @impl true
  def init(nil) do
    # (started before the plugins and the endpoint, so nothing has made them yet)
    for t <- [:bacon8_building_hp, :bacon8_building_rev], :ets.whereis(t) == :undefined do
      :ets.new(t, [:named_table, :public, :set, read_concurrency: true, write_concurrency: true])
    end

    # (and what each admin copied of the land: Bacon8.Landscape)
    Bacon8.Landscape.ensure_clips()
    {:ok, nil}
  end
end
