defmodule Bacon8Web.Api.LandscapeController do
  @moduledoc """
  The land of a game's zones, changed while the game runs (2027-01-02; `Bacon8.Landscape`). `/api/games/:game_slug/land/...`

    * `GET  tools` - the tools, the kinds of ground, the biomes and the brush's sizes, for landscape mode's window; 403 for anybody else.
    * `GET  zones/:zone` - what was changed there, as `Landscape.pack/3` has it (`?since=` a revision: only what is newer). For players and
      game servers alike: the ground is the same for everybody.
    * `POST zones/:zone` - one dab. What the player did (`tool`, `x`, `z`, `x2`, `z2`, `r`, `s`, `level`, `kind`, `biome`, `a`, `press`, `who`), and the
      piece of ground round it: `grid` (`cell`, `x0`, `z0`), `piece` (`i0`, `j0`, `n`, `m`) and `heights`, base64 of `n` x `m` little-endian
      32-bit floats: metres, as the ground is now. Answers `change` (`zone`, `rev`, `i0`, `j0`, `n`, `m`, `h`, `p` and `w`, base64:
      `Landscape.commit/5`), or `change: null` when nothing changed (`copied: true` for Copy).
    * `POST undo`, `POST redo` - the player's own last press: `tool` and `changes`.
    * `GET  zones/:zone/saves` - the zone's saves (`saves`: `id`, `name`, `who`, `at`, `auto`) and whether it was changed since (`unsaved`); in
      the games whose plugin keeps their ground (`Bacon8.Ground.Keeper`).
    * `POST zones/:zone/saves` `name` - keeps the zone as it is. `POST zones/:zone/saves/:id/restore` - that is the zone's ground again. Both answer
      as the list does. A few seconds.

  A game server asks with its key and the `user_id` it acts for, who must be an admin; a game without a server of its own asks as the admin
  who plays it. What was built there goes up or down with the ground (`Bacon8.Building.settle/3`). Bacon World's land is changed in game, not here.
  """
  use Bacon8Web, :controller

  alias Bacon8.{Accounts, Building, Games, Landscape}
  alias Bacon8.Ground.Keeper

  plug Bacon8Web.Plugs.GamesApiKeyOrAuth

  def tools(conn, %{"game_slug" => slug} = params) do
    with {:ok, _} <- game(slug), {:ok, user} <- admin(conn, params) do
      json(conn, Map.put(Landscape.payload_for(user, slug), :success, true))
    else
      e -> refuse(conn, e)
    end
  end

  def show(conn, %{"game_slug" => slug, "zone" => zone} = params) do
    case game(slug) do
      {:ok, _} -> conn |> put_resp_content_type("application/octet-stream", nil) |> send_resp(200, Landscape.pack(slug, zone, int(params["since"])))
      e -> refuse(conn, e)
    end
  end

  def stroke(conn, %{"game_slug" => slug, "zone" => zone} = params) do
    with {:ok, _} <- game(slug),
         :ok <- in_game(slug),
         {:ok, user} <- admin(conn, params),
         {:ok, grid, rect, heights} <- piece(params),
         {:ok, done} <- Landscape.stroke(slug, zone, user, params, %{grid: grid, rect: rect, read: fn _, _, _, _ -> heights end}) do
      case done do
        :copied -> json(conn, %{success: true, change: nil, copied: true})
        :nothing -> json(conn, %{success: true, change: nil})
        change ->
          Building.settle(slug, Keeper.zone(zone), change)
          json(conn, %{success: true, change: out(change)})
      end
    else
      e -> refuse(conn, e)
    end
  end

  def saves(conn, %{"zone" => zone} = params), do: kept(conn, params, fn _, _ -> {:ok, zone} end)
  def save(conn, %{"zone" => zone} = params), do: kept(conn, params, & &1.keep(zone, to_string(params["name"]), &2))
  def restore(conn, %{"zone" => zone, "id" => id} = params), do: kept(conn, params, & &1.bring_back(zone, id, &2))

  defp kept(conn, %{"game_slug" => slug, "zone" => zone} = params, fun) do
    with {:ok, _} <- game(slug),
         {:ok, user} <- admin(conn, params),
         keeper when keeper != nil <- Bacon8.Plugins.ground_keeper(slug) || {:error, 422, "This game's ground can't be kept yet."},
         {:ok, _} <- fun.(keeper, %{id: user.id, name: params["who"] || user.name, first: {params["x0"], params["z0"]}}) do
      json(conn, zone |> keeper.kept() |> Keeper.view() |> Map.put(:success, true))
    else
      e -> refuse(conn, e)
    end
  end

  def undo(conn, params), do: back(conn, params, &Landscape.undo/2)
  def redo(conn, params), do: back(conn, params, &Landscape.redo/2)

  defp back(conn, %{"game_slug" => slug} = params, fun) do
    with {:ok, _} <- game(slug), :ok <- in_game(slug), {:ok, user} <- admin(conn, params), {:ok, done} <- fun.(slug, user) do
      for c <- done.changes, do: Building.settle(slug, Keeper.zone(c.zone), c)
      json(conn, %{success: true, tool: done.tool, changes: Enum.map(done.changes, &out/1)})
    else
      e -> refuse(conn, e)
    end
  end

  # ---------------------------------------------------------------- what came, what goes

  defp out(c), do: c |> Map.take([:zone, :rev, :i0, :j0, :n, :m]) |> Map.merge(%{h: Base.encode64(c.h), p: c.p && Base.encode64(c.p), w: c.w && Base.encode64(c.w)})

  defp piece(%{"grid" => %{"cell" => cell, "x0" => x0, "z0" => z0}, "piece" => %{"i0" => i0, "j0" => j0, "n" => n, "m" => m}, "heights" => b64})
       when is_number(cell) and cell > 0 and is_number(x0) and is_number(z0) and is_binary(b64) do
    with true <- Enum.all?([i0, j0, n, m], &is_integer/1) and n > 1 and m > 1 and n * m <= Landscape.max_points() and max(abs(i0), abs(j0)) < 100_000,
         {:ok, bin} <- Base.decode64(b64),
         true <- byte_size(bin) == n * m * 4,
         # (a float that isn't a number doesn't match, and is left out)
         list = for(<<v::little-float-32 <- bin>>, do: v),
         true <- length(list) == n * m do
      {:ok, %{cell: cell * 1.0, x0: x0 * 1.0, z0: z0 * 1.0}, {i0, j0, n, m}, List.to_tuple(list)}
    else
      _ -> {:error, 422, "The piece of ground doesn't fit its own numbers."}
    end
  end

  defp piece(_), do: {:error, 422, "A dab needs the ground round it: grid, piece and heights."}

  defp int(v) do
    case Integer.parse(to_string(v || "0")) do
      {n, _} -> max(0, min(n, 2_000_000_000))
      :error -> 0
    end
  end

  defp in_game("bacon_world"), do: {:error, 403, "Bacon World's land is changed in game."}
  defp in_game(_), do: :ok

  defp game(slug) do
    case Games.get_game_by_slug(slug) do
      %{is_active: true} = g -> {:ok, g}
      _ -> {:error, 404, "Unknown game: #{slug}"}
    end
  end

  defp admin(conn, params) do
    user =
      case conn.assigns[:games_auth_mode] do
        :player_token -> Guardian.Plug.current_resource(conn)
        :server_api_key -> with {:ok, id} <- Ecto.UUID.cast(params["user_id"]), do: Accounts.get_user(id)
        _ -> nil
      end

    if is_map(user) and Landscape.allowed?(user), do: {:ok, user}, else: {:error, 403, "Only admins change the land."}
  end

  defp refuse(conn, {:error, status, message}), do: conn |> put_status(status) |> json(%{success: false, message: message})
  defp refuse(conn, {:error, message}), do: conn |> put_status(422) |> json(%{success: false, message: message})
end
