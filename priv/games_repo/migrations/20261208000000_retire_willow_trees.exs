defmodule Bacon8.GamesRepo.Migrations.RetireWillowTrees do
  use Ecto.Migration

  @moduledoc """
  The willow is gone from every game (2026-12-07, the owner: "birch, blossom and enchanted next. remove willow trees"):
  `TreeWillow` left the build catalogue (`Bacon8.Building.Catalogue`) and the art build. A willow already placed in a
  zone becomes a birch where it stands (the nearest of the grown trees in shape and size), so no world loses a tree and
  no game asks for a model it no longer has. Going down changes nothing back: the rows can't tell a birch that was a
  willow from one placed as a birch.
  """

  def up do
    execute("UPDATE game_placements SET asset = 'P_TreeBirch' WHERE asset = 'P_TreeWillow'")
    execute("DELETE FROM game_asset_rules WHERE asset = 'P_TreeWillow'")
  end

  def down, do: :ok
end
