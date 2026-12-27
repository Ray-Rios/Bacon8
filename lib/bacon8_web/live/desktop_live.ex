defmodule Bacon8Web.DesktopLive do
  @moduledoc """
  Global desktop environment (taskbar + windows): a LiveComponent in the app layout. The file manager's windows are
  `Bacon8Web.DesktopLive.FileManager`.
  """
  use Bacon8Web, :live_component
  alias Bacon8Web.DesktopLive.FileManager

  # Something new for this person (Bacon8Web.UserAuth, which listens for the whole page): the badge, the list, the sound.
  def update(%{notified: true}, socket) do
    user = socket.assigns.current_user

    socket =
      assign(socket,
        unread_notification_count: Bacon8.Notifications.count_unread_notifications(user.id),
        mention_notifications: Bacon8.Notifications.list_user_notifications(user.id, limit: 10, unread_only: true)
      )

    if user.notification_sound_enabled,
      do: {:ok, push_event(socket, "play_sound", %{path: "/audio/ui/notification.mp3", volume: user.master_volume || 0.5})},
      else: {:ok, socket}
  end

  def update(assigns, socket) do
    # Load unread mention notifications count
    unread_notification_count = if assigns[:current_user] do
      Bacon8.Notifications.count_unread_notifications(assigns.current_user.id)
    else
      0
    end

    socket = socket
    |> assign(assigns)
    |> assign_new(:windows, fn -> [] end)
    |> assign_new(:next_z_index, fn -> 1 end)
    |> assign_new(:show_start_menu, fn -> false end)
    |> assign_new(:show_notifications, fn -> false end)
    |> assign_new(:show_calendar, fn -> false end)
    |> assign_new(:taskbar_projects, fn -> [] end)
    |> assign_new(:gem_balance, fn -> get_gem_balance(assigns[:current_user]) end)
    |> assign_new(:calendar_events, fn ->
       if assigns[:current_user] do
         try do
           Bacon8.Scheduler.list_upcoming_events(10)
         rescue
           _ -> []
         end
       else
         []
       end
    end)
    |> assign_new(:selected_date, fn -> nil end)
    |> assign_new(:mention_notifications, fn ->
      if assigns[:current_user] do
        Bacon8.Notifications.list_user_notifications(assigns.current_user.id, limit: 10, unread_only: true)
      else
        []
      end
    end)
    |> assign(:unread_notification_count, unread_notification_count)
    |> assign_new(:taskbar_visible, fn -> true end)
    |> allow_files()

    {:ok, socket}
  end

  # Once: a page that draws again while a file is on its way must leave the upload alone. The role's limit for one file is
  # in Bacon8.Drive.Policy.
  defp allow_files(%{assigns: %{uploads: %{files: _}}} = socket), do: socket

  defp allow_files(socket) do
    allow_upload(socket, :files,
      accept: :any,
      max_entries: 5,
      max_file_size: Bacon8.Drive.Policy.upload_limit_for_live_view(socket.assigns[:current_user]),
      auto_upload: true,
      progress: &FileManager.handle_progress/3
    )
  end

  # ==================== EVENT HANDLERS ====================

  # New page / New post from the start menu: a draft, opened in the editor (it offers the starters).
  def handle_event("new_content", %{"kind" => kind}, socket) when kind in ["page", "post"] do
    user = socket.assigns.current_user

    if Bacon8.Permissions.can?(user, :content) do
      case Bacon8.Content.create_draft(String.to_existing_atom(kind), user) do
        {:ok, record} ->
          path = if kind == "page", do: "/pages/#{record.slug}?edit=1", else: "/blog/#{record.slug}?edit=1"
          {:noreply, socket |> assign(show_start_menu: false) |> push_navigate(to: path)}

        {:error, _} ->
          {:noreply, put_flash(socket, :error, "Couldn't start a new #{kind}")}
      end
    else
      {:noreply, socket}
    end
  end

  def handle_event("toggle_start_menu", _params, socket) do
    show = !socket.assigns.show_start_menu

    socket =
      if show && socket.assigns[:current_user] do
        assign(socket, gem_balance: get_gem_balance(socket.assigns.current_user))
      else
        socket
      end

    {:noreply,
     assign(socket,
       show_start_menu: show,
       show_notifications: false,
       show_calendar: false
     )}
  end

  def handle_event("toggle_notifications", _params, socket) do
    # Load fresh notifications when opening the panel
    {show_notifications, mention_notifications} =
      if !socket.assigns.show_notifications && socket.assigns.current_user do
        {true, Bacon8.Notifications.list_user_notifications(socket.assigns.current_user.id, limit: 20, unread_only: true)}
      else
        {false, []}
      end

    {:noreply,
     assign(socket,
       show_start_menu: false,
       show_notifications: show_notifications,
       mention_notifications: mention_notifications,
       show_calendar: false
     )}
  end

  def handle_event("toggle_calendar", _params, socket) do
    show = !socket.assigns.show_calendar
    socket = if show do
      projects = Bacon8.Scheduler.list_projects_for_calendar()
      events = try do
        Bacon8.Scheduler.list_upcoming_events(10)
      rescue
        _ -> []
      end
      assign(socket, show_calendar: show, show_notifications: false, show_start_menu: false, selected_date: nil, taskbar_projects: projects, calendar_events: events)
    else
      assign(socket, show_calendar: show, show_notifications: false, show_start_menu: false, selected_date: nil)
    end

    {:noreply, socket}
  end

  def handle_event("select_date", %{"day" => day}, socket) do
    # Construct date string YYYY-MM-DD
    today = Date.utc_today()
    date_str = "#{today.year}-#{String.pad_leading(to_string(today.month), 2, "0")}-#{String.pad_leading(to_string(day), 2, "0")}"

    {:noreply, assign(socket, selected_date: date_str)}
  end

  # Calendar notes feature removed - now using project events

  def handle_event("close_note_input", _params, socket) do
    {:noreply, assign(socket, selected_date: nil)}
  end

  def handle_event("open_notification", %{"notification_id" => notification_id} = params, socket) do
    # Mark it read, close the panel, and go where the notification says (its plugin set the path)
    if socket.assigns.current_user do
      case Bacon8.Notifications.get_notification(socket.assigns.current_user.id, notification_id) do
        nil -> :ok
        notification -> Bacon8.Notifications.mark_as_read(notification)
      end
    end

    socket = assign(socket, show_notifications: false)

    case params["path"] do
      "/" <> _ = path -> {:noreply, push_navigate(socket, to: path)}
      _ -> {:noreply, socket}
    end
  end

  def handle_event("mark_all_notifications_read", _params, socket) do
    if socket.assigns.current_user do
      Bacon8.Notifications.mark_all_as_read(socket.assigns.current_user.id)

      # Reload notifications
      mention_notifications = Bacon8.Notifications.list_user_notifications(socket.assigns.current_user.id, limit: 20, unread_only: true)

      {:noreply, assign(socket,
        mention_notifications: mention_notifications,
        unread_notification_count: 0
      )}
    else
      {:noreply, socket}
    end
  end

  # The desktop's own apps (the start menu's others are links): the file manager.
  def handle_event("open_app", %{"app" => "file_manager"}, socket) do
    z = socket.assigns.next_z_index
    user = socket.assigns.current_user
    window = FileManager.window(Ecto.UUID.generate(), user, z, user && Bacon8.Desktop.get_window_layout(user.id, "file_manager"))

    {:noreply,
     socket
     |> assign(:windows, [window | socket.assigns.windows])
     |> assign(:next_z_index, z + 1)
     |> assign(:show_start_menu, false)}
  end

  def handle_event("open_app", _params, socket), do: {:noreply, socket}

  def handle_event("close_window", params, socket),
    do: {:noreply, assign(socket, :windows, Enum.reject(socket.assigns.windows, &(&1.id == window_id(params))))}

  # (its taskbar button is the only way back to a minimised window)
  def handle_event("focus_window", params, socket) do
    z = socket.assigns.next_z_index
    {:noreply, socket |> change_window(params, &%{&1 | z_index: z, minimized: false}) |> assign(:next_z_index, z + 1)}
  end

  def handle_event("minimize_window", params, socket), do: {:noreply, change_window(socket, params, &%{&1 | minimized: !&1.minimized})}
  def handle_event("toggle_maximize", params, socket), do: {:noreply, socket |> change_window(params, &%{&1 | maximized: !&1.maximized}) |> keep_layout(socket)}

  # Dragged, sized, or both (assets/js/desktop.ts).
  def handle_event(event, params, socket) when event in ["update_window_position", "update_window_size", "update_window_layout"] do
    {:noreply,
     socket
     |> change_window(params, fn w ->
       for {key, name} <- [x: "x", y: "y", width: "width", height: "height"], is_number(params[name]), reduce: w do
         w -> Map.put(w, key, round(params[name]))
       end
     end)
     |> keep_layout(socket)}
  end

  def handle_event("fm_" <> _ = event, params, socket) do
    {:noreply, after_event} = FileManager.handle_event(event, params, socket)
    {:noreply, keep_layout(after_event, socket)}
  end

  # The file manager opens again where it was last left: its place and size, its folder and its view, kept per person
  # (Bacon8.Desktop) whenever one of them changes. A place that can't be kept is no reason to stop somebody.
  @kept [:x, :y, :width, :height, :maximized, :current_path, :view_mode]

  defp keep_layout(%{assigns: %{current_user: %{id: user_id}}} = socket, before) do
    old = Map.new(before.assigns.windows, &{&1.id, &1})

    for %{app: "file_manager", id: id} = w <- socket.assigns.windows,
        Map.take(w, @kept) != Map.take(old[id] || %{}, @kept),
        do: Bacon8.Desktop.save_window_layout(user_id, "file_manager", Map.take(w, @kept))

    socket
  end

  defp keep_layout(socket, _before), do: socket

  defp window_id(params), do: params["window_id"] || params["id"]

  defp change_window(socket, params, fun) do
    id = window_id(params)
    assign(socket, :windows, Enum.map(socket.assigns.windows, fn w -> if w.id == id, do: fun.(w), else: w end))
  end

  # ==================== RENDER ====================

  defp render_window_content(assigns, window) do
    case window.app do
      "file_manager" ->
        assigns = assign(assigns, :window, window)
        ~H"""
        <Bacon8Web.Components.FileExplorer.file_explorer
          window={@window}
          current_user={@current_user}
          uploads={@uploads}
          target={@myself}
        />
        """
      "media_preview" ->
        assigns = assign(assigns, :window, window)
        ~H"""
        <div class="h-full flex flex-col bg-gray-900">
          <%= case @window.media_type do %>
            <% :image -> %>
              <div class="flex-1 flex items-center justify-center p-4 overflow-auto">
                <img src={@window.media_url} alt={@window.file_name} class="max-w-full max-h-full object-contain shadow-lg" />
              </div>
            <% :video -> %>
              <div class="flex-1 flex items-center justify-center p-2 bg-black">
                <video controls autoplay class="max-w-full max-h-full" src={@window.media_url}>
                  Your browser does not support video playback.
                </video>
              </div>
            <% :audio -> %>
              <div class="flex-1 flex flex-col items-center justify-center p-4">
                <div class="text-6xl mb-4">🎵</div>
                <div class="text-white text-lg mb-4 text-center"><%= @window.file_name %></div>
                <audio controls autoplay class="w-full max-w-md" src={@window.media_url}>
                  Your browser does not support audio playback.
                </audio>
              </div>
            <% :pdf -> %>
              <div class="flex-1 bg-white">
                <iframe src={@window.media_url} class="w-full h-full border-0" title={@window.file_name}></iframe>
              </div>
            <% :text -> %>
              <div class="flex-1 p-4 overflow-auto">
                <iframe src={@window.media_url} class="w-full h-full bg-white text-black border-0 rounded" title={@window.file_name}></iframe>
              </div>
            <% _ -> %>
              <div class="flex-1 flex flex-col items-center justify-center p-4">
                <div class="text-6xl mb-4">📄</div>
                <div class="text-white text-lg mb-2"><%= @window.file_name %></div>
                <a href={@window.media_url} download={@window.file_name} class="mt-4 px-4 py-2 bg-blue-600 hover:bg-blue-500 rounded text-white transition-colors">
                  Download File
                </a>
              </div>
          <% end %>
        </div>
        """
      _ ->
        ~H"""
        <div class="p-4 text-center text-gray-400">
          <p>Application content not available</p>
        </div>
        """
    end
  end

  def render(assigns) do
    ~H"""
    <div id="bacon8-desktop" class="pointer-events-none" phx-hook="AudioHook" data-volume={@current_user && @current_user.master_volume || 0.5}>
      <!-- Windows layer - positioned above page content -->
      <div class="fixed inset-0 z-40 pointer-events-none">
        <%= for window <- @windows do %>
          <div class="pointer-events-auto" style={"z-index: #{window.z_index}"}>
            <Bacon8Web.Components.Window.desktop_window window={window} current_user={@current_user} target={@myself}>
              <%= render_window_content(assigns, window) %>
            </Bacon8Web.Components.Window.desktop_window>
          </div>
        <% end %>
      </div>

                  <!-- Taskbar - always visible at bottom -->
      <div class="pointer-events-auto">
        <Bacon8Web.Components.Taskbar.taskbar
          current_user={@current_user}
          gem_balance={@gem_balance}
          open_windows={@windows}
          show_start_menu={@show_start_menu}
          show_notifications={@show_notifications}
          show_calendar={@show_calendar}
          unread_notification_count={@unread_notification_count}
          taskbar_projects={@taskbar_projects}
          calendar_events={@calendar_events}
          selected_date={@selected_date}
          target={@myself}
        />
      </div>

      <!-- Notification Panel -->
      <div class="pointer-events-auto">
        <Bacon8Web.Components.NotificationPanel.notification_panel
          show={@show_notifications}
          mention_notifications={@mention_notifications}
          current_user={@current_user}
          target={@myself}
        />
      </div>
    </div>
    """
  end

  defp get_gem_balance(%{id: _} = user) do
    mod = Module.concat([BaconStore, Wallet])

    if Code.ensure_loaded?(mod) and function_exported?(mod, :balance, 1) do
      try do
        apply(mod, :balance, [user])
      rescue
        _ -> nil
      end
    else
      nil
    end
  end

  defp get_gem_balance(_), do: nil
end
