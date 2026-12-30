defmodule Bacon8.Repo.Migrations.AddNewEmailToUsers do
  use Ecto.Migration

  # An address typed on the profile waits here until the code mailed to it was typed in (Bacon8.Accounts.EmailChange). Only new
  # columns: every account keeps the address it has, and the version before this one runs on them as well.
  def up do
    alter table(:users) do
      add_if_not_exists :new_email, :string
      add_if_not_exists :new_email_code, :string
      add_if_not_exists :new_email_sent_at, :utc_datetime
      add_if_not_exists :new_email_tries, :integer, null: false, default: 0
    end
  end

  def down do
    alter table(:users) do
      remove_if_exists :new_email, :string
      remove_if_exists :new_email_code, :string
      remove_if_exists :new_email_sent_at, :utc_datetime
      remove_if_exists :new_email_tries, :integer
    end
  end
end
