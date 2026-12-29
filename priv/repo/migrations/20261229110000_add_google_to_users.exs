defmodule Bacon8.Repo.Migrations.AddGoogleToUsers do
  use Ecto.Migration

  # Sign in with Google (Bacon8.Accounts.Google, docs/google-sign-in.md). `google_sub` is Google's own id for the person, which
  # never changes, as an address can. `confirmed_email` is the address the account last confirmed by mail: the profile page lets
  # a person type another one without confirming it, and only a confirmed one may tie an account to a Google sign-in by itself.
  def up do
    alter table(:users) do
      add_if_not_exists :google_sub, :string
      add_if_not_exists :google_linked_at, :utc_datetime
      add_if_not_exists :confirmed_email, :string
    end

    create_if_not_exists unique_index(:users, [:google_sub])
    execute "UPDATE users SET confirmed_email = lower(email) WHERE email_verified_at IS NOT NULL AND confirmed_email IS NULL"
  end

  def down do
    drop_if_exists unique_index(:users, [:google_sub])

    alter table(:users) do
      remove_if_exists :google_sub, :string
      remove_if_exists :google_linked_at, :utc_datetime
      remove_if_exists :confirmed_email, :string
    end
  end
end
