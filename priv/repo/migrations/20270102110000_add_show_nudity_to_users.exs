defmodule Bacon8.Repo.Migrations.AddShowNudityToUsers do
  use Ecto.Migration

  # "No nudity" in the games (Bacon8.Accounts.Nudity): on for everybody, old accounts too, until they turn it off themselves.
  def change do
    alter table(:users) do
      add :show_nudity, :boolean, null: false, default: false
    end
  end
end
