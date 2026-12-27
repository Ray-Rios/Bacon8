defmodule Bacon8.Desktop.Apps do
  @moduledoc """
  The start menu's entries, as data (`Bacon8Web.Components.Taskbar` draws them). Every one opens a real part of the site:
  the hub's own, and whatever the active plugins add (`c:Bacon8.Plugin.nav_links/1`, `c:Bacon8.Plugin.profile_tabs/1`,
  `c:Bacon8.Plugin.desktop_apps/1`). An entry has a `:path` to go to, or an `:event` for the desktop itself.
  """
  alias Bacon8.{Permissions, Plugins}

  @type app :: %{required(:label) => String.t(), required(:icon) => String.t(), optional(atom()) => term()}

  @doc "The sections for this person (nil: a visitor), each `{title, apps}`; an address is listed once."
  @spec sections(struct() | nil) :: [{String.t(), [app()]}]
  def sections(user) do
    explore =
      [%{label: "Home", icon: "🏠", path: "/"}, %{label: "Games", icon: "🎮", path: "/games"}] ++
        Plugins.nav_links(user) ++ [%{label: "Blog", icon: "🚬", path: "/blog"}] ++ Plugins.desktop_apps(user)

    explore = Enum.uniq_by(explore, & &1.path)
    paths = Enum.map(explore, & &1.path)

    [{"Explore", explore}, {"Yours", Enum.reject(yours(user), &(&1[:path] in paths))}]
    |> Enum.reject(fn {_, apps} -> apps == [] end)
  end

  defp yours(nil), do: []

  defp yours(user) do
    [%{label: "Files", icon: "📁", event: "open_app", app: "file_manager"}] ++
      Plugins.profile_tabs(user) ++
      [
        %{label: "Notifications", icon: "🔔", event: "toggle_notifications"},
        %{label: "Calendar", icon: "📅", event: "toggle_calendar"},
        %{label: "Profile", icon: "👤", path: "/profile"},
        %{label: "Security", icon: "🔒", path: "/profile/security"}
      ] ++
      if(Permissions.staff?(user), do: [%{label: "Admin", icon: "⚙️", path: Permissions.home_path(user)}], else: [])
  end
end
