defmodule Bacon8Web.TwoFactorComponent do
  @moduledoc """
  Two-factor sign-in on the profile's security tab: turning it on (password, QR code, first code), new backup codes and
  turning it off. Each asks for the password, so a browser left open can't be used to lock its owner out.
  """
  use Bacon8Web, :live_component

  alias Bacon8.Accounts
  alias Bacon8.Accounts.{RateLimit, TwoFactor}

  @impl true
  def mount(socket), do: {:ok, assign(socket, secret: nil, codes: nil, error: nil)}

  @impl true
  def update(assigns, socket) do
    # the page's own copy of the account may be older than what was done here
    user = socket.assigns[:user] || assigns.user
    {:ok, assign(socket, id: assigns.id, user: user)}
  end

  @impl true
  def handle_event("start", %{"password" => password}, socket) do
    if password_ok?(socket.assigns.user, password),
      do: {:noreply, assign(socket, secret: TwoFactor.new_secret(), codes: nil, error: nil)},
      else: {:noreply, wrong_password(socket)}
  end

  def handle_event("cancel", _params, socket), do: {:noreply, assign(socket, secret: nil, error: nil)}
  def handle_event("codes_kept", _params, socket), do: {:noreply, assign(socket, codes: nil)}

  def handle_event("turn_on", %{"code" => code}, %{assigns: %{secret: secret}} = socket) when is_binary(secret) do
    case TwoFactor.turn_on(socket.assigns.user, secret, code) do
      {:ok, user, codes} ->
        {:noreply, assign(socket, user: user, secret: nil, codes: codes, error: nil)}

      {:error, :invalid_code} ->
        {:noreply, assign(socket, error: "That code doesn't match. Enter the one your app shows now, and check that your phone's clock is right.")}
    end
  end

  def handle_event("new_codes", %{"password" => password}, socket) do
    user = Accounts.get_user!(socket.assigns.user.id)

    if user.two_factor_enabled and password_ok?(user, password) do
      {:ok, user, codes} = TwoFactor.renew_backup_codes(user)
      {:noreply, assign(socket, user: user, codes: codes, error: nil)}
    else
      {:noreply, wrong_password(socket)}
    end
  end

  def handle_event("turn_off", %{"password" => password}, socket) do
    if password_ok?(socket.assigns.user, password) do
      {:ok, user} = TwoFactor.turn_off(Accounts.get_user!(socket.assigns.user.id))
      {:noreply, assign(socket, user: user, codes: nil, error: nil)}
    else
      {:noreply, wrong_password(socket)}
    end
  end

  def handle_event(_event, _params, socket), do: {:noreply, socket}

  # Guesses are counted by account: a stolen session must not become a way to try passwords.
  defp password_ok?(user, password) when is_binary(password) do
    key = "profile_password:" <> user.id

    if RateLimit.check_login_limit(key) == :ok do
      ok = Accounts.check_password(Accounts.get_user!(user.id), password)
      unless ok, do: RateLimit.record_login_attempt(key)
      ok
    else
      false
    end
  end

  defp password_ok?(_user, _password), do: false

  defp wrong_password(socket), do: assign(socket, error: "That password is wrong, or was tried too often in the last hour.")

  @impl true
  def render(assigns) do
    ~H"""
    <div id={@id}>
      <h3 class="text-lg font-medium text-white mb-2">
        Two-factor sign-in
        <span class={"ml-2 text-sm #{if @user.two_factor_enabled, do: "text-green-400", else: "text-gray-400"}"}>
          <%= if @user.two_factor_enabled, do: "On", else: "Off" %>
        </span>
      </h3>
      <p class="text-gray-400 text-sm mb-4">
        After your password, signing in also asks for a code from an authenticator app on your phone. Someone who learns your
        password still can't get in, on the site or in a game's launcher.
      </p>

      <p :if={@error} role="alert" class="text-red-300 text-sm mb-4"><%= @error %></p>

      <div :if={@codes} class="border border-yellow-500 rounded-lg p-4 mb-4">
        <p class="text-white font-medium mb-1">Your backup codes</p>
        <p class="text-gray-300 text-sm mb-3">
          Each signs you in once if you lose your phone. Save them somewhere safe now: they won't be shown again, and any older
          ones no longer work.
        </p>
        <ul class="grid grid-cols-1 sm:grid-cols-2 gap-2 font-mono text-white mb-3">
          <li :for={code <- @codes}><%= code %></li>
        </ul>
        <button type="button" phx-click="codes_kept" phx-target={@myself} class={btn("bg-blue-600 hover:bg-blue-700")}>I have saved them</button>
      </div>

      <%= cond do %>
        <% @user.two_factor_enabled -> %>
          <p class="text-gray-300 text-sm mb-3">Backup codes left: <%= length(@user.two_factor_backup_codes) %></p>
          <div class="flex flex-wrap gap-6">
            <.password_form id="two-factor-codes" event="new_codes" target={@myself} label="Make new backup codes" />
            <.password_form id="two-factor-off" event="turn_off" target={@myself} label="Turn off" />
          </div>
        <% @secret -> %>
          <ol class="list-decimal list-inside text-gray-300 text-sm space-y-3">
            <li>
              Scan this with an authenticator app, such as Google Authenticator, Microsoft Authenticator or Authy.
              <div class="w-48 bg-white rounded-lg p-2 my-3"><%= raw(TwoFactor.qr_svg(TwoFactor.uri(@user, @secret))) %></div>
              Or type this key into it: <code class="text-white break-all"><%= spaced(@secret) %></code>
            </li>
            <li>
              Enter the six-digit code the app shows.
              <form id="two-factor-on" phx-submit="turn_on" phx-target={@myself} class="flex flex-wrap gap-3 mt-3">
                <input type="text" name="code" required inputmode="numeric" autocomplete="one-time-code" maxlength="7" aria-label="Six-digit code" class={field()} />
                <button type="submit" class={btn("bg-blue-600 hover:bg-blue-700")}>Turn on</button>
                <button type="button" phx-click="cancel" phx-target={@myself} class={btn("bg-gray-700 hover:bg-gray-600")}>Cancel</button>
              </form>
            </li>
          </ol>
        <% true -> %>
          <.password_form id="two-factor-start" event="start" target={@myself} label="Set it up" />
      <% end %>
    </div>
    """
  end

  attr :id, :string, required: true
  attr :event, :string, required: true
  attr :target, :any, required: true
  attr :label, :string, required: true

  defp password_form(assigns) do
    ~H"""
    <form id={@id} phx-submit={@event} phx-target={@target} class="flex flex-wrap gap-3">
      <input type="password" name="password" required autocomplete="current-password" placeholder="Your password" aria-label={"Your password, to " <> String.downcase(@label)} class={field()} />
      <button type="submit" class={btn("bg-gray-700 hover:bg-gray-600")}><%= @label %></button>
    </form>
    """
  end

  defp field, do: "px-3 py-2 bg-gray-800 border border-gray-600 rounded-lg text-white text-sm focus:outline-none focus:ring-2 focus:ring-blue-500"
  defp btn(colours), do: "#{colours} text-white px-4 py-2 rounded-lg transition-colors text-sm"
  defp spaced(secret), do: secret |> String.graphemes() |> Enum.chunk_every(4) |> Enum.map_join(" ", &Enum.join/1)
end
