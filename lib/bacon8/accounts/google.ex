defmodule Bacon8.Accounts.Google do
  @moduledoc """
  Sign in with Google (docs/google-sign-in.md): the way there and back, and whose account it is.

  Off until `GOOGLE_CLIENT_ID` and `GOOGLE_CLIENT_SECRET` are set; the buttons show only then.

  A person is known by Google's own id (`google_sub`). The first time, an account that confirmed the same address is linked and
  stays what it was, password included. An account that never confirmed the address is taken over: anybody may have typed it.
  """
  import Ecto.Query, warn: false
  require Logger

  alias Bacon8.Accounts.{RateLimit, User}
  alias Bacon8.Repo

  @authorize "https://accounts.google.com/o/oauth2/v2/auth"
  @token "https://oauth2.googleapis.com/token"
  @issuers ["https://accounts.google.com", "accounts.google.com"]

  def enabled?, do: client_id() != nil and client_secret() != nil

  defp client_id, do: setting(:google_client_id)
  defp client_secret, do: setting(:google_client_secret)

  defp setting(key) do
    case Application.get_env(:bacon8, key) do
      v when is_binary(v) and v != "" -> v
      _ -> nil
    end
  end

  # ---- there and back ----

  @doc "A new sign-in: where to send the browser, and what its session keeps until it comes back."
  def start(redirect_uri) do
    [state, nonce, verifier] = for _ <- 1..3, do: Base.url_encode64(:crypto.strong_rand_bytes(32), padding: false)

    query =
      URI.encode_query(%{
        client_id: client_id(),
        redirect_uri: redirect_uri,
        response_type: "code",
        scope: "openid email profile",
        state: state,
        nonce: nonce,
        code_challenge: Base.url_encode64(:crypto.hash(:sha256, verifier), padding: false),
        code_challenge_method: "S256",
        prompt: "select_account"
      })

    {@authorize <> "?" <> query, %{"state" => state, "nonce" => nonce, "verifier" => verifier}}
  end

  @doc """
  Who came back: `%{sub, email, name, trusted}`. The token comes straight from Google over TLS in answer to our secret, so its
  signature needn't be checked (OpenID Connect Core 3.1.3.7, 6); what it says is.
  """
  def who(code, flow, redirect_uri) do
    form = %{
      code: code,
      client_id: client_id(),
      client_secret: client_secret(),
      redirect_uri: redirect_uri,
      grant_type: "authorization_code",
      code_verifier: flow["verifier"]
    }

    with {:ok, 200, body} <- post(@token, URI.encode_query(form)),
         {:ok, %{"id_token" => token}} <- Jason.decode(body),
         {:ok, claims} <- claims(token),
         :ok <- check(claims, flow["nonce"]) do
      email = String.downcase(claims["email"])
      {:ok, %{sub: claims["sub"], email: email, name: claims["given_name"] || claims["name"] || "", trusted: trusted?(email, claims["hd"])}}
    else
      {:error, reason} when is_atom(reason) ->
        {:error, reason}

      other ->
        # (never the answer itself: it can hold a token)
        Logger.warning("Google sign-in: no token (#{if match?({:ok, s, _} when is_integer(s), other), do: elem(other, 1), else: "no answer"})")
        {:error, :no_answer}
    end
  end

  defp claims(token) do
    with [_, body, _] <- String.split(token, "."),
         {:ok, json} <- Base.url_decode64(body, padding: false),
         {:ok, %{} = claims} <- Jason.decode(json) do
      {:ok, claims}
    else
      _ -> {:error, :bad_token}
    end
  end

  defp check(c, nonce) do
    cond do
      c["iss"] not in @issuers -> {:error, :bad_token}
      c["aud"] != client_id() -> {:error, :bad_token}
      not is_integer(c["exp"]) or c["exp"] < System.system_time(:second) - 60 -> {:error, :bad_token}
      not is_binary(nonce) or c["nonce"] != nonce -> {:error, :bad_token}
      not is_binary(c["sub"]) or c["sub"] == "" -> {:error, :bad_token}
      not is_binary(c["email"]) or c["email_verified"] not in [true, "true"] -> {:error, :unconfirmed}
      true -> :ok
    end
  end

  # Google speaks for an address only when it hosts it: Gmail, or a company's Workspace (`hd`). A Google account can be made on
  # any other address and outlive it.
  defp trusted?(email, hd), do: String.ends_with?(email, "@gmail.com") or (is_binary(hd) and hd != "")

  defp post(url, body) do
    case Application.get_env(:bacon8, :google_http) do
      nil ->
        request = Finch.build(:post, url, [{"content-type", "application/x-www-form-urlencoded"}], body)

        case Finch.request(request, Bacon8.Finch, receive_timeout: 10_000) do
          {:ok, %Finch.Response{status: status, body: body}} -> {:ok, status, body}
          {:error, _} = error -> error
        end

      stub ->
        stub.(url, body)
    end
  end

  # ---- whose account ----

  @doc """
  The account of who came back: `{:ok, user}` (linked already), `{:link, user}` (theirs by its address: link it once the
  sign-in is through), `:new`, or `{:error, :password_first}`: the address is an account's, but it isn't certain that both are
  one person, so they sign in with the password and link it on their profile.
  """
  def account(%{sub: sub, email: email} = who) do
    case Repo.get_by(User, google_sub: sub) do
      %User{} = user ->
        {:ok, user}

      nil ->
        case by_email(email) do
          nil -> :new
          %User{role: role, status: status} = user when role in ["banned", "BANNED"] or status == "disabled" -> {:ok, user}
          %User{email_verified_at: nil} -> :new
          %User{google_sub: nil, confirmed_email: ^email} = user when who.trusted -> {:link, user}
          _ -> {:error, :password_first}
        end
    end
  end

  defp by_email(email), do: Repo.one(from u in User, where: fragment("lower(?)", u.email) == ^email, order_by: u.inserted_at, limit: 1)

  def link(%User{} = user, %{sub: sub}) do
    user
    |> Ecto.Changeset.change(google_sub: sub, google_linked_at: now())
    |> Ecto.Changeset.unique_constraint(:google_sub)
    |> Repo.update()
    |> case do
      {:ok, user} -> {:ok, user}
      {:error, _} -> {:error, :linked_elsewhere}
    end
  end

  def unlink(%User{} = user), do: user |> Ecto.Changeset.change(google_sub: nil, google_linked_at: nil) |> Repo.update()

  @doc "A name to start from on the last page: what Google calls them, in the letters a name here can have, and free."
  def suggest_name(%{name: name, email: email}) do
    clean = fn s -> s |> String.normalize(:nfd) |> String.replace(~r/[^a-zA-Z0-9\-_.]/u, "") |> String.slice(0, 40) end
    base = Enum.find([clean.(name), email |> String.split("@") |> hd() |> clean.()], "player", &(String.length(&1) >= 2))
    if Bacon8.Accounts.username_available?(base), do: base, else: "#{base}#{Enum.random(100..9999)}"
  end

  @doc """
  Makes the account of a person Google sent for the first time. They chose a name and ticked "I am 18 or older"
  (`Bacon8.Accounts.register_user/2`). It has no password until they ask for one by mail ("Forgot your password?").
  """
  def create(who, attrs, opts \\ []) do
    ip = Keyword.get(opts, :ip_address)

    cond do
      attrs["adult"] not in [true, "true", "on", "1"] ->
        {:error, "You have to be 18 or older to make an account. Please tick the box to say that you are."}

      ip != nil and RateLimit.check_registration_limit(ip) != :ok ->
        {:error, "Too many new accounts from here. Please try again later."}

      account(who) != :new ->
        {:error, "There is an account for this address now. Please sign in again."}

      true ->
        case Repo.insert_or_update(new_account(who, attrs["name"], ip)) do
          {:ok, user} ->
            if ip, do: RateLimit.record_registration_attempt(ip)
            {:ok, user}

          {:error, changeset} ->
            {:error, changeset.errors |> Enum.map(fn {_, {message, _}} -> message end) |> List.first()}
        end
    end
  end

  defp new_account(%{email: email} = who, name, ip) do
    {user, role} =
      case by_email(email) do
        # never confirmed, so nobody's yet: whoever typed the address loses the password and what they were signed in to
        %User{} = user -> {user, user.role}
        nil -> {%User{}, if(Bacon8.Accounts.count_users() == 0, do: "admin", else: Bacon8.Settings.get_default_user_role())}
      end

    User.google_changeset(user, %{
      name: name,
      email: email,
      role: role,
      google_sub: who.sub,
      registration_ip: ip,
      session_version: (user.session_version || 0) + 1
    })
  end

  defp now, do: DateTime.utc_now() |> DateTime.truncate(:second)
end
