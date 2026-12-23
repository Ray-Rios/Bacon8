defmodule Bacon8Web.DesktopLive.Files do
  @moduledoc """
  What the desktop's file manager lists: a person's own files (`/my-files`, kept by `Bacon8.Drive`) and the shared folder on
  the disk (`/public`, staff write to it). Paths come from the browser, so every one that reaches the disk goes through
  `Bacon8.SafePath`. `Bacon8Web.DesktopLive.FileManager` is the window over it.
  """

  def my_files?("/my-files"), do: true
  def my_files?("/my-files/" <> _), do: true
  def my_files?(_), do: false

  # "/my-files/Photos/2026" -> {:ok, folder_id}; "/my-files" -> {:ok, nil}
  def drive_folder(user, path) do
    segments =
      path
      |> String.replace_prefix("/my-files", "")
      |> String.split("/", trim: true)

    Bacon8.Drive.resolve_path(user, segments)
  end

  def storage(nil), do: {0, 0}

  def storage(user) do
    summary = Bacon8.Drive.summary(user)
    {summary.bytes_used, summary.quota_bytes}
  end

  defp drive_items(user, path) do
    base = String.trim_trailing(path, "/")

    with {:ok, folder_id} <- drive_folder(user, path),
         {:ok, %{folders: folders, files: files}} <- Bacon8.Drive.list_folder(user, folder_id) do
      Enum.map(folders, &drive_folder_item(&1, base)) ++ Enum.map(files, &drive_file_item(&1, base))
    else
      _ -> []
    end
  end

  defp drive_folder_item(folder, base) do
    modified = DateTime.to_naive(folder.updated_at)

    %{
      id: folder.id,
      name: folder.name,
      type: "folder",
      type_label: "Folder",
      icon: icon(folder.name, true),
      path: base <> "/" <> folder.name,
      url: nil,
      size: 0,
      size_formatted: "—",
      modified: modified,
      modified_formatted: format_modified(NaiveDateTime.to_erl(modified)),
      extension: ""
    }
  end

  defp drive_file_item(file, base) do
    modified = DateTime.to_naive(file.updated_at)

    %{
      id: file.id,
      name: file.name,
      type: "file",
      type_label: type_label(file.name, false),
      icon: icon(file.name, false),
      path: base <> "/" <> file.name,
      url: "/files/" <> file.id,
      size: file.size,
      size_formatted: format_size(file.size),
      modified: modified,
      modified_formatted: format_modified(NaiveDateTime.to_erl(modified)),
      extension: file.name |> Path.extname() |> String.downcase(),
      visibility: file.visibility,
      share_url: share_url(file)
    }
  end

  defp share_url(%{visibility: "link", share_token: token}) when is_binary(token),
    do: Bacon8Web.Endpoint.url() <> "/s/" <> token

  defp share_url(%{visibility: "public", id: id}), do: Bacon8Web.Endpoint.url() <> "/files/" <> id
  defp share_url(_), do: nil

  defp format_size(size) do
    cond do
      size < 1024 -> "#{size} B"
      size < 1024 * 1024 -> "#{Float.round(size / 1024, 1)} KB"
      size < 1024 * 1024 * 1024 -> "#{Float.round(size / (1024 * 1024), 1)} MB"
      true -> "#{Float.round(size / (1024 * 1024 * 1024), 1)} GB"
    end
  end

  defp uploads_root do
    cond do
      File.exists?("/app/uploads") -> "/app/uploads"
      File.exists?("uploads") -> Path.expand("uploads")
      true -> Application.app_dir(:bacon8, "priv/static/uploads")
    end
  end

  @doc "What a folder holds, unsorted. The root holds nothing: the sidebar is the way round it."
  def items(path, user) do
    case path do
      "/" ->
        # Root shows nothing - use sidebar navigation
        []

      "/my-files" <> _ ->
        if user && my_files?(path), do: drive_items(user, path), else: []

      "/public" ->
        dir = Path.join(uploads_root(), "public")
        unless File.exists?(dir), do: File.mkdir_p!(dir)
        contents(dir, path)

      "/public/" <> subpath ->
        dir = Bacon8.SafePath.resolve!(Path.join(uploads_root(), "public"), subpath)
        if dir && File.dir?(dir), do: contents(dir, path), else: []

      _ ->
        []
    end
  end

  defp contents(real_path, virtual_base) do
    case File.ls(real_path) do
      {:ok, files} ->
        files
        |> Enum.map(fn filename ->
          full_path = Path.join(real_path, filename)

          case File.stat(full_path) do
            {:ok, stat} ->
              is_folder = stat.type == :directory
              ext = if is_folder, do: "", else: Path.extname(filename) |> String.downcase()

              virtual_path = Path.join(virtual_base, filename)

              # Build URL for files
              url = unless is_folder do
                cond do
                  String.starts_with?(virtual_base, "/public") ->
                    String.replace(virtual_path, "/public", "/uploads/public")
                  true ->
                    nil
                end
              end

              %{
                id: Base.encode64(virtual_path),
                name: filename,
                type: if(is_folder, do: "folder", else: "file"),
                type_label: type_label(filename, is_folder),
                icon: icon(filename, is_folder),
                path: virtual_path,
                url: url,
                size: stat.size,
                size_formatted: if(is_folder, do: "—", else: format_size(stat.size)),
                modified: stat.mtime |> NaiveDateTime.from_erl!(),
                modified_formatted: format_modified(stat.mtime),
                extension: ext
              }
            {:error, _} ->
              nil
          end
        end)
        |> Enum.reject(&is_nil/1)

      {:error, _} ->
        []
    end
  end

  def parent(path) do
    case path do
      "/" -> "/"
      "/my-files" -> "/"
      "/public" -> "/"
      _ ->
        parent = Path.dirname(path)
        if parent in ["", "/"], do: "/", else: parent
    end
  end

  @doc "Where a path is on the disk, or nil if this person has no such place."
  def real_path(path, user) do
    base_path = uploads_root()

    # `path` is client-supplied; SafePath keeps `/my-files/../../x` inside the drive.
    case path do
      "/my-files" ->
        if user, do: Path.join([base_path, "users", "#{user.id}"]), else: nil

      "/public" ->
        Path.join(base_path, "public")

      "/public/" <> subpath ->
        Bacon8.SafePath.resolve!(Path.join(base_path, "public"), subpath)

      "/my-files/" <> subpath ->
        if user,
          do: Bacon8.SafePath.resolve!(Path.join([base_path, "users", "#{user.id}"]), subpath),
          else: nil

      _ ->
        nil
    end
  end

  def can_write?(path, user) when is_binary(path) do
    cond do
      is_nil(user) -> false
      path == "/my-files" or String.starts_with?(path, "/my-files/") -> true
      path == "/public" or String.starts_with?(path, "/public/") -> user.role in ["admin", "gm"]
      true -> false
    end
  end

  def can_write?(_, _), do: false

  def breadcrumbs(path) do
    case path do
      "/" -> []
      "/my-files" -> [%{name: "My Files", path: "/my-files"}]
      "/public" -> [%{name: "Public", path: "/public"}]
      _ ->
        parts = String.split(path, "/", trim: true)

        parts
        |> Enum.with_index()
        |> Enum.map(fn {part, idx} ->
          accumulated = "/" <> Enum.join(Enum.take(parts, idx + 1), "/")

          # Rename first segment for display
          display_name = case {idx, part} do
            {0, "my-files"} -> "My Files"
            {0, "public"} -> "Public"
            _ -> part
          end

          %{name: display_name, path: accumulated}
        end)
    end
  end

  def sort(items, sort_by, order) do
    # Always put folders first
    {folders, files} = Enum.split_with(items, &(&1.type == "folder"))

    sorter = case sort_by do
      "name" -> &String.downcase(&1.name)
      "size" -> &(&1.size || 0)
      "type" -> &(&1.extension || "")
      "modified" -> &(&1.modified)
      _ -> &String.downcase(&1.name)
    end

    sorted_folders = Enum.sort_by(folders, sorter)
    sorted_files = Enum.sort_by(files, sorter)

    if order == "desc" do
      Enum.reverse(sorted_folders) ++ Enum.reverse(sorted_files)
    else
      sorted_folders ++ sorted_files
    end
  end

  def of_type(items, type) do
    case type do
      "all" ->
        items
      "images" ->
        Enum.filter(items, &(&1.type == "folder" || &1.extension in ~w(.jpg .jpeg .png .gif .webp .svg .bmp)))
      "documents" ->
        Enum.filter(items, &(&1.type == "folder" || &1.extension in ~w(.pdf .doc .docx .txt .md .rtf .odt)))
      "audio" ->
        Enum.filter(items, &(&1.type == "folder" || &1.extension in ~w(.mp3 .wav .ogg .flac .aac .m4a)))
      "video" ->
        Enum.filter(items, &(&1.type == "folder" || &1.extension in ~w(.mp4 .avi .mov .mkv .webm .wmv)))
      _ ->
        items
    end
  end

  def can_delete?(path, user) do
    cond do
      not is_binary(path) -> false
      # Belt and braces: real_path/2 already confines the path,
      # but never authorise anything with a parent-directory segment.
      ".." in Path.split(path) -> false
      # Can't delete root paths
      path in ["/", "/my-files", "/public"] -> false
      # User can delete their own files
      String.starts_with?(path, "/my-files") && user -> true
      # Admins can delete public files
      String.starts_with?(path, "/public") && user && user.role in ["admin", "gm"] -> true
      # Otherwise no
      true -> false
    end
  end

  defp type_label(_filename, true), do: "Folder"
  defp type_label(filename, false) do
    ext = Path.extname(filename) |> String.downcase() |> String.trim_leading(".")
    case ext do
      "" -> "File"
      "jpg" -> "JPEG Image"
      "jpeg" -> "JPEG Image"
      "png" -> "PNG Image"
      "gif" -> "GIF Image"
      "webp" -> "WebP Image"
      "svg" -> "SVG Image"
      "pdf" -> "PDF Document"
      "doc" -> "Word Document"
      "docx" -> "Word Document"
      "txt" -> "Text File"
      "md" -> "Markdown File"
      "mp3" -> "MP3 Audio"
      "wav" -> "WAV Audio"
      "ogg" -> "OGG Audio"
      "mp4" -> "MP4 Video"
      "avi" -> "AVI Video"
      "mov" -> "MOV Video"
      "mkv" -> "MKV Video"
      "zip" -> "ZIP Archive"
      "rar" -> "RAR Archive"
      "7z" -> "7-Zip Archive"
      _ -> String.upcase(ext) <> " File"
    end
  end

  defp icon(_name, true), do: "📁"
  defp icon(name, false) do
    ext = Path.extname(name) |> String.downcase()
    case ext do
      ".jpg" -> "🖼️"
      ".jpeg" -> "🖼️"
      ".png" -> "🖼️"
      ".gif" -> "🖼️"
      ".webp" -> "🖼️"
      ".svg" -> "🖼️"
      ".bmp" -> "🖼️"
      ".pdf" -> "📕"
      ".doc" -> "📝"
      ".docx" -> "📝"
      ".txt" -> "📄"
      ".md" -> "📄"
      ".mp3" -> "🎵"
      ".wav" -> "🎵"
      ".ogg" -> "🎵"
      ".flac" -> "🎵"
      ".mp4" -> "🎬"
      ".avi" -> "🎬"
      ".mov" -> "🎬"
      ".mkv" -> "🎬"
      ".webm" -> "🎬"
      ".zip" -> "📦"
      ".rar" -> "📦"
      ".7z" -> "📦"
      ".tar" -> "📦"
      ".gz" -> "📦"
      ".js" -> "📜"
      ".ts" -> "📜"
      ".html" -> "🌐"
      ".css" -> "🎨"
      ".json" -> "📋"
      ".xml" -> "📋"
      _ -> "📄"
    end
  end

  defp format_modified(erl_datetime) do
    case NaiveDateTime.from_erl(erl_datetime) do
      {:ok, dt} ->
        now = NaiveDateTime.utc_now()
        diff_days = NaiveDateTime.diff(now, dt, :day)

        cond do
          diff_days == 0 ->
            "Today, #{Calendar.strftime(dt, "%I:%M %p")}"
          diff_days == 1 ->
            "Yesterday, #{Calendar.strftime(dt, "%I:%M %p")}"
          diff_days < 7 ->
            Calendar.strftime(dt, "%A, %I:%M %p")
          true ->
            Calendar.strftime(dt, "%b %d, %Y")
        end
      _ ->
        "Unknown"
    end
  end
end
