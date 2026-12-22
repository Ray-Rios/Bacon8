defmodule Bacon8.Accounts.Sessions do
  @moduledoc """
  Which account a browser session or an API token belongs to, and ending them.

  A session cookie and a token both live on the person's device, so the server can't delete them. Instead each carries
  `session_version`, the number the account had at the sign-in, and is good only while the account still has it:

    * changing or resetting the password counts it up (`Bacon8.Accounts.User`), so whoever had the old password is out;
    * `revoke_all/1` counts it up on its own ("Sign out everywhere" on the profile's security tab).

  A session with no number counts as 0, the number every account starts with.
  """

  import Ecto.Query
  alias Bacon8.Accounts.User
  alias Bacon8.Repo

  @doc """
  The account a session (a map with string keys: a LiveView's `session`, or `Plug.Conn.get_session/1`) is signed in to;
  nil for nobody, an account that's gone, or a sign-in that has been ended.
  """
  def user(%{"user_id" => id} = session) when is_binary(id) do
    case Repo.get(User, id) do
      %User{} = user -> if current?(user, session["session_version"]), do: user
      nil -> nil
    end
  end

  def user(_session), do: nil

  @doc "Whether a sign-in made when the account had `version` still stands."
  def current?(%User{session_version: now}, version), do: (version || 0) == now

  @doc """
  Ends every sign-in of the account: browsers, game clients and launchers. Open pages go to the sign-in page at once.
  Returns the account with its new number.
  """
  def revoke_all(%User{id: id}) do
    {1, _} = Repo.update_all(from(u in User, where: u.id == ^id), inc: [session_version: 1])
    user = Repo.get!(User, id)
    tell_open_pages(user)
    {:ok, user}
  end

  @doc """
  Sends the account's open pages to the sign-in page, which lets a browser with a current session straight back in. The
  calling process is left alone: the page that changed the password gives its own browser a new session.
  """
  def tell_open_pages(%User{id: id}) do
    Bacon8Web.Endpoint.broadcast("user_socket:#{id}", "disconnect", %{})
    Phoenix.PubSub.broadcast_from(Bacon8.PubSub, self(), "user_sessions:#{id}", %{event: "sessions_ended"})
  end
end
