defmodule Bacon8Web.DesktopFileManagerTest do
  @moduledoc "The desktop's windows, the file manager in them, and the taskbar's bell while a page is open."
  use Bacon8.DataCase, async: false

  import Phoenix.ConnTest
  import Phoenix.LiveViewTest
  import Bacon8.LiveHelpers

  @endpoint Bacon8Web.Endpoint

  setup do
    user = person("member")
    {:ok, view, _} = live(signed_in(user), "/blog")
    %{view: view, user: user}
  end

  # The desktop is a component of the page: its events go to it, and its windows are in it.
  defp event(view, name, params), do: view |> with_target("#bacon8-desktop") |> render_click(name, params)

  defp desktop(view) do
    %{components: {components, _, _}} = :sys.get_state(view.pid)
    Enum.find_value(components, fn {_cid, {mod, _id, assigns, _, _}} -> mod == Bacon8Web.DesktopLive && assigns end)
  end

  defp windows(view), do: desktop(view).windows
  defp window(view), do: hd(windows(view))
  defp names(view), do: Enum.map(window(view).current_items, & &1.name)

  defp open(view) do
    event(view, "open_app", %{"app" => "file_manager"})
    window(view).id
  end

  defp file(user, folder, name, text) do
    tmp = Path.join(System.tmp_dir!(), "fm_#{System.unique_integer([:positive])}")
    File.write!(tmp, text)
    {:ok, f} = Bacon8.Drive.add_file(user, folder, tmp, name)
    f
  end

  test "a window opens, moves, hides, comes back and closes", %{view: view} do
    id = open(view)
    assert %{app: "file_manager", current_path: "/my-files", minimized: false} = window(view)

    event(view, "update_window_layout", %{"window_id" => id, "x" => 12, "y" => 34, "width" => 640, "height" => 480})
    assert %{x: 12, y: 34, width: 640, height: 480} = window(view)
    event(view, "update_window_position", %{"window_id" => id, "x" => 50, "y" => "javascript:"})
    assert %{x: 50, y: 34, width: 640} = window(view)

    event(view, "minimize_window", %{"window_id" => id})
    assert window(view).minimized
    event(view, "focus_window", %{"window_id" => id})
    refute window(view).minimized
    event(view, "toggle_maximize", %{"window_id" => id})
    assert window(view).maximized

    event(view, "open_app", %{"app" => "terminal"})
    assert length(windows(view)) == 1
    event(view, "close_window", %{"window_id" => id})
    assert windows(view) == []
  end

  test "it opens again as it was left: place, size, folder and view", %{view: view, user: user} do
    id = open(view)
    event(view, "fm_create_folder", %{"window_id" => id, "name" => "Photos"})
    event(view, "fm_navigate_to", %{"window_id" => id, "path" => "/my-files/Photos"})
    event(view, "fm_set_view", %{"window_id" => id, "view" => "grid"})
    event(view, "update_window_layout", %{"window_id" => id, "x" => 12, "y" => 34.4, "width" => 640, "height" => 480})
    event(view, "close_window", %{"window_id" => id})

    {:ok, later, _} = live(signed_in(user), "/blog")
    assert windows(later) == []
    open(later)
    assert %{x: 12, y: 34, width: 640, height: 480, current_path: "/my-files/Photos", view_mode: "grid"} = window(later)

    # somebody else's is their own
    {:ok, other, _} = live(signed_in(person("member")), "/blog")
    open(other)
    assert %{x: 100, current_path: "/my-files", view_mode: "details"} = window(other)

    # a folder that is gone, and a place no window can have
    Bacon8.Desktop.save_window_layout(user.id, "file_manager", %{current_path: "/my-files/Gone"})
    event(later, "update_window_layout", %{"window_id" => window(later).id, "x" => -999_999})
    {:ok, again, _} = live(signed_in(user), "/blog")
    open(again)
    assert %{x: 12, current_path: "/my-files"} = window(again)
  end

  test "folders: made, gone into, up, back and forward", %{view: view, user: user} do
    id = open(view)
    event(view, "fm_create_folder", %{"window_id" => id, "name" => "Photos"})
    assert names(view) == ["Photos"]

    {:ok, folder} = Bacon8.Drive.resolve_path(user, ["Photos"])
    file(user, folder, "cat.png", "png")
    event(view, "fm_navigate_to", %{"window_id" => id, "path" => "/my-files/Photos"})
    assert names(view) == ["cat.png"]
    assert Enum.map(window(view).breadcrumbs, & &1.name) == ["My Files", "Photos"]

    event(view, "fm_navigate_up", %{"window_id" => id})
    assert window(view).current_path == "/my-files"
    event(view, "fm_navigate_back", %{"window_id" => id})
    assert window(view).current_path == "/my-files/Photos"
    event(view, "fm_navigate_forward", %{"window_id" => id})
    assert window(view).current_path == "/my-files"

    # a folder of the same name says why not, and nothing else changes
    html = event(view, "fm_create_folder", %{"window_id" => id, "name" => "Photos"})
    assert html =~ "Photos"
    assert names(view) == ["Photos"]
  end

  test "sorted, of one kind and searched, all at once, and still so when it is read again", %{view: view, user: user} do
    for {name, text} <- [{"b.png", "22"}, {"a.png", "1"}, {"c.png", "333"}, {"a.txt", "1"}], do: file(user, nil, name, text)
    id = open(view)
    assert names(view) == ["a.png", "a.txt", "b.png", "c.png"]

    event(view, "fm_filter_type", %{"window_id" => id, "type" => "images"})
    event(view, "fm_sort", %{"window_id" => id, "sort_by" => "size"})
    event(view, "fm_sort", %{"window_id" => id, "sort_by" => "size"})
    assert names(view) == ["c.png", "b.png", "a.png"]
    event(view, "fm_search", %{"window_id" => id, "value" => "A"})
    assert names(view) == ["a.png"]
    event(view, "fm_refresh", %{"window_id" => id})
    assert names(view) == ["a.png"]
  end

  test "a file is shared, opened and deleted", %{view: view, user: user} do
    f = file(user, nil, "notes.txt", "hello")
    id = open(view)

    event(view, "fm_set_visibility", %{"window_id" => id, "item_id" => f.id, "visibility" => "link"})
    assert %{visibility: "link", share_url: url} = hd(window(view).current_items)
    assert url =~ "/s/"

    event(view, "fm_preview_file", %{"window_id" => id, "url" => "/files/#{f.id}", "item_id" => f.id})
    assert %{app: "media_preview", media_type: :text, file_name: "notes.txt"} = List.last(windows(view))

    event(view, "fm_delete_item", %{"window_id" => id, "path" => "/my-files/notes.txt", "item_id" => f.id})
    assert names(view) == []
  end

  test "somebody else's file isn't theirs to share or delete", %{view: view} do
    other = person("member")
    f = file(other, nil, "mine.txt", "hello")
    id = open(view)

    event(view, "fm_delete_item", %{"window_id" => id, "path" => "/my-files/mine.txt", "item_id" => f.id})
    event(view, "fm_set_visibility", %{"window_id" => id, "item_id" => f.id, "visibility" => "public"})
    assert {:ok, %{files: [%{visibility: "private"}]}} = Bacon8.Drive.list_folder(other, nil)
  end

  test "a member can't write to the shared folder", %{view: view} do
    id = open(view)
    event(view, "fm_navigate_to", %{"window_id" => id, "path" => "/public"})
    assert window(view).current_path == "/public"
    event(view, "fm_delete_item", %{"window_id" => id, "path" => "/public/../../mix.exs"})
    assert File.exists?("mix.exs")
  end

  # The bell only counted what was there when the page opened, and a page with messages of its own stopped at this one.
  test "a notification reaches the bell of a page that is open", %{view: view, user: user} do
    before = desktop(view).unread_notification_count

    {:ok, _} =
      Bacon8.Notifications.create_notification(%{user_id: user.id, type: "mention", title: "Hey", content: "You were mentioned"})

    render(view)
    assert desktop(view).unread_notification_count == before + 1
    assert Process.alive?(view.pid)
    assert Enum.any?(desktop(view).mention_notifications, &(&1.content == "You were mentioned"))
  end
end
