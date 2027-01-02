defmodule Bacon8Web.LandscapeApiTest do
  # /api/games/:slug/land (2027-01-02): landscape mode of the games whose ground their own servers keep.
  use Bacon8.DataCase, async: false

  import Phoenix.ConnTest
  import Bacon8.LiveHelpers

  @endpoint Bacon8Web.Endpoint
  @at "/api/games/tears_of_babylon/land"

  setup do
    for slug <- ["tears_of_babylon", "bacon_world"] do
      game = Bacon8.Games.get_game_by_slug(slug) || elem(Bacon8.Games.create_game(%{slug: slug, name: slug, is_active: true}), 1)
      if not game.is_active, do: game |> Bacon8.Games.Game.changeset(%{is_active: true}) |> Bacon8.GamesRepo.update!()
    end

    old = Application.get_env(:bacon8, :games_server_api_key)
    Application.put_env(:bacon8, :games_server_api_key, "the-key")
    on_exit(fn -> Application.put_env(:bacon8, :games_server_api_key, old) end)
    %{server: build_conn() |> Plug.Conn.put_req_header("x-api-key", "the-key"), admin: person("admin"), member: person("member")}
  end

  defp player(user) do
    {:ok, token, _} = Bacon8.Auth.Guardian.encode_and_sign(user)
    build_conn() |> Plug.Conn.put_req_header("authorization", "Bearer " <> token)
  end

  defp dab(user, extra \\ %{}) do
    n = 41
    heights = for _ <- 1..(n * n), into: <<>>, do: <<12.5::little-float-32>>

    Map.merge(%{"user_id" => user.id, "who" => "Ana", "press" => "p", "tool" => "hill", "x" => 0.0, "z" => 0.0, "r" => 30.0, "s" => 0.5,
      "grid" => %{"cell" => 2.0, "x0" => 0.0, "z0" => 0.0}, "piece" => %{"i0" => -20, "j0" => -20, "n" => n, "m" => n}, "heights" => Base.encode64(heights)}, extra)
  end

  test "a zone's server sends an admin's dab, and everybody can read what came of it", %{server: server, admin: admin, member: member} do
    assert %{"change" => %{"rev" => 1, "i0" => -20, "n" => 41, "h" => h, "p" => nil}} = json_response(post(server, @at <> "/zones/valley", dab(admin)), 200)
    <<top::little-signed-16>> = h |> Base.decode64!() |> binary_part((20 * 41 + 20) * 2, 2)
    assert top > 500
    # the ground has points below zero here: four squares
    assert <<"LAND", 1::little-32, 4::little-32, -1::little-signed-16, -1::little-signed-16, _::binary>> = response(get(player(member), @at <> "/zones/valley"), 200)
    assert <<"LAND", 1::little-32, 0::little-32>> = response(get(player(member), @at <> "/zones/valley?since=1"), 200)

    assert %{"change" => nil, "copied" => true} = json_response(post(server, @at <> "/zones/valley", dab(admin, %{"tool" => "copy"})), 200)
    assert %{"tool" => "hill", "changes" => [%{"zone" => "valley", "rev" => 2}]} = json_response(post(server, @at <> "/undo", %{"user_id" => admin.id}), 200)
    assert %{"changes" => [%{"rev" => 3}]} = json_response(post(server, @at <> "/redo", %{"user_id" => admin.id}), 200)
  end

  test "what was built there goes with the ground, and back with it", %{admin: admin} do
    place = fn x -> {:ok, v} = Bacon8.Building.place("tears_of_babylon", "valley", admin, %{"asset" => "P_Barrel", "x" => x, "y" => 12.5, "z" => 0.0}); v.id end
    {on, off} = {place.(0.0), place.(200.0)}
    y = fn id -> Bacon8.Building.get("tears_of_babylon", "valley", id).y end
    rev = Bacon8.Building.revision("tears_of_babylon", "valley")
    # (an admin whose game has no server of its own asks with the token)
    assert %{"change" => %{"rev" => 1} = c} = json_response(post(player(admin), @at <> "/zones/valley", Map.delete(dab(admin), "user_id")), 200)
    refute Map.has_key?(c, "by")
    assert y.(on) > 17.5 and y.(off) == 12.5
    assert Bacon8.Building.revision("tears_of_babylon", "valley") == rev + 1
    assert json_response(post(player(admin), @at <> "/undo", %{}), 200)
    assert_in_delta y.(on), 12.5, 0.001
  end

  test "refused: who isn't an admin, numbers that don't fit, Bacon World", %{server: server, admin: admin, member: member} do
    assert json_response(post(server, @at <> "/zones/valley", dab(member)), 403)
    assert json_response(post(player(member), @at <> "/zones/valley", dab(admin)), 403)
    assert json_response(post(server, @at <> "/zones/valley", dab(admin, %{"heights" => Base.encode64("short")})), 422)
    assert json_response(post(server, @at <> "/zones/valley", dab(admin, %{"heights" => Base.encode64(:binary.copy(<<0, 0, 192, 127>>, 41 * 41))})), 422)
    assert json_response(post(server, @at <> "/zones/valley", dab(admin, %{"tool" => "nothing"})), 422)
    assert json_response(post(server, "/api/games/bacon_world/land/zones/z1", dab(admin)), 403)
    assert json_response(get(build_conn(), @at <> "/zones/valley"), 401)
    assert json_response(get(player(member), @at <> "/tools"), 403)
    assert %{"tools" => [_ | _], "biomes" => [_ | _]} = json_response(get(player(admin), @at <> "/tools"), 200)
    assert response(get(player(member), @at <> "/zones/valley"), 200) == <<"LAND", 0::32, 0::32>>
  end
end
