defmodule Bacon8.Repo.Migrations.AddAdultConfirmedAtToUsers do
  use Ecto.Migration

  # When someone ticked "I am 18 or older" as they made their account (Bacon8.Accounts.register_user/2). Empty on older accounts.
  def change do
    alter table(:users) do
      add_if_not_exists :adult_confirmed_at, :utc_datetime
    end
  end
end
