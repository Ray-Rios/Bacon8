defmodule Bacon8.Accounts.Nudity do
  @moduledoc """
  "No nudity", an account's setting for every game (the owner, 2027-01-01). On until the person turns it off, which asks
  whether they are 18 or older: there is no such question when an account is made any more.

  While it is on, a game draws nobody, themselves included, with less than the starter underwear: who wears nothing there is
  drawn in it. It is about what this person sees, nobody else's picture changes, and what is worn stays as it is. Each game
  does the drawing (`wardrobe.ts` `decent`, `b8_character.gd`, `B8LookComponent.cpp`); the hub keeps the answer
  (`users.show_nudity`, and in `adult_confirmed_at` when they last said that they are 18).

  Games read and set it at `GET` and `PUT /api/games/:game_slug/nudity` (`Bacon8Web.Api.NudityController`).
  """

  alias Bacon8.Accounts.User
  alias Bacon8.Repo

  @question "Are you 18 or older?"

  @doc "Whether this person may be shown a body without underwear."
  def shown?(%User{show_nudity: true, adult_confirmed_at: %DateTime{}}), do: true
  def shown?(_), do: false

  @doc "What is asked before it is turned off."
  def question, do: @question

  @doc "Shows nudity to this person from now on. `adult` is their answer to `question/0`: only `true` will do."
  def show(%User{} = user, adult) when adult in [true, "true"],
    do: put(user, show_nudity: true, adult_confirmed_at: DateTime.utc_now() |> DateTime.truncate(:second))

  def show(%User{}, _), do: {:error, :age}

  @doc "Underwear at least, from now on."
  def hide(%User{} = user), do: put(user, show_nudity: false)

  defp put(user, changes), do: user |> Ecto.Changeset.change(changes) |> Repo.update()
end
