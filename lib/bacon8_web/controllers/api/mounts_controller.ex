defmodule Bacon8Web.Api.MountsController do
  @moduledoc """
  The mounts (`Bacon8.Mounts`) for the games outside the browser. `/api/games/:game_slug`

    * `GET /mounts` (`character_id` optional) - `{mounts, owned, chosen, store}`: the mounts this game can
      draw (`Mounts.for_game/1`) in the stables' order, the ids
      the player may ride, the one that character chose (or null) and each one's page in the Bacon Store.
    * `POST /characters/:id/mount` `{mount}` - that character rides this one from now on: `{chosen}`. 403 for one that isn't
      the player's.

  Authorized as the player (bearer token) or as a game server (`X-API-Key`, with `user_id`).
  """

  use Bacon8Web, :controller
  alias Bacon8.{Games, Mounts}

  plug Bacon8Web.Plugs.GamesApiKeyOrAuth

  def index(conn, %{"game_slug" => slug} = params) do
    with {:ok, game} <- fetch_game(slug),
         {:ok, user} <- resolve_user(conn, params),
         {:ok, character} <- character(game, user, params["character_id"]) do
      json(conn, Map.put(Mounts.json(user, character, slug), :success, true))
    else
      {:error, status, message} -> error_response(conn, status, message)
    end
  end

  def choose(conn, %{"game_slug" => slug, "id" => id, "mount" => mount} = params) do
    with {:ok, game} <- fetch_game(slug),
         {:ok, user} <- resolve_user(conn, params),
         {:ok, %{} = character} <- character(game, user, id),
         true <- Mounts.owns?(user, mount) || {:error, 403, "That mount isn't yours."},
         true <- mount in Enum.map(Mounts.for_game(slug), & &1.id) || {:error, 403, "That mount can't be ridden in this game yet."},
         {:ok, _} <- Games.update_character(character, %{"settings" => Map.put(character.settings || %{}, "mount", mount)}) do
      json(conn, %{success: true, chosen: mount})
    else
      {:error, status, message} -> error_response(conn, status, message)
      {:error, _changeset} -> error_response(conn, 422, "That couldn't be saved.")
    end
  end

  def choose(conn, _params), do: error_response(conn, 422, "mount is required")

  # the player's own, or none asked for
  defp character(_game, _user, none) when none in [nil, ""], do: {:ok, nil}

  defp character(game, user, id) do
    with {:ok, uuid} <- Ecto.UUID.cast(id),
         %{} = c <- Games.get_owned_character(game.id, user.id, uuid) do
      {:ok, c}
    else
      _ -> {:error, 404, "Character not found"}
    end
  end

  defp fetch_game(slug) do
    case Games.get_game_by_slug(slug) do
      nil -> {:error, 404, "Unknown game: #{slug}"}
      game -> if game.is_active, do: {:ok, game}, else: {:error, 403, "Game is not active"}
    end
  end

  defp resolve_user(conn, params) do
    case conn.assigns[:games_auth_mode] do
      :player_token ->
        {:ok, Guardian.Plug.current_resource(conn)}

      :server_api_key ->
        with id when is_binary(id) <- params["user_id"] || {:error, 400, "user_id is required when authenticating via server API key"},
             {:ok, uuid} <- Ecto.UUID.cast(id) |> then(&if(&1 == :error, do: {:error, 400, "user_id isn't an id"}, else: &1)),
             %{} = u <- Bacon8.Accounts.get_user(uuid) || {:error, 404, "Unknown user"} do
          {:ok, u}
        end

      _ ->
        {:error, 401, "Not signed in"}
    end
  end

  defp error_response(conn, status, message) do
    conn |> put_status(status) |> json(%{success: false, message: message})
  end
end
