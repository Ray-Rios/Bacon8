defmodule Bacon8.Landscape.Tile do
  @moduledoc "A square of a zone's changed ground (`Bacon8.Landscape`, `game_land_tiles`): 64 x 64 points, deflated."
  use Ecto.Schema

  @primary_key false
  schema "game_land_tiles" do
    field :game_slug, :string, primary_key: true
    field :zone, :string, primary_key: true
    field :tx, :integer, primary_key: true
    field :tz, :integer, primary_key: true
    field :rev, :integer
    field :h, :binary
    field :p, :binary
    field :w, :binary
    field :updated_by, Ecto.UUID
    timestamps(type: :utc_datetime)
  end
end
