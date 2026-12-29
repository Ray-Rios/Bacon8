defmodule Bacon8Web.GoogleComponent do
  @moduledoc "Linking a Google account on the profile's security tab, and undoing it. Both ask for the password, as two-factor does."
  use Bacon8Web, :live_component

  alias Bacon8.Accounts
  alias Bacon8.Accounts.{Google, RateLimit}

  @impl true
  def update(assigns, socket), do: {:ok, assign(socket, id: assigns.id, user: socket.assigns[:user] || assigns.user, error: nil)}

  @impl true
  def handle_event("google", %{"password" => password}, socket) when is_binary(password) do
    user = Accounts.get_user!(socket.assigns.user.id)

    cond do
      not password_ok?(user, password) ->
        {:noreply, assign(socket, error: "That isn't your password. If you never had one here, ask for one with \"Forgot your password?\" on the sign-in page.")}

      user.google_sub ->
        {:ok, user} = Google.unlink(user)
        {:noreply, assign(socket, user: user, error: nil)}

      true ->
        {:noreply, redirect(socket, to: Bacon8Web.GoogleController.link_path(user))}
    end
  end

  def handle_event(_event, _params, socket), do: {:noreply, socket}

  # guesses are counted with two-factor's (TwoFactorComponent)
  defp password_ok?(user, password) do
    key = "profile_password:" <> user.id

    if RateLimit.check_login_limit(key) == :ok do
      ok = Accounts.check_password(user, password)
      unless ok, do: RateLimit.record_login_attempt(key)
      ok
    else
      false
    end
  end

  @impl true
  def render(assigns) do
    ~H"""
    <div id={@id}>
      <h3 class="text-lg font-medium text-white mb-2">Sign in with Google</h3>
      <p class="text-gray-400 text-sm mb-4">
        {if @user.google_sub,
          do: "A Google account is linked to this one. Your password goes on working beside it.",
          else: "Link your Google account to sign in with it. Your password goes on working beside it."}
      </p>
      <p :if={@error} role="alert" class="text-red-300 text-sm mb-3">{@error}</p>
      <form id="google-link" phx-submit="google" phx-target={@myself} class="flex flex-wrap items-end gap-3">
        <input type="password" name="password" required autocomplete="current-password" placeholder="Your password" aria-label="Your password"
          class="px-4 py-2 glass-dark text-white rounded-lg focus:outline-none focus:ring-2 focus:ring-blue-500" />
        <button type="submit" class="glass-button text-white font-medium px-4 py-2 rounded-lg">{if @user.google_sub, do: "Unlink Google", else: "Link Google"}</button>
      </form>
    </div>
    """
  end
end
