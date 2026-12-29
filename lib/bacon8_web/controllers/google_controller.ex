defmodule Bacon8Web.GoogleController do
  @moduledoc "Sign in with Google: off to Google, and back (Bacon8.Accounts.Google, docs/google-sign-in.md)."
  use Bacon8Web, :controller

  alias Bacon8.Accounts
  alias Bacon8.Accounts.{Google, Sessions}

  @link_salt "google link"
  @pending_salt "google pending"

  @doc "A link for the profile page, good for five minutes, once the person has given their password there."
  def link_path(user), do: "/auth/google?" <> URI.encode_query(link: Phoenix.Token.sign(Bacon8Web.Endpoint, @link_salt, user.id))

  @doc "What the last page (Bacon8Web.GoogleLive) has to know, from the browser's session; nil when it is too old."
  def pending(%{"google_pending" => token}) when is_binary(token) do
    case Phoenix.Token.decrypt(Bacon8Web.Endpoint, @pending_salt, token, max_age: 900) do
      {:ok, pending} -> pending
      _ -> nil
    end
  end

  def pending(_session), do: nil

  def start(conn, params) do
    me = Sessions.user(get_session(conn))

    link =
      case Phoenix.Token.verify(Bacon8Web.Endpoint, @link_salt, params["link"] || "", max_age: 300) do
        {:ok, id} when me != nil and id == me.id -> id
        _ -> nil
      end

    cond do
      not Google.enabled?() -> refuse(conn, "Signing in with Google isn't set up here.")
      me != nil and link == nil -> redirect(conn, to: "/profile?tab=security")
      true -> go(conn, link)
    end
  end

  defp go(conn, link) do
    {url, flow} = Google.start(return_address())
    conn |> put_session(:google_flow, Map.put(flow, "link", link)) |> redirect(external: url)
  end

  # what Google's console has to list as an authorised redirect address, letter for letter
  defp return_address, do: Bacon8Web.Endpoint.url() <> "/auth/google/callback"

  def callback(conn, params) do
    flow = get_session(conn, :google_flow)
    conn = delete_session(conn, :google_flow)

    with %{"state" => state} <- flow,
         true <- is_binary(params["state"]) and Plug.Crypto.secure_compare(params["state"], state),
         code when is_binary(code) <- params["code"],
         {:ok, who} <- Google.who(code, flow, return_address()) do
      if flow["link"], do: link(conn, flow["link"], who), else: sign_in(conn, who)
    else
      {:error, :unconfirmed} -> refuse(conn, "Google hasn't confirmed the address of that account.")
      _ -> refuse(conn, if(params["error"] == "access_denied", do: "You stopped at Google. Nothing was changed.", else: "That didn't work. Please try again."))
    end
  end

  defp link(conn, id, who) do
    with %{id: ^id} = me <- Sessions.user(get_session(conn)),
         {:ok, _} <- Google.link(me, who) do
      conn |> put_flash(:info, "Google is linked. You can sign in with it from now on.") |> redirect(to: "/profile?tab=security")
    else
      {:error, :linked_elsewhere} ->
        conn |> put_flash(:error, "That Google account belongs to another account here.") |> redirect(to: "/profile?tab=security")

      _ ->
        refuse(conn, "Please sign in again.")
    end
  end

  defp sign_in(conn, who) do
    ip = Bacon8.Accounts.RateLimit.get_client_ip(conn)
    opts = [ip_address: ip, user_agent: conn |> get_req_header("user-agent") |> List.first() || "Unknown"]

    with {:ok, :allowed} <- Bacon8.Security.check_login_security(Bacon8.Security.throttle_key(ip, who.email), nil, ip) do
      case Google.account(who) do
        :new -> finish_later(conn, %{who: who, user_id: nil})
        {:error, :password_first} -> refuse(conn, "There is an account with this address. Sign in with its password, then link Google on your profile, under Security.")
        {found, user} -> known(conn, user, found == :link, who, opts)
      end
    else
      _ -> refuse(conn, "Access denied. Please try again later.")
    end
  end

  defp known(conn, user, link?, who, opts) do
    case Accounts.sign_in_vouched(user, opts) do
      {:ok, user} ->
        user = if link?, do: linked(user, who), else: user
        redirect(conn, to: Bacon8Web.AuthController.handoff_path(user))

      # two-factor is asked for whichever way they came, and an account is linked only after it
      {:two_factor, user} ->
        finish_later(conn, %{who: who, user_id: user.id, link: link?})

      {:error, :account_locked} ->
        refuse(conn, "This account is locked for a while, after too many wrong passwords.")

      {:error, _} ->
        refuse(conn, "You can't sign in to this account now.")
    end
  end

  defp linked(user, who) do
    case Google.link(user, who) do
      {:ok, user} -> user
      _ -> user
    end
  end

  defp finish_later(conn, pending) do
    conn
    |> put_session(:google_pending, Phoenix.Token.encrypt(Bacon8Web.Endpoint, @pending_salt, pending))
    |> redirect(to: "/auth/google/finish")
  end

  defp refuse(conn, message), do: conn |> put_flash(:error, message) |> redirect(to: "/login")
end
