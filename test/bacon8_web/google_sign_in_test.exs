defmodule Bacon8Web.GoogleSignInTest do
  # The whole way: off to Google, back with its answer (made up here), and whose account it is.
  use Bacon8.DataCase, async: false

  import Phoenix.ConnTest
  import Plug.Conn, only: [get_session: 2]
  import Phoenix.LiveViewTest
  import Bacon8.LiveHelpers

  alias Bacon8.Accounts
  alias Bacon8.Accounts.{Google, TwoFactor, User}
  alias Bacon8.Repo

  @endpoint Bacon8Web.Endpoint
  @password "a-Long-password-1"

  setup do
    Application.put_env(:bacon8, :google_client_id, "our-id")
    Application.put_env(:bacon8, :google_client_secret, "our-secret")

    on_exit(fn ->
      for k <- [:google_client_id, :google_client_secret, :google_http], do: Application.delete_env(:bacon8, k)
    end)
  end

  defp account(attrs) do
    n = System.unique_integer([:positive])
    email = "someone#{n}@gmail.com"
    verified(Map.merge(%{email: email, confirmed_email: email, password_hash: Pbkdf2.hash_pwd_salt(@password)}, Map.new(attrs)))
  end

  # Goes to Google with `conn` and comes back as `email`; `more` changes what Google's token says.
  defp google(conn, email, more \\ %{}, path \\ "/auth/google") do
    away = get(conn, path)
    url = URI.parse(redirected_to(away))
    asked = URI.decode_query(url.query)
    assert url.host == "accounts.google.com" and asked["code_challenge_method"] == "S256" and asked["redirect_uri"] =~ "/auth/google/callback"

    claims =
      Map.merge(
        %{"iss" => "https://accounts.google.com", "aud" => "our-id", "sub" => "sub-of-" <> email, "email" => email, "email_verified" => true,
          "given_name" => "Jürgen O'Neil", "nonce" => asked["nonce"], "exp" => System.system_time(:second) + 600},
        more
      )

    Application.put_env(:bacon8, :google_http, fn "https://oauth2.googleapis.com/token", body ->
      sent = URI.decode_query(body)
      assert sent["client_secret"] == "our-secret" and sent["code"] == "a-code"
      assert Base.url_encode64(:crypto.hash(:sha256, sent["code_verifier"]), padding: false) == asked["code_challenge"]
      token = Enum.map_join([%{"alg" => "RS256"}, claims, %{}], ".", &Base.url_encode64(Jason.encode!(&1), padding: false))
      {:ok, 200, Jason.encode!(%{"id_token" => token})}
    end)

    away |> recycle() |> get("/auth/google/callback", %{"code" => "a-code", "state" => asked["state"]})
  end

  defp flash(conn), do: Phoenix.Flash.get(conn.assigns.flash, :error)

  # follows the hand-off: whom the browser is signed in as
  defp signed_in_as(conn, path) do
    assert path =~ "/auth/login_success?"
    conn |> recycle() |> get(path) |> get_session(:user_id)
  end

  test "without the two keys there is no button, and the address leads nowhere" do
    assert {:ok, _, html} = live(build_conn(), "/login")
    assert html =~ "Sign in with Google"

    Application.delete_env(:bacon8, :google_client_secret)
    assert {:ok, _, html} = live(build_conn(), "/login")
    refute html =~ "Sign in with Google"
    assert redirected_to(get(build_conn(), "/auth/google")) == "/login"
  end

  test "an account that confirmed the address is linked, and stays what it was" do
    user = account(role: "editor")
    conn = google(build_conn(), user.email)
    assert signed_in_as(conn, redirected_to(conn)) == user.id

    now = Repo.get!(User, user.id)
    assert now.google_sub == "sub-of-" <> user.email and now.role == "editor" and now.name == user.name
    assert {:ok, _} = Accounts.authenticate_user_secure(user.email, @password)

    # by Google's id from then on, whatever the address
    conn = google(build_conn(), "another@gmail.com", %{"sub" => now.google_sub})
    assert signed_in_as(conn, redirected_to(conn)) == user.id
  end

  test "an address typed on a profile and never confirmed doesn't give the account away" do
    user = account(confirmed_email: "older@example.com")
    conn = google(build_conn(), user.email)
    assert redirected_to(conn) == "/login" and flash(conn) =~ "Sign in with its password"
    assert Repo.get!(User, user.id).google_sub == nil
  end

  test "an address Google doesn't host needs the password first; a company's Workspace is Google's" do
    user = account(email: "me@company#{System.unique_integer([:positive])}.com")
    Repo.update!(Ecto.Changeset.change(user, confirmed_email: user.email))
    assert flash(google(build_conn(), user.email)) =~ "Sign in with its password"
    conn = google(build_conn(), user.email, %{"hd" => "company.com"})
    assert signed_in_as(conn, redirected_to(conn)) == user.id
  end

  test "somebody new chooses a name and says they are 18 or older" do
    account(%{})   # (the very first account of a site is its admin)
    email = "new#{System.unique_integer([:positive])}@gmail.com"
    conn = google(build_conn(), email)
    assert redirected_to(conn) == "/auth/google/finish" and Accounts.get_user_by_email(email) == nil

    {:ok, view, html} = live(recycle(conn), "/auth/google/finish")
    assert html =~ email and html =~ "JurgenONeil"
    assert view |> form("#google-new", user: %{name: "newcomer"}) |> render_submit() =~ "18 or older to make an account"
    assert view |> form("#google-new", user: %{name: "no spaces here", adult: true}) |> render_submit() =~ "Name can only contain"
    assert Accounts.get_user_by_email(email) == nil

    name = "newcomer#{System.unique_integer([:positive])}"
    {:error, {:redirect, %{to: to}}} = view |> form("#google-new", user: %{name: name, adult: true}) |> render_submit()
    user = Accounts.get_user_by_email(email)
    assert %{name: ^name, status: "active", google_sub: "sub-of-" <> _, email_verified_at: %DateTime{}, adult_confirmed_at: %DateTime{}} = user
    refute user.is_admin
    assert signed_in_as(conn, to) == user.id
    assert {:error, :invalid_credentials} = Accounts.authenticate_user_secure(email, "anything-At-all-1")
  end

  test "an account that never confirmed the address is taken over: its password and sign-ins go" do
    squatter = account(email_verified_at: nil, confirmed_email: nil, status: "pending", name: "squatter#{System.unique_integer([:positive])}")
    conn = google(build_conn(), squatter.email)
    {:ok, view, _} = live(recycle(conn), "/auth/google/finish")
    {:error, {:redirect, %{to: to}}} = view |> form("#google-new", user: %{name: "rightful#{squatter.id |> String.slice(0, 6)}", adult: true}) |> render_submit()
    assert signed_in_as(conn, to) == squatter.id

    now = Repo.get!(User, squatter.id)
    assert now.session_version == squatter.session_version + 1 and now.name =~ "rightful"
    refute Accounts.check_password(now, @password)
  end

  test "two-factor is asked for with Google too, and the account is linked only after it" do
    user = account(%{})
    secret = TwoFactor.new_secret()
    {:ok, user, _codes} = TwoFactor.turn_on(user, secret, TwoFactor.code(secret))
    conn = google(build_conn(), user.email)
    assert redirected_to(conn) == "/auth/google/finish"
    {:ok, view, html} = live(recycle(conn), "/auth/google/finish")
    assert html =~ "authenticator app"
    assert view |> form("#google-code", code: "000000") |> render_submit() =~ "wrong or already used"
    # (the form for a new account can't be sent in its place)
    render_hook(view, "create", %{"user" => %{"name" => "sneaky", "adult" => "true"}})
    assert Repo.get!(User, user.id).google_sub == nil

    {:error, {:redirect, %{to: to}}} =
      view |> form("#google-code", code: TwoFactor.code(secret, System.system_time(:second) + 30)) |> render_submit()

    assert signed_in_as(conn, to) == user.id
    assert Repo.get!(User, user.id).google_sub
  end

  test "banned and disabled accounts stay out" do
    for attrs <- [[role: "banned"], [status: "disabled"], [status: "disabled", email_verified_at: nil]] do
      user = account(attrs)
      conn = google(build_conn(), user.email)
      assert redirected_to(conn) == "/login" and flash(conn) =~ "can't sign in"
    end
  end

  test "an answer that isn't ours, isn't fresh, or isn't for this browser is refused" do
    user = account(%{})

    for wrong <- [%{"aud" => "another-site"}, %{"iss" => "https://evil.example"}, %{"nonce" => "x"}, %{"exp" => 1_000}, %{"email_verified" => false}] do
      conn = google(build_conn(), user.email, wrong)
      assert redirected_to(conn) == "/login" and is_binary(flash(conn))
    end

    for params <- [%{"code" => "a-code", "state" => "guess"}, %{"code" => "a-code"}, %{"error" => "access_denied"}] do
      conn = build_conn() |> get("/auth/google") |> recycle() |> get("/auth/google/callback", params)
      assert redirected_to(conn) == "/login"
    end

    assert redirected_to(get(build_conn(), "/auth/google/callback", %{"code" => "a-code", "state" => "x"})) == "/login"
    assert Repo.get!(User, user.id).google_sub == nil
  end

  test "linked and unlinked on the profile, with the password" do
    user = account(email: "mine@elsewhere#{System.unique_integer([:positive])}.org")
    {:ok, view, _} = live(signed_in(user), "/profile?tab=security")
    assert view |> form("#google-link", password: "wrong") |> render_submit() =~ "isn&#39;t your password"
    {:error, {:redirect, %{to: to}}} = view |> form("#google-link", password: @password) |> render_submit()

    conn = google(signed_in(user), "other-address@gmail.com", %{}, to)
    assert redirected_to(conn) == "/profile?tab=security"
    assert Repo.get!(User, user.id).google_sub == "sub-of-other-address@gmail.com"

    # a link made for one account does nothing in another's browser
    stranger = account(%{})
    assert redirected_to(get(signed_in(stranger), to)) == "/profile?tab=security"

    # and one Google account can't be linked to two
    conn = google(signed_in(stranger), "other-address@gmail.com", %{}, Bacon8Web.GoogleController.link_path(stranger))
    assert flash(conn) =~ "belongs to another account"

    {:ok, view, html} = live(signed_in(Repo.get!(User, user.id)), "/profile?tab=security")
    assert html =~ "Unlink Google"
    assert view |> form("#google-link", password: @password) |> render_submit() =~ "Link Google"
    assert Repo.get!(User, user.id).google_sub == nil
  end

  test "a name Google gives that has no letters we allow still makes a start" do
    assert Google.suggest_name(%{name: "愛", email: "x@gmail.com"}) =~ "player"
  end
end
