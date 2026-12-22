defmodule Bacon8Web.Auth do
  @moduledoc """
  The browser session: who a request comes from (the plug), and signing a browser in (`put_user/2`). LiveViews use
  `Bacon8Web.UserAuth`. What makes a session good, and what ends it, is `Bacon8.Accounts.Sessions`.
  """
  import Plug.Conn
  alias Bacon8.Accounts.Sessions

  def init(opts), do: opts

  def call(conn, _opts), do: assign(conn, :current_user, Sessions.user(get_session(conn)))

  @doc "Signs this browser in as `user`, with a new session id: a cookie planted before the sign-in is worth nothing after it."
  def put_user(conn, user) do
    conn
    |> configure_session(renew: true)
    |> put_session(:user_id, user.id)
    |> put_session(:session_version, user.session_version)
  end
end
