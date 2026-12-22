defmodule Bacon8.Repo.Migrations.AddSessionVersionToUsers do
  use Ecto.Migration

  # What makes a sign-in revocable (Bacon8.Accounts.Sessions): every session and API token carries the number the account
  # had when it was made, and counting it up ends them all. 0 is also what a session from before this migration counts as,
  # so nobody is signed out by the deploy.
  def change do
    alter table(:users) do
      add :session_version, :integer, null: false, default: 0
    end
  end
end
