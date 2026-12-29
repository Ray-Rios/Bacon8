defmodule Bacon8Web.GoogleLive do
  @moduledoc """
  The last page of a sign-in with Google, when one more thing is needed: a name and "I am 18 or older" for a new account, or the
  two-factor code. Who it is comes from the browser's session, sealed (Bacon8Web.GoogleController), never from the form.
  """
  use Bacon8Web, :live_view

  alias Bacon8.Accounts
  alias Bacon8.Accounts.Google

  @impl true
  def mount(_params, session, socket) do
    case Bacon8Web.GoogleController.pending(session) do
      %{who: who} = pending when socket.assigns.current_user == nil ->
        agent = if connected?(socket), do: get_connect_info(socket, :user_agent)

        {:ok,
         assign(socket,
           page_title: "Sign In",
           pending: pending,
           ip_address: Bacon8Web.ClientIP.from_socket(socket),
           user_agent: agent || "Unknown",
           name: if(pending.user_id, do: nil, else: Google.suggest_name(who)),
           error: nil
         )}

      _ ->
        {:ok, redirect(socket, to: "/login")}
    end
  end

  @impl true
  def handle_event("create", %{"user" => attrs}, %{assigns: %{pending: %{user_id: nil, who: who}}} = socket) do
    case Google.create(who, attrs, ip_address: socket.assigns.ip_address) do
      {:ok, user} -> signed_in(socket, user)
      {:error, message} -> {:noreply, assign(socket, error: message, name: attrs["name"])}
    end
  end

  def handle_event("code", %{"code" => code}, %{assigns: %{pending: %{user_id: id} = pending}} = socket) when is_binary(id) and is_binary(code) do
    opts = [ip_address: socket.assigns.ip_address, user_agent: socket.assigns.user_agent]

    case Accounts.finish_two_factor(%Accounts.User{id: id}, code, opts) do
      {:ok, user} ->
        if pending[:link], do: Google.link(user, pending.who)
        signed_in(socket, user)

      {:error, :invalid_code} ->
        {:noreply, assign(socket, error: "That code is wrong or already used. Enter the one your app shows now.")}

      {:error, message} when is_binary(message) ->
        {:noreply, assign(socket, error: message)}

      _ ->
        {:noreply, assign(socket, error: "You can't sign in to this account now.")}
    end
  end

  def handle_event(_event, _params, socket), do: {:noreply, socket}

  defp signed_in(socket, user), do: {:noreply, redirect(socket, to: Bacon8Web.AuthController.handoff_path(user))}

  @impl true
  def render(assigns) do
    ~H"""
    <div class="relative z-10 flex items-center justify-center min-h-screen py-12 px-4">
      <div class="glass-dark p-8 rounded-xl shadow-2xl w-full max-w-md">
        <h2 class="text-3xl font-bold text-white text-center mb-6">{if @pending.user_id, do: "One more step", else: "Welcome to Bacon8"}</h2>
        <p class="text-gray-300 text-center mb-6">
          {if @pending.user_id,
            do: "Enter the six-digit code from your authenticator app, or one of your backup codes.",
            else: "You are signed in to Google as #{@pending.who.email}. Choose the name others will see."}
        </p>
        <div :if={@error} role="alert" class="bg-red-500 bg-opacity-20 border border-red-500 text-red-200 px-4 py-3 rounded mb-4">{@error}</div>

        <form :if={@pending.user_id} id="google-code" phx-submit="code" class="space-y-4">
          <div>
            <label for="google_code" class="block text-white text-sm font-medium mb-2">Code</label>
            <input type="text" name="code" id="google_code" required autocomplete="one-time-code" class={field()} />
          </div>
          <button type="submit" class="w-full glass-button text-white font-medium py-3 rounded-lg">Sign In</button>
        </form>

        <form :if={!@pending.user_id} id="google-new" phx-submit="create" class="space-y-4">
          <div>
            <label for="google_name" class="block text-white text-sm font-medium mb-2">Name</label>
            <input type="text" name="user[name]" id="google_name" value={@name} required minlength="2" maxlength="100" class={field()} />
          </div>
          <label for="google_adult" class="flex items-center gap-3 text-white text-sm cursor-pointer">
            <input type="checkbox" name="user[adult]" id="google_adult" value="true" required class="h-5 w-5 rounded accent-blue-500 cursor-pointer" />
            I am 18 or older
          </label>
          <button type="submit" class="w-full glass-button text-white font-medium py-3 rounded-lg">Create Account</button>
        </form>

        <p class="mt-6 text-center"><.link navigate={~p"/login"} class="text-blue-400 hover:text-blue-300">Back</.link></p>
      </div>
    </div>
    """
  end

  defp field, do: "w-full px-4 py-3 glass-dark text-white focus:outline-none focus:ring-2 focus:ring-blue-500 focus:border-transparent rounded-lg"
end
