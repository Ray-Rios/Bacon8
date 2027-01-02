defmodule Bacon8.GamesRepo.Migrations.CreateGameGrounds do
  use Ecto.Migration

  @moduledoc """
  Whole grounds of any game's zones, kept under a name (2027-01-02, `Bacon8.Ground.Saves`; the owner: "a way to save the zone changes made in
  landscape mode so that the zone can be preserved, exported to World Creator, and reimported"): heights with everything landscape mode did
  to them, the paint and the water. In the database, so that the nightly backup has them.

  `kind`: `save` (somebody's), `auto` (kept by itself before a changed ground was replaced), `live` (the ground a zone has now, in the
  games whose zones' ground the hub keeps).
  """

  def change do
    create table(:game_grounds, primary_key: false) do
      add :id, :bigserial, primary_key: true
      add :game_slug, :string, null: false
      add :zone, :string, null: false
      add :kind, :string, null: false, default: "save"
      add :name, :string, null: false
      add :who, :string
      add :by, :uuid
      # how it was made, and which ground and revision it is a picture of
      add :made, :map, null: false, default: %{}
      add :samples, :integer, null: false
      add :size_m, :float, null: false
      add :x0, :float, null: false
      add :z0, :float, null: false
      add :lo, :float, null: false
      add :hi, :float, null: false
      add :step, :float, null: false
      add :sea, :float
      add :heights, :binary, null: false
      add :paint, :binary
      add :water, :binary
      add :preview, :binary
      timestamps(type: :utc_datetime)
    end

    create index(:game_grounds, [:game_slug, :zone, :kind, :id])
  end
end
