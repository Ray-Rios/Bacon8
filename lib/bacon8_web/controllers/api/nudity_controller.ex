defmodule Bacon8Web.Api.NudityController do
  @moduledoc """
  "No nudity" (`Bacon8.Accounts.Nudity`) for the games outside the browser. `/api/games/:game_slug`

    * `GET /nudity` - `{nudity, question}`: whether the player has asked to see it (false until they do), and what to ask first.
    * `PUT /nudity` `{nudity: true, adult: true}` - turns it on; without `adult` 403. `{nudity: false}` turns it off.

  As the player only (bearer token): a game server has no say in it.
  """

  use Bacon8Web, :controller

  alias Bacon8.Accounts.{Nudity, User}

  plug :player

  def show(conn, _params), do: answer(conn, conn.assigns.player)

  def update(conn, %{"nudity" => true} = params), do: done(conn, Nudity.show(conn.assigns.player, params["adult"]))
  def update(conn, %{"nudity" => false}), do: done(conn, Nudity.hide(conn.assigns.player))
  def update(conn, _params), do: refuse(conn, 422, "nudity has to be true or false")

  defp done(conn, {:ok, user}), do: answer(conn, user)
  defp done(conn, {:error, :age}), do: refuse(conn, 403, "You have to be 18 or older for that.")
  defp done(conn, {:error, _}), do: refuse(conn, 422, "That couldn't be saved.")

  defp answer(conn, user), do: json(conn, %{success: true, nudity: Nudity.shown?(user), question: Nudity.question()})
  defp refuse(conn, status, message), do: conn |> put_status(status) |> json(%{success: false, message: message})

  defp player(conn, _opts) do
    case Guardian.Plug.current_resource(conn) do
      %User{} = user -> assign(conn, :player, user)
      _ -> conn |> refuse(401, "Sign in first") |> halt()
    end
  end
end
