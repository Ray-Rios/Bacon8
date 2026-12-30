defmodule Bacon8Web.MountsApiTest do
  # GET /api/games/:slug/mounts and POST .../characters/:id/mount (Bacon8.Mounts): one list, one ownership, every game.
  use Bacon8.DataCase, async: false

  import Phoenix.ConnTest
  import Bacon8.LiveHelpers

  alias Bacon8.{Entitlements, Games, Mounts}
  alias Bacon8.GamesRepo

  @endpoint Bacon8Web.Endpoint
  @url "/api/games/tears_of_babylon"

  setup do
    game = Games.get_game_by_slug("tears_of_babylon") || elem(Games.create_game(%{slug: "tears_of_babylon", name: "ToB", is_active: true}), 1)
    if not game.is_active, do: game |> Games.Game.changeset(%{is_active: true}) |> GamesRepo.update!()
    user = verified()
    {:ok, c} = Games.create_character(%{user_id: user.id, game_id: game.id, name: "Rider #{System.unique_integer([:positive])}", settings: %{"appearance" => %{"v" => 1}}})
    %{user: user, c: c, conn: as(user)}
  end

  defp as(user) do
    {:ok, token, _} = Bacon8.Auth.Guardian.encode_and_sign(user)
    build_conn() |> Plug.Conn.put_req_header("authorization", "Bearer " <> token)
  end

  test "the list, in order, with what a game needs to draw and to fight with; nothing owned at first", %{conn: conn, c: c} do
    body = json_response(get(conn, @url <> "/mounts?character_id=#{c.id}"), 200)
    assert Enum.map(body["mounts"], & &1["id"]) == Enum.map(Mounts.for_game("tears_of_babylon"), & &1.id)
    # the farm animals are Bacon World's alone until this game's client can draw them
    refute "horse" in Enum.map(body["mounts"], & &1["id"])
    refute Map.has_key?(body["store"], "horse")
    assert "horse" in Enum.map(Mounts.for_game("bacon_world"), & &1.id)
    drake = Enum.find(body["mounts"], &(&1["id"] == "ember_drake"))
    assert drake["model"] == "dragon" and drake["flies"] and drake["colors"]["scales"] =~ "#"
    assert %{"move" => "fire", "dmg" => _, "reach" => _, "arc" => _, "targets" => _, "dly" => _} = drake["attacks"]["right"]
    assert body["owned"] == [] and body["chosen"] == nil
    assert body["store"]["ember_drake"] == "/store/p/mount-ember-drake"
  end

  test "one bought for the account is ridden here: chosen, kept, and the look is left alone", %{conn: conn, user: user, c: c} do
    assert json_response(post(conn, @url <> "/characters/#{c.id}/mount", %{"mount" => "frost_drake"}), 403)["message"] =~ "isn't yours"
    {:ok, _} = Entitlements.grant(user, %{kind: Mounts.kind(), key: "frost_drake", source_type: "admin"})

    assert json_response(post(conn, @url <> "/characters/#{c.id}/mount", %{"mount" => "frost_drake"}), 200)["chosen"] == "frost_drake"
    body = json_response(get(conn, @url <> "/mounts?character_id=#{c.id}"), 200)
    assert body["owned"] == ["frost_drake"] and body["chosen"] == "frost_drake"
    assert %{"mount" => "frost_drake", "appearance" => %{"v" => 1}} = GamesRepo.get!(Games.GameCharacter, c.id).settings

    assert json_response(post(conn, @url <> "/characters/#{c.id}/mount", %{"mount" => "no_such"}), 403)
    # one of Bacon World's animals, bought there, can't be ridden here yet, and isn't listed as owned
    {:ok, _} = Entitlements.grant(user, %{kind: Mounts.kind(), key: "horse", source_type: "admin"})
    assert json_response(post(conn, @url <> "/characters/#{c.id}/mount", %{"mount" => "horse"}), 403)["message"] =~ "in this game"
    assert json_response(get(conn, @url <> "/mounts?character_id=#{c.id}"), 200)["owned"] == ["frost_drake"]
    assert json_response(post(conn, @url <> "/characters/#{c.id}/mount", %{}), 422)
  end

  test "not another's character; an admin rides them all", %{c: c} do
    assert json_response(get(as(verified()), @url <> "/mounts?character_id=#{c.id}"), 404)
    assert json_response(post(as(verified()), @url <> "/characters/#{c.id}/mount", %{"mount" => "ember_drake"}), 404)
    assert length(json_response(get(as(person("admin")), @url <> "/mounts"), 200)["owned"]) == length(Mounts.for_game("tears_of_babylon"))
    assert json_response(get(build_conn(), @url <> "/mounts"), 401)
  end
end
