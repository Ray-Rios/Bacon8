defmodule Bacon8.Repo.Migrations.AddTwoFactorLastStepToUsers do
  use Ecto.Migration

  # The 30 s step of the last authenticator code used: a code is good once (Bacon8.Accounts.TwoFactor).
  def change do
    alter table(:users) do
      add_if_not_exists :two_factor_last_step, :bigint
    end
  end
end
