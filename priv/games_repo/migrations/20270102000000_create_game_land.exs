defmodule Bacon8.GamesRepo.Migrations.CreateGameLand do
  use Ecto.Migration

  @moduledoc """
  Changes to the ground of a game's zone, kept apart from the ground itself (2027-01-02, `Bacon8.Landscape`):

    * `game_land_tiles` - what the ground is now against how the zone was made, a square of 64 x 64 points a row: `h` the
      difference in centimetres, `p` the paint (both deflated, nil when there is none), `rev` the zone's revision when the
      square last changed, so that a game asks only for what is newer than what it has.
    * `game_land_strokes` - what was done, by whom, and what it changed, for undo and redo.
  """

  def change do
    create table(:game_land_tiles, primary_key: false) do
      add :game_slug, :string, null: false, primary_key: true
      add :zone, :string, null: false, primary_key: true
      add :tx, :integer, null: false, primary_key: true
      add :tz, :integer, null: false, primary_key: true
      add :rev, :integer, null: false
      add :h, :binary
      add :p, :binary
      add :updated_by, :uuid
      timestamps(type: :utc_datetime)
    end

    create index(:game_land_tiles, [:game_slug, :zone, :rev])

    create table(:game_land_strokes, primary_key: false) do
      # (counted, not a uuid: undo goes by the order)
      add :id, :bigserial, primary_key: true
      add :game_slug, :string, null: false
      add :zone, :string, null: false
      add :press, :string, null: false
      add :tool, :string, null: false
      add :user_id, :uuid
      add :who, :string
      add :params, :map, null: false, default: %{}
      add :change, :binary, null: false
      add :undone, :boolean, null: false, default: false
      timestamps(type: :utc_datetime, updated_at: false)
    end

    create index(:game_land_strokes, [:game_slug, :user_id, :id])
    create index(:game_land_strokes, [:game_slug, :zone, :id])
    create index(:game_land_strokes, [:press])
  end
end
