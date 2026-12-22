defmodule Bacon8.Accounts.SessionsTest do
  # A sign-in (a browser's session, a game's token) is good while it carries the account's session number; a new password
  # or "Sign out everywhere" counts the number up.
  use Bacon8.DataCase, async: false

  import Phoenix.ConnTest
  import Phoenix.LiveViewTest
  import Bacon8.LiveHelpers

  alias Bacon8.Accounts
  alias Bacon8.Accounts.Sessions
  alias Bacon8.Auth.Guardian
  alias Bacon8Web.AuthController

  @endpoint Bacon8Web.Endpoint
  @password "Correct-Horse-9!"

  defp account do
    user = verified()
    {:ok, user} = Accounts.update_password(user, %{password: @password})
    user
  end

  # A browser signed in through the sign-in page's hand-off.
  defp browser(user, more \\ %{}) do
    get(build_conn(), "/auth/login_success", Map.merge(%{"user_id" => user.id, "handoff" => AuthController.handoff_token(user.id)}, more))
  end

  defp who(conn), do: conn |> Plug.Conn.get_session() |> Sessions.user()
  defp token_ok?(token), do: match?({:ok, _user, _claims}, Guardian.resource_from_token(token))

  test "a session from before the number existed still counts" do
    user = verified()
    assert user.session_version == 0
    assert Sessions.user(%{"user_id" => user.id}).id == user.id
    assert Sessions.user(%{}) == nil
    assert Sessions.user(%{"user_id" => Ecto.UUID.generate()}) == nil
  end

  test "sign out everywhere ends browsers and tokens, and a new sign-in works" do
    user = account()
    conn = browser(user)
    {:ok, token, _} = Guardian.encode_and_sign(user)
    assert who(conn).id == user.id
    assert token_ok?(token)

    {:ok, user} = Sessions.revoke_all(user)
    assert who(conn) == nil
    refute token_ok?(token)

    assert who(browser(user)).id == user.id
    {:ok, token, _} = Guardian.encode_and_sign(user)
    assert token_ok?(token)
  end

  test "a page's socket token ends with them" do
    user = account()
    connect = fn token -> Bacon8Web.UserSocket.connect(%{"token" => token}, %Phoenix.Socket{}, %{}) end
    token = Bacon8Web.AuthToken.generate(user)
    assert {:ok, %{assigns: %{user_id: id}}} = connect.(token)
    assert id == user.id

    {:ok, _} = Sessions.revoke_all(user)
    assert connect.(token) == :error
  end

  test "ending one account's sign-ins leaves others alone" do
    {user, other} = {account(), account()}
    conn = browser(other)
    {:ok, _} = Sessions.revoke_all(user)
    assert who(conn).id == other.id
  end

  test "a reset password ends the sign-ins made with the old one" do
    user = account()
    conn = browser(user)
    user = user |> Accounts.User.password_reset_changeset(%{password_reset_token: "a-reset-token"}) |> Bacon8.Repo.update!()
    assert {:ok, _} = Accounts.reset_password_with_token("a-reset-token", "Another-Horse-7!")
    assert who(conn) == nil
    assert Accounts.get_user(user.id).session_version == user.session_version + 1
  end

  test "changing the password on the profile page keeps this browser and ends the others" do
    user = account()
    elsewhere = browser(user)
    {:ok, view, _html} = live(recycle(browser(user)), "/profile?tab=security")

    {:error, {:redirect, %{to: to}}} =
      view
      |> element("form[phx-submit=change_password]")
      |> render_submit(%{"user" => %{"current_password" => @password, "password" => "Another-Horse-7!", "password_confirmation" => "Another-Horse-7!"}})

    here = get(build_conn(), to)
    assert redirected_to(here) == "/profile?tab=security"
    assert who(here).id == user.id
    assert who(elsewhere) == nil
  end

  test "open pages are sent to the sign-in page" do
    user = account()
    {:ok, view, _html} = live(recycle(browser(user)), "/profile")
    {:ok, _} = Sessions.revoke_all(user)
    assert_redirect(view, "/login")
  end
end
