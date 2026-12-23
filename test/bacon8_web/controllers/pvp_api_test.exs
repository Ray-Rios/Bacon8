defmodule Bacon8Web.PvpApiTest do
  # POST /api/games/:slug/characters/:id/pvp (Bacon8.Games.Pvp): the switch every game shares, and its ten minutes.
  use Bacon8.DataCase, async: false

  import Phoenix.ConnTest
  import Bacon8.LiveHelpers

  alias Bacon8.Games
  alias Bacon8.Games.{GameCharacter, Pvp}
  alias Bacon8.GamesRepo

  @endpoint Bacon8Web.Endpoint

  setup do
    game = Games.get_game_by_slug("tears_of_babylon") || elem(Games.create_game(%{slug: "tears_of_babylon", name: "ToB", is_active: true}), 1)
    if not game.is_active, do: game |> Games.Game.changeset(%{is_active: true}) |> GamesRepo.update!()
    user = verified()
    {:ok, token, _} = Bacon8.Auth.Guardian.encode_and_sign(user)
    {:ok, c} = Games.create_character(%{user_id: user.id, game_id: game.id, name: "Pvp #{System.unique_integer([:positive])}"})
    %{user: user, c: c, conn: build_conn() |> Plug.Conn.put_req_header("authorization", "Bearer " <> token), url: "/api/games/tears_of_babylon/characters/#{c.id}"}
  end

  defp earlier(c, seconds) do
    at = DateTime.utc_now() |> DateTime.add(-seconds) |> DateTime.truncate(:second)
    GamesRepo.get!(GameCharacter, c.id) |> Ecto.Changeset.change(pvp_changed_at: at) |> GamesRepo.update!()
  end

  test "on, then ten minutes before off", %{conn: conn, c: c, url: url} do
    assert %{"character" => %{"pvp" => %{"on" => false, "ready_in" => 0}}} = json_response(get(conn, url), 200)
    assert %{"pvp" => %{"on" => true, "ready_in" => wait}} = json_response(post(conn, url <> "/pvp", %{"on" => true}), 200)
    assert wait in 595..600

    assert %{"success" => false, "pvp" => %{"on" => true, "ready_in" => left}, "message" => message} =
             json_response(post(conn, url <> "/pvp", %{"on" => false}), 409)

    assert left in 590..600
    assert message =~ "9:5" or message =~ "10:00"

    # asking for what it already is changes nothing, the clock included
    earlier(c, 100)
    assert %{"pvp" => %{"on" => true, "ready_in" => same}} = json_response(post(conn, url <> "/pvp", %{"on" => true}), 200)
    assert same in 495..500

    earlier(c, 599)
    assert json_response(post(conn, url <> "/pvp", %{"on" => false}), 409)
    earlier(c, 600)
    assert %{"pvp" => %{"on" => false}} = json_response(post(conn, url <> "/pvp", %{"on" => false}), 200)
  end

  test "a player can't write the flag or its time another way, nor another's", %{conn: conn, c: c, url: url} do
    assert json_response(post(conn, url <> "/pvp", %{"on" => true}), 200)

    body = %{"pvp_flagged" => false, "pvp_changed_at" => nil, "stats" => %{"pvp_flagged" => false, "pvp_changed_at" => nil}}
    assert %{"character" => %{"pvp" => %{"on" => true, "ready_in" => left}}} = json_response(put(conn, url, body), 200)
    assert left > 590

    {:ok, token, _} = Bacon8.Auth.Guardian.encode_and_sign(verified())
    other = build_conn() |> Plug.Conn.put_req_header("authorization", "Bearer " <> token)
    assert json_response(post(other, url <> "/pvp", %{"on" => false}), 404)
    assert json_response(post(conn, url <> "/pvp", %{"on" => "yes"}), 422)
    assert %{pvp_flagged: true} = GamesRepo.get!(GameCharacter, c.id)
  end

  test "two requests at once: one change", %{c: c} do
    earlier(c, 5000)
    assert {:ok, %{pvp_flagged: true, pvp_changed_at: at}} = Pvp.set(c, true)
    assert {:ok, %{pvp_changed_at: ^at}} = Pvp.set(c, true)
    assert {:error, {:wait, _}} = Pvp.set(c, false)
    assert Pvp.clock(545) == "9:05"
  end
end
