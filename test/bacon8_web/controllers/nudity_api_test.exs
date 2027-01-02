defmodule Bacon8Web.NudityApiTest do
  # "No nudity" for the games outside the browser: the player's own word, and only after they said that they are 18.
  use Bacon8.DataCase, async: false

  import Plug.Conn
  import Phoenix.ConnTest

  @endpoint Bacon8Web.Endpoint
  @path "/api/games/tears_of_babylon/nudity"

  defp as(user) do
    {:ok, token, _} = Bacon8.Auth.Guardian.encode_and_sign(user)
    put_req_header(build_conn(), "authorization", "Bearer " <> token)
  end

  test "off until the player turns it on, which takes being 18" do
    user = user_fixture(%{})
    assert %{"nudity" => false, "question" => "Are you 18 or older?"} = json_response(get(as(user), @path), 200)
    assert %{"success" => false, "message" => "You have to be 18" <> _} = json_response(put(as(user), @path, %{nudity: true}), 403)
    assert json_response(put(as(user), @path, %{nudity: true, adult: false}), 403)
    assert json_response(put(as(user), @path, %{nudity: "maybe"}), 422)
    assert %{"nudity" => false} = json_response(get(as(user), @path), 200)

    assert %{"nudity" => true} = json_response(put(as(user), @path, %{nudity: true, adult: true}), 200)
    # every game knows it
    assert %{"nudity" => true} = json_response(get(as(user), "/api/games/rays-space-sim/nudity"), 200)
    assert %{"nudity" => false} = json_response(put(as(user), @path, %{nudity: false}), 200)
  end

  test "nobody without a sign-in, a game server neither" do
    assert json_response(get(build_conn(), @path), 401)
    was = Application.get_env(:bacon8, :games_server_api_key)
    Application.put_env(:bacon8, :games_server_api_key, "a-server")
    on_exit(fn -> Application.put_env(:bacon8, :games_server_api_key, was) end)
    assert build_conn() |> put_req_header("x-api-key", "a-server") |> put(@path, %{nudity: true, adult: true, user_id: user_fixture(%{}).id}) |> json_response(401)
  end
end
