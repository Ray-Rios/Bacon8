defmodule Bacon8.GamesRepo.Migrations.AddWaterToGameLand do
  use Ecto.Migration

  @moduledoc """
  Water where landscape mode put it (2027-01-02, `Bacon8.Landscape`): `w`, how high it stands at each of a square's 64 x 64 points, in
  steps of two centimetres from 500 m under nought (0: none), deflated like the other two.
  """

  def change do
    alter table(:game_land_tiles) do
      add :w, :binary
    end
  end
end
