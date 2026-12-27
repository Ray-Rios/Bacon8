defmodule Bacon8Web.DesktopLive.FileManager do
  @moduledoc """
  The desktop's file manager window: opening one, its `fm_*` events, uploads and previews. `Bacon8Web.DesktopLive` hands
  these over; the windows stay in its `:windows` assign. What is in a folder comes from `Bacon8Web.DesktopLive.Files`.

  Everything here runs in the desktop's LiveComponent, which never gets `handle_info`: refresh a window with `refresh/2`,
  not a message.
  """
  import Phoenix.Component, only: [assign: 3]
  import Phoenix.LiveView, only: [put_flash: 3, push_event: 3, consume_uploaded_entry: 3]
  require Logger

  alias Bacon8Web.DesktopLive.Files

  @remembered 50

  @doc """
  A new window, at the person's own files, or the shared ones for a visitor. `kept`: how they left the last one
  (`Bacon8.Desktop.WindowLayout`), or nil.
  """
  def window(id, user, z_index, kept \\ nil) do
    path = kept_path(kept, user) || if(user, do: "/my-files", else: "/public")
    {used, quota} = Files.storage(user)

    show(
      %{
        id: id,
        title: "File Explorer",
        app: "file_manager",
        x: (kept && kept.x) || 100,
        y: (kept && kept.y) || 80,
        width: (kept && kept.width) || 900,
        height: (kept && kept.height) || 600,
        minimized: false,
        maximized: (kept && kept.maximized) || false,
        z_index: z_index,
        current_path: path,
        current_items: [],
        breadcrumbs: Files.breadcrumbs(path),
        history: [path],
        forward_history: [],
        view_mode: (kept && kept.view_mode) || "details",
        sort_by: "name",
        sort_order: "asc",
        filter_type: "all",
        search_query: "",
        selected_items: [],
        storage_used: used,
        storage_quota: quota,
        is_admin: (user && user.is_admin) || false,
        user_id: user && user.id
      },
      user
    )
  end

  # ---- getting round

  def handle_event("fm_navigate_to", %{"path" => path, "window_id" => id}, socket),
    do: change(socket, id, &go(&1, path, [path | &1.history], [], socket))

  def handle_event("fm_navigate_back", %{"window_id" => id}, socket) do
    change(socket, id, fn
      %{history: [current, previous | rest]} = w -> go(w, previous, [previous | rest], [current | w.forward_history], socket)
      w -> w
    end)
  end

  def handle_event("fm_navigate_forward", %{"window_id" => id}, socket) do
    change(socket, id, fn
      %{forward_history: [next | rest]} = w -> go(w, next, [next | w.history], rest, socket)
      w -> w
    end)
  end

  def handle_event("fm_navigate_up", %{"window_id" => id}, socket) do
    change(socket, id, fn
      %{current_path: "/"} = w -> w
      w -> go(w, Files.parent(w.current_path), [Files.parent(w.current_path) | w.history], [], socket)
    end)
  end

  def handle_event("fm_refresh", %{"window_id" => id}, socket), do: change(socket, id, &show(&1, socket.assigns.current_user))

  # ---- how it is shown

  def handle_event("fm_set_view", %{"view" => view, "window_id" => id}, socket), do: change(socket, id, &%{&1 | view_mode: view})

  # the column it is already sorted by: the other way round
  def handle_event("fm_sort", %{"sort_by" => by, "window_id" => id}, socket) do
    change(socket, id, fn w -> resort(%{w | sort_by: by, sort_order: if(w.sort_by == by, do: flip(w.sort_order), else: "asc")}) end)
  end

  def handle_event("fm_toggle_sort_order", %{"window_id" => id}, socket),
    do: change(socket, id, &resort(%{&1 | sort_order: flip(&1.sort_order)}))

  def handle_event("fm_filter_type", %{"type" => type, "window_id" => id}, socket),
    do: change(socket, id, &show(%{&1 | filter_type: type}, socket.assigns.current_user))

  def handle_event("fm_search", %{"value" => query, "window_id" => id}, socket),
    do: change(socket, id, &show(%{&1 | search_query: query}, socket.assigns.current_user))

  # ---- opening a file: a window of its own

  def handle_event("fm_preview_file", %{"url" => url, "window_id" => id} = params, socket) when url != "" do
    from = Enum.find(socket.assigns.windows, &(&1.id == id))
    item = from && Enum.find(from.current_items || [], &(to_string(&1.id) == params["item_id"]))
    name = if item, do: item.name, else: Path.basename(url)
    type = media_type(name)
    {width, height} = preview_size(type)
    z = socket.assigns.next_z_index

    preview = %{
      id: Ecto.UUID.generate(),
      app: "media_preview",
      title: "Preview: #{name}",
      x: 200,
      y: 100,
      width: width,
      height: height,
      minimized: false,
      maximized: false,
      z_index: z,
      media_url: url,
      media_type: type,
      file_name: name
    }

    {:noreply, socket |> assign(:windows, socket.assigns.windows ++ [preview]) |> assign(:next_z_index, z + 1)}
  end

  def handle_event("fm_preview_file", _params, socket), do: {:noreply, socket}

  # ---- changing what is there

  def handle_event("fm_delete_item", %{"path" => path, "window_id" => id} = params, socket) do
    user = socket.assigns.current_user

    cond do
      is_nil(user) -> :ok
      Files.my_files?(path) -> delete_from_drive(user, params["item_id"])
      true -> delete_from_public(path, user)
    end
    |> then(&answer(socket, id, &1))
  end

  # Sharing: private | link | public (Bacon8.Drive.set_visibility/3)
  def handle_event("fm_set_visibility", %{"window_id" => id, "item_id" => item, "visibility" => visibility}, socket) do
    case socket.assigns.current_user do
      nil -> {:error, :not_found}
      user -> Bacon8.Drive.set_visibility(user, item, visibility)
    end
    |> then(&answer(socket, id, &1))
  end

  # the page asks for the name (assets/js: prompt_folder_name) and sends fm_create_folder
  def handle_event("fm_new_folder", %{"window_id" => id}, socket),
    do: {:noreply, push_event(socket, "prompt_folder_name", %{window_id: id})}

  def handle_event("fm_create_folder", %{"window_id" => id, "name" => name}, socket) when name != "" do
    user = socket.assigns.current_user
    window = Enum.find(socket.assigns.windows, &(&1.id == id))

    if user && window do
      with true <- Files.my_files?(window.current_path) || {:error, :not_found},
           {:ok, parent} <- Files.drive_folder(user, window.current_path) do
        Bacon8.Drive.create_folder(user, parent, name)
      end
      |> then(&answer(socket, id, &1))
    else
      {:noreply, socket}
    end
  end

  def handle_event("fm_create_folder", _params, socket), do: {:noreply, socket}

  # ---- uploads: files start by themselves (auto_upload), and handle_progress/3 keeps each as it finishes

  def handle_event("fm_validate_upload", params, socket), do: {:noreply, assign(socket, :upload_window_id, params["window_id"])}
  def handle_event("fm_upload", %{"window_id" => id}, socket), do: {:noreply, refresh(socket, id)}

  @doc "An upload's progress: kept once it is done, in the folder its window shows."
  def handle_progress(:files, entry, socket) do
    with true <- entry.done?,
         id when not is_nil(id) <- socket.assigns[:upload_window_id],
         %{} = window <- Enum.find(socket.assigns.windows, &(&1.id == id)) do
      user = socket.assigns.current_user

      result =
        if Files.my_files?(window.current_path),
          do: upload_to_drive(socket, user, window.current_path, entry),
          else: upload_to_public(socket, user, window.current_path, entry)

      answer(socket, id, result)
    else
      _ -> {:noreply, socket}
    end
  end

  @doc "The window's folder read again, and how much of the person's storage is used."
  def refresh(socket, id) do
    user = socket.assigns.current_user
    {used, quota} = Files.storage(user)
    {:noreply, socket} = change(socket, id, &show(%{&1 | storage_used: used, storage_quota: quota}, user))
    socket
  end

  # ------------------------------------------------------------------ helpers

  # Their folder from last time, if it is still there. (Only their own files: what is shared may not be theirs to see any more.)
  defp kept_path(%{current_path: path}, user) when is_binary(path) and not is_nil(user) do
    if Files.my_files?(path) and match?({:ok, _}, Files.drive_folder(user, path)), do: path
  end

  defp kept_path(_, _), do: nil

  defp change(socket, id, fun) do
    windows = Enum.map(socket.assigns.windows, fn w -> if w.id == id and w.app == "file_manager", do: fun.(w), else: w end)
    {:noreply, assign(socket, :windows, windows)}
  end

  defp go(window, path, history, forward, socket) do
    show(
      %{
        window
        | current_path: path,
          breadcrumbs: Files.breadcrumbs(path),
          history: Enum.take(history, @remembered),
          forward_history: forward,
          search_query: "",
          selected_items: []
      },
      socket.assigns.current_user
    )
  end

  # The folder's items as the window is set to show them: its kind of file, its search, its order.
  defp show(window, user) do
    query = String.downcase(window.search_query)

    items =
      window.current_path
      |> Files.items(user)
      |> Files.of_type(window.filter_type)
      |> Enum.filter(&(query == "" or String.contains?(String.downcase(&1.name), query)))

    resort(%{window | current_items: items})
  end

  defp resort(window), do: %{window | current_items: Files.sort(window.current_items, window.sort_by, window.sort_order)}

  defp flip("asc"), do: "desc"
  defp flip(_), do: "asc"

  # The window as it is after a change, with what went wrong if it didn't work.
  defp answer(socket, id, result) do
    socket = refresh(socket, id)

    case result do
      :ok -> {:noreply, socket}
      {:ok, _} -> {:noreply, socket}
      {:error, message} when is_binary(message) -> {:noreply, put_flash(socket, :error, message)}
      {:error, reason} -> {:noreply, put_flash(socket, :error, drive_error(reason))}
    end
  end

  defp delete_from_drive(user, id) do
    with {:error, :not_found} <- Bacon8.Drive.delete_file(user, id), do: Bacon8.Drive.delete_folder(user, id)
  end

  defp delete_from_public(path, user) do
    real = Files.real_path(path, user)

    if real && Files.can_delete?(path, user) do
      case File.rm(real) do
        :ok ->
          :ok

        {:error, :enoent} ->
          :ok

        {:error, reason} ->
          Logger.warning("Failed to delete file: #{inspect(reason)}")
          {:error, "That file couldn't be deleted."}
      end
    else
      {:error, "You can't delete that."}
    end
  end

  defp upload_to_drive(socket, user, path, entry) do
    case Files.drive_folder(user, path) do
      {:ok, folder_id} ->
        consume_uploaded_entry(socket, entry, fn %{path: tmp} -> {:ok, Bacon8.Drive.add_file(user, folder_id, tmp, entry.client_name)} end)

      _ ->
        drop(socket, entry)
        {:error, "That folder no longer exists."}
    end
  end

  defp upload_to_public(socket, user, path, entry) do
    dest = Files.real_path(path, user)

    if dest && File.dir?(dest) && Files.can_write?(path, user) do
      case consume_uploaded_entry(socket, entry, &copy_upload(dest, &1.path, entry)) do
        :rejected -> {:error, "That file name or type isn't allowed."}
        _ -> :ok
      end
    else
      drop(socket, entry)
      {:error, "You can't upload files here."}
    end
  end

  defp drop(socket, entry), do: consume_uploaded_entry(socket, entry, fn _ -> {:ok, :dropped} end)

  defp copy_upload(dir, tmp, entry) do
    with name when is_binary(name) <- Bacon8.SafePath.filename(entry.client_name),
         false <- Bacon8.SafePath.active_content?(name),
         {:ok, dest} <- Bacon8.SafePath.resolve(dir, name) do
      File.cp!(tmp, dest)
      {:ok, dest}
    else
      _ ->
        Logger.warning("Rejected upload #{inspect(entry.client_name)}: unsafe name or type")
        {:ok, :rejected}
    end
  end

  defp drive_error(:too_large), do: "That file is larger than your account's upload limit."
  defp drive_error(:quota_exceeded), do: "Not enough storage space. Free up space or choose a larger storage tier."
  defp drive_error(:locked), do: "Your files are locked while your account is restricted."
  defp drive_error(:no_storage), do: "Your account type can't store files."
  defp drive_error(:account_inactive), do: "Your account is not active."
  defp drive_error(:file_type_not_allowed), do: "HTML, SVG and script files can't be uploaded."
  defp drive_error({:invalid_name, msg}), do: "Invalid name: #{msg}."
  defp drive_error(:not_found), do: "That item no longer exists."
  defp drive_error(:cannot_move_into_itself), do: "A folder can't be moved into itself."

  defp drive_error(%Ecto.Changeset{errors: [{field, {msg, _}} | _]}), do: "#{Phoenix.Naming.humanize(field)} #{msg}."
  defp drive_error(%Ecto.Changeset{}), do: "That couldn't be saved."

  defp drive_error(other) do
    Logger.warning("Drive operation failed: #{inspect(other)}")
    "Something went wrong. Please try again."
  end

  defp media_type(name) do
    ext = name |> Path.extname() |> String.downcase()

    cond do
      ext in ~w(.mp3 .wav .ogg .flac .aac .m4a .wma) -> :audio
      ext in ~w(.mp4 .webm .mov .avi .mkv .m4v .ogv .wmv) -> :video
      ext in ~w(.jpg .jpeg .png .gif .webp .svg .bmp .ico) -> :image
      ext == ".pdf" -> :pdf
      ext in ~w(.txt .md .json .xml .html .css .js .ex .exs) -> :text
      true -> :other
    end
  end

  defp preview_size(:image), do: {800, 600}
  defp preview_size(:video), do: {854, 530}
  defp preview_size(:audio), do: {400, 200}
  defp preview_size(:pdf), do: {800, 700}
  defp preview_size(_), do: {600, 400}
end
