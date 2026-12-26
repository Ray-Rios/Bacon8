defmodule Bacon8.Accounts.TwoFactorTest do
  use Bacon8.DataCase, async: false

  import Phoenix.ConnTest
  import Phoenix.LiveViewTest
  import Bacon8.LiveHelpers

  alias Bacon8.Accounts
  alias Bacon8.Accounts.{TwoFactor, User}

  @endpoint Bacon8Web.Endpoint
  @password "Correct-Horse-9!"

  defp account(attrs \\ %{}), do: verified(Map.merge(%{password_hash: Pbkdf2.hash_pwd_salt(@password)}, attrs))

  # turned on with the code of the step before this one, so the one now is still unused
  defp with_two_factor(attrs \\ %{}) do
    secret = TwoFactor.new_secret()
    {:ok, user, codes} = TwoFactor.turn_on(account(attrs), secret, TwoFactor.code(secret, System.system_time(:second) - 30))
    {user, secret, codes}
  end

  defp login(params), do: post(build_conn(), "/api/auth/login", params)

  test "the codes are the standard's (RFC 6238, appendix B, the last six digits)" do
    secret = Base.encode32("12345678901234567890", padding: false)

    for {at, code} <- [{59, "287082"}, {1_111_111_109, "081804"}, {1_234_567_890, "005924"}, {20_000_000_000, "353130"}],
        do: assert(TwoFactor.code(secret, at) == code)
  end

  test "neither the secret nor the backup codes can be read from the database" do
    {user, secret, [first | _] = codes} = with_two_factor()
    assert length(Enum.uniq(codes)) == 10
    stored = Repo.get!(User, user.id)
    refute stored.two_factor_secret =~ secret
    refute first in stored.two_factor_backup_codes
    refute inspect(stored) =~ stored.two_factor_secret
  end

  test "it is turned on only with a code of the new secret" do
    user = account()
    assert {:error, :invalid_code} = TwoFactor.turn_on(user, TwoFactor.new_secret(), "12")
    refute Repo.get!(User, user.id).two_factor_enabled
  end

  test "an app's code is good once, and an older one not after it" do
    {user, secret, _} = with_two_factor()
    now = System.system_time(:second)
    refute TwoFactor.use_code(user, TwoFactor.code(secret, now - 300))
    code = TwoFactor.code(secret, now)
    assert TwoFactor.use_code(user, String.slice(code, 0, 3) <> " " <> String.slice(code, 3, 3))
    refute TwoFactor.use_code(user, code)
    refute TwoFactor.use_code(user, TwoFactor.code(secret, now - 30))
  end

  test "a backup code is good once, however it is typed, and new ones replace the old" do
    {user, _, [a, b | _]} = with_two_factor()
    assert TwoFactor.use_code(user, a |> String.upcase() |> String.replace("-", " "))
    refute TwoFactor.use_code(user, a)
    {:ok, user, [c | _]} = TwoFactor.renew_backup_codes(Repo.get!(User, user.id))
    refute TwoFactor.use_code(user, b)
    assert TwoFactor.use_code(user, c)
  end

  test "the password alone signs nobody in, and a wrong code is a failed sign-in" do
    {user, secret, _} = with_two_factor()
    assert {:two_factor, %User{}} = Accounts.authenticate_user_secure(user.email, @password)
    assert {:error, :invalid_credentials} = Accounts.authenticate_user_secure(user.email, "wrong")
    assert {:error, :invalid_code} = Accounts.finish_two_factor(user, "zzzz-zzzz-zzzz")
    assert {:ok, %User{}} = Accounts.finish_two_factor(user, TwoFactor.code(secret))
  end

  test "guessing is stopped by account, and a ban in between counts" do
    {user, secret, _} = with_two_factor()
    for _ <- 1..20, do: Accounts.finish_two_factor(user, "zzzz-zzzz-zzzz")
    assert {:error, message} = Accounts.finish_two_factor(user, TwoFactor.code(secret))
    assert is_binary(message)

    {user, secret, _} = with_two_factor()
    {:ok, _} = Accounts.disable_user(user)
    assert {:error, :account_disabled} = Accounts.finish_two_factor(user, TwoFactor.code(secret))
  end

  test "the API asks for the code, and gives a token only with it" do
    {user, secret, _} = with_two_factor()

    body = json_response(login(%{email: user.email, password: @password}), 401)
    assert body["error_code"] == "two_factor_required"
    refute body["token"]

    conn = login(%{email: user.email, password: @password, code: "zzzz-zzzz-zzzz"})
    assert json_response(conn, 401)["error_code"] == "two_factor_invalid"
    refute Plug.Conn.get_session(conn, :user_id)

    assert json_response(login(%{username: user.name, password: @password, code: TwoFactor.code(secret)}), 200)["token"]
  end

  test "the sign-in page asks for the code before the hand-off" do
    {user, secret, _} = with_two_factor()
    {:ok, view, _} = live(build_conn(), "/login")
    html = view |> element("#auth-form") |> render_submit(%{"user" => %{"email" => user.email, "password" => @password}})
    assert html =~ "One more step"

    assert view |> element("#two-factor-form") |> render_submit(%{"code" => "zzzz-zzzz-zzzz"}) =~ "wrong or already used"
    view |> element("#two-factor-form") |> render_submit(%{"code" => TwoFactor.code(secret)})
    {to, _} = assert_redirect(view)
    assert to =~ "/auth/login_success?user_id=#{user.id}"
  end

  test "a code sent without the password step does nothing" do
    {:ok, view, _} = live(build_conn(), "/login")
    refute render_hook(view, "two_factor", %{"code" => "123456"}) =~ "One more step"
  end

  test "the profile turns it on, renews the backup codes and turns it off, each with the password" do
    user = account()
    {:ok, view, _} = live(signed_in(user), "/profile?tab=security")

    assert view |> element("#two-factor-start") |> render_submit(%{"password" => "wrong"}) =~ "password is wrong"
    html = view |> element("#two-factor-start") |> render_submit(%{"password" => @password})
    assert html =~ "<svg"
    [_, key] = Regex.run(~r/<code[^>]*>([A-Z2-7 ]+)</, html)
    code = key |> String.replace(" ", "") |> TwoFactor.code()
    assert view |> element("#two-factor-on") |> render_submit(%{"code" => code}) =~ "Your backup codes"
    assert %User{two_factor_enabled: true, two_factor_backup_codes: old} = Repo.get!(User, user.id)

    view |> element("#two-factor-codes") |> render_submit(%{"password" => @password})
    refute Repo.get!(User, user.id).two_factor_backup_codes == old

    view |> element("#two-factor-off") |> render_submit(%{"password" => "wrong"})
    assert Repo.get!(User, user.id).two_factor_enabled
    view |> element("#two-factor-off") |> render_submit(%{"password" => @password})
    assert %User{two_factor_enabled: false, two_factor_secret: nil, two_factor_backup_codes: []} = Repo.get!(User, user.id)
  end

  test "an admin turns it off for someone locked out" do
    {user, _, _} = with_two_factor()
    {:ok, view, _} = live(signed_in(person("admin")), "/admin/user-management")
    view |> element("button[phx-click=two_factor_off][phx-value-user_id=\"#{user.id}\"]") |> render_click()
    refute Repo.get!(User, user.id).two_factor_enabled
    assert {:ok, %User{}} = Accounts.authenticate_user_secure(user.email, @password)
  end
end
