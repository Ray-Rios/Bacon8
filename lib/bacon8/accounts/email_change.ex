defmodule Bacon8.Accounts.EmailChange do
  @moduledoc """
  A new address for an account. It counts only once the person has typed in the code mailed to it, and their password with it:
  the code proves the mailbox, the password that it is their account and not only their unlocked computer. The old address gets a
  letter that says so.

  Until then it waits in `users.new_email`, and the account keeps the address it has, for signing in and for its mail. A waiting
  address is nobody's: two accounts may wait for the same one, and the first to type in its code has it.

    * The code is six random digits, good for an hour and five tries, a wrong password being one of them. Only a keyed hash of
      it is kept, bound to the account and the address.
    * Somebody who signs in with Google and never chose a password gets one by "Forgot password" first. That letter goes to the
      old address, which proves as much.
    * Three codes an hour for an account, and three an hour to an address, so that nobody can be pestered with our letter.

  This is the only way a person changes their address: `Bacon8.Accounts.User.profile_changeset/2` doesn't take one.
  """

  import Ecto.Query
  require Logger

  alias Bacon8.Accounts.{RateLimit, User}
  alias Bacon8.Repo

  @minutes 60
  @tries 5

  @doc """
  Mails a code to `address`. `{:ok, user}`: it waits now, in place of any other; `:same`: it is the account's own;
  `{:error, message}`: a message for the person, and nothing changed.
  """
  def start(%User{} = user, address) do
    checked = User.new_email_changeset(user, %{"email" => address})
    new = checked |> Ecto.Changeset.get_field(:email) |> to_string() |> String.downcase()

    cond do
      not checked.valid? -> {:error, first_error(checked)}
      new == String.downcase(user.email) -> :same
      taken?(new, user) -> {:error, "An account with this email address already exists."}
      too_many?(user, new) -> {:error, "Too many codes were sent in the last hour. Please try again later."}
      true -> {:ok, send_code(user, new)}
    end
  end

  @doc "Makes the waiting address the account's, if `code` is the one mailed to it and `password` the account's. `{:ok, user}` or `{:error, message}`."
  def confirm(%User{id: id}, code, password) when is_binary(code) and is_binary(password) do
    # The try is counted before the code is looked at, in one update, so guesses sent side by side can't share one.
    {counted, _} =
      from(u in User,
        where: u.id == ^id and not is_nil(u.new_email) and u.new_email_tries < @tries and u.new_email_sent_at > ago(@minutes, "minute")
      )
      |> Repo.update_all(inc: [new_email_tries: 1])

    user = Repo.get!(User, id)

    cond do
      counted == 0 -> {:error, why_not(user)}
      not right?(user, code) -> {:error, wrong(user, "That isn't the code")}
      not User.valid_password?(user, password) -> {:error, wrong(user, "That isn't your password")}
      taken?(user.new_email, user) -> {:error, taken_meanwhile()}
      true -> take(user)
    end
  end

  @doc "Forgets the waiting address."
  def cancel(%User{id: id}) do
    Repo.update_all(from(u in User, where: u.id == ^id), set: nothing_waiting())
    Repo.get!(User, id)
  end

  @doc "What an account has in these columns when no address waits."
  def nothing_waiting, do: [new_email: nil, new_email_code: nil, new_email_sent_at: nil, new_email_tries: 0]

  defp send_code(%User{id: id}, new) do
    Enum.each(limits(id, new), &RateLimit.record_password_reset_attempt/1)
    code = new_code()
    waiting = [new_email: new, new_email_code: hash(id, new, code), new_email_sent_at: now(), new_email_tries: 0]
    {1, _} = Repo.update_all(from(u in User, where: u.id == ^id), set: waiting)
    {:ok, _} = Bacon8.Email.Service.send_new_address_email(new, code)
    Repo.get!(User, id)
  end

  defp take(user) do
    # (a reset link mailed to the old address stops working with it)
    [email: user.new_email, confirmed_email: user.new_email, email_verified_at: now(), password_reset_token: nil, password_reset_sent_at: nil]
    |> Keyword.merge(nothing_waiting())
    |> then(&Ecto.Changeset.change(user, &1))
    |> Ecto.Changeset.unique_constraint(:email)
    |> Repo.update()
    |> case do
      {:ok, changed} ->
        Logger.info("Address changed and confirmed: account #{changed.id}")
        {:ok, _} = Bacon8.Email.Service.send_address_changed_email(user.email, changed.email)
        {:ok, changed}

      {:error, _changeset} ->
        {:error, taken_meanwhile()}
    end
  end

  # Addresses from before they were all kept in small letters are the same address too.
  defp taken?(address, user), do: Repo.exists?(from u in User, where: fragment("lower(?)", u.email) == ^address and u.id != ^user.id)

  # counted with password resets: three an hour for each key
  defp too_many?(user, new), do: Enum.any?(limits(user.id, new), &(RateLimit.check_password_reset_limit(&1) != :ok))
  defp limits(id, new), do: ["new_email:" <> id, "new_email_to:" <> new]

  defp new_code, do: 8 |> :crypto.strong_rand_bytes() |> :binary.decode_unsigned() |> rem(1_000_000) |> Integer.to_string() |> String.pad_leading(6, "0")

  # People type the spaces and dashes codes are shown with.
  defp right?(user, code), do: Plug.Crypto.secure_compare(hash(user.id, user.new_email, String.replace(code, ~r/[\s-]/, "")), user.new_email_code)

  # Keyed: a million codes are soon tried on a plain hash, by whoever has a copy of the database.
  defp hash(id, address, code) do
    :hmac |> :crypto.mac(:sha256, Bacon8Web.Endpoint.config(:secret_key_base), "new address:#{id}:#{address}:#{code}") |> Base.encode16(case: :lower)
  end

  defp why_not(%User{new_email: nil}), do: "No new address is waiting. Type it in again."
  defp why_not(%User{new_email_tries: n}) when n >= @tries, do: "Too many wrong codes. Send a new one."
  defp why_not(_user), do: "That code is more than an hour old. Send a new one."

  defp wrong(%User{new_email_tries: @tries}, what), do: "#{what}, and it was the last try. Send a new code."
  defp wrong(%User{new_email_tries: n}, what), do: "#{what}. Tries left: #{@tries - n}."

  defp taken_meanwhile, do: "Another account has this address now."

  defp first_error(changeset), do: changeset |> Ecto.Changeset.traverse_errors(&elem(&1, 0)) |> Map.values() |> List.flatten() |> hd()

  defp now, do: DateTime.utc_now() |> DateTime.truncate(:second)
end
