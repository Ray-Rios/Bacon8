defmodule Bacon8.Accounts.TwoFactor do
  @moduledoc """
  Two-factor sign-in: after the password, a six-digit code from an authenticator app (TOTP, RFC 6238: SHA-1, 30 s), or
  one of ten backup codes, each good once. A person turns it on in the profile's security tab.

    * The secret is stored encrypted with a key made from `SECRET_KEY_BASE`: a copy of the database alone gives no codes.
      Change that key and every authenticator stops working; the backup codes, stored only as hashes, still do.
    * A code is good once. `two_factor_last_step` holds the 30 s step of the last one used, and a step no later is refused.
    * Clocks may differ by one step either way.

  Locked out (phone and backup codes both gone): an admin turns it off under Admin > User Management, or on the server
  `bin/bacon8 rpc 'Bacon8.Accounts.TwoFactor.turn_off_for("name or email")'`.
  """

  import Bitwise
  import Ecto.Query
  alias Bacon8.Accounts.User
  alias Bacon8.Repo

  @step 30
  @salt "two factor secret"
  @backup_codes 10
  # no letter or digit that is taken for another
  @alphabet ~c"abcdefghjkmnpqrstuvwxyz23456789"

  @doc "A new secret, as authenticator apps take it (base32)."
  def new_secret, do: Base.encode32(:crypto.strong_rand_bytes(20), padding: false)

  @doc "The address an authenticator app reads out of the QR code."
  def uri(%User{} = user, secret) do
    "otpauth://totp/" <>
      URI.encode("Bacon8:" <> (user.name || user.email), &URI.char_unreserved?/1) <>
      "?" <> URI.encode_query(%{"secret" => secret, "issuer" => "Bacon8"})
  end

  @doc "The QR code of `text` as SVG."
  def qr_svg(text), do: text |> EQRCode.encode() |> EQRCode.svg(width: 200, viewbox: true, background_color: "#FFF", color: "#000")

  @doc "The code of a secret at a time (Unix seconds)."
  def code(secret, at \\ now()), do: code_of_step(secret, div(at, @step))

  @doc """
  Turns it on: `code` shows that the app has the secret. Returns the account and its backup codes, which can't be shown again.
  """
  def turn_on(%User{} = user, secret, code) do
    case step_of(secret, clean(code), user.two_factor_last_step) do
      nil ->
        {:error, :invalid_code}

      step ->
        codes = new_backup_codes()

        {:ok, user} =
          save(user, %{
            two_factor_secret: seal(secret),
            two_factor_enabled: true,
            two_factor_backup_codes: Enum.map(codes, &hash(user, &1)),
            two_factor_last_step: step
          })

        {:ok, user, codes}
    end
  end

  @doc "Ten new backup codes; the old ones stop working."
  def renew_backup_codes(%User{two_factor_enabled: true} = user) do
    codes = new_backup_codes()
    {:ok, user} = save(user, %{two_factor_backup_codes: Enum.map(codes, &hash(user, &1))})
    {:ok, user, codes}
  end

  def turn_off(%User{} = user),
    do: save(user, %{two_factor_secret: nil, two_factor_enabled: false, two_factor_backup_codes: [], two_factor_last_step: nil})

  @doc "For a person locked out, from the server's console."
  def turn_off_for(name_or_email) do
    case Bacon8.Accounts.get_user_by_email_or_username(name_or_email) do
      %User{} = user -> with {:ok, _} <- turn_off(user), do: :ok
      nil -> {:error, :no_such_account}
    end
  end

  @doc """
  Whether `code`, from the app or a backup code, is good for the account now; it is used up by this. Two sign-ins with
  the same code at the same moment: one gets in, for each code is taken in a single database update.
  """
  def use_code(%User{two_factor_enabled: true} = user, code) when is_binary(code) do
    code = clean(code)

    cond do
      code =~ ~r/\A\d{6}\z/ -> use_app_code(user, code)
      String.length(code) == 12 -> use_backup_code(user, code)
      true -> false
    end
  end

  def use_code(_user, _code), do: false

  defp use_app_code(user, code) do
    with secret when is_binary(secret) <- open(user.two_factor_secret),
         step when is_integer(step) <- step_of(secret, code, nil) do
      taken =
        from(u in User, where: u.id == ^user.id and u.two_factor_enabled and (is_nil(u.two_factor_last_step) or u.two_factor_last_step < ^step))
        |> Repo.update_all(set: [two_factor_last_step: step])

      match?({1, _}, taken)
    else
      _ -> false
    end
  end

  defp use_backup_code(user, code) do
    h = hash(user, code)

    taken =
      from(u in User, where: u.id == ^user.id and u.two_factor_enabled and ^h in u.two_factor_backup_codes)
      |> Repo.update_all(pull: [two_factor_backup_codes: h])

    match?({1, _}, taken)
  end

  # The step `code` belongs to, of the one now and its neighbours; nil when it is none of theirs.
  defp step_of(secret, code, last) do
    now = div(now(), @step)

    Enum.find([now, now - 1, now + 1], fn step ->
      (is_nil(last) or step > last) and Plug.Crypto.secure_compare(code_of_step(secret, step), code)
    end)
  end

  defp code_of_step(secret, step) do
    mac = :crypto.mac(:hmac, :sha, Base.decode32!(secret, padding: false), <<step::64>>)
    offset = :binary.last(mac) &&& 15
    <<_::binary-size(^offset), n::32, _::binary>> = mac
    (n &&& 0x7FFFFFFF) |> rem(1_000_000) |> Integer.to_string() |> String.pad_leading(6, "0")
  end

  defp now, do: System.system_time(:second)

  # People type the spaces and dashes codes are shown with.
  defp clean(code), do: code |> String.downcase() |> String.replace(~r/[\s-]/, "")

  defp new_backup_codes do
    for _ <- 1..@backup_codes do
      code = for <<byte <- :crypto.strong_rand_bytes(12)>>, into: "", do: <<Enum.at(@alphabet, rem(byte, length(@alphabet)))>>
      Regex.replace(~r/(.{4})(?=.)/, code, "\\1-")
    end
  end

  defp hash(user, code), do: Base.encode16(:crypto.hash(:sha256, user.id <> clean(code)), case: :lower)

  defp seal(secret), do: Plug.Crypto.encrypt(key(), @salt, secret)

  defp open(sealed) when is_binary(sealed) do
    case Plug.Crypto.decrypt(key(), @salt, sealed, max_age: :infinity) do
      {:ok, secret} -> secret
      _ -> nil
    end
  end

  defp open(_), do: nil

  defp key, do: Bacon8Web.Endpoint.config(:secret_key_base)

  defp save(user, attrs), do: user |> User.two_factor_changeset(attrs) |> Repo.update()
end
