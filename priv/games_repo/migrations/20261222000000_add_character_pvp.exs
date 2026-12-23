defmodule Bacon8.GamesRepo.Migrations.AddCharacterPvp do
  use Ecto.Migration

  @moduledoc """
  A character's PvP flag and when it last changed (`Bacon8.Games.Pvp`), as columns of their own: `stats` can be written by
  the player's own token, and a flag with a waiting time must not be. Bacon World kept its flag there; it is carried over.
  """

  def up do
    alter table(:game_characters) do
      add :pvp_flagged, :boolean, null: false, default: false
      add :pvp_changed_at, :utc_datetime
    end

    execute("UPDATE game_characters SET pvp_flagged = true WHERE stats->>'pvp_flagged' = 'true'")
    execute("UPDATE game_characters SET stats = stats - 'pvp_flagged' WHERE stats ? 'pvp_flagged'")
  end

  def down do
    execute("UPDATE game_characters SET stats = stats || '{\"pvp_flagged\": true}' WHERE pvp_flagged")

    alter table(:game_characters) do
      remove :pvp_flagged
      remove :pvp_changed_at
    end
  end
end
