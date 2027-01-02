defmodule Bacon8.Landscape.Stroke do
  @moduledoc """
  One dab of a landscape tool as it was done (`Bacon8.Landscape`, `game_land_strokes`). `press` is the same for every dab between the
  button going down and coming up, in every zone it touched: that is what undo takes back. `change` holds what it changed, packed.
  """
  use Ecto.Schema

  schema "game_land_strokes" do
    field :game_slug, :string
    field :zone, :string
    field :press, :string
    field :tool, :string
    field :user_id, Ecto.UUID
    field :who, :string
    field :params, :map, default: %{}
    field :change, :binary
    field :undone, :boolean, default: false
    timestamps(type: :utc_datetime, updated_at: false)
  end
end
