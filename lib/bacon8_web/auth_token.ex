defmodule Bacon8Web.AuthToken do
  @moduledoc """
  The token a page hands its Phoenix socket (`Bacon8Web.UserSocket`), good for a day.
  """

  @salt "user auth salt"

  def generate(user) do
    # the user, and the session number that ends it with their other sign-ins (Bacon8.Accounts.Sessions)
    Phoenix.Token.sign(Bacon8Web.Endpoint, @salt, %{user_id: user.id, session_version: user.session_version})
  end

  def verify(token) do
    case Phoenix.Token.verify(Bacon8Web.Endpoint, @salt, token, max_age: 86400) do
      {:ok, data} -> {:ok, data}
      {:error, reason} -> {:error, reason}
    end
  end
end
