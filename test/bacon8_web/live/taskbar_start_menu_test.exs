defmodule Bacon8Web.TaskbarStartMenuTest do
  # Suggestions & Bugs #1: the start menu listed Terminal, Calculator, Notepad, Media
  # Player and Settings, none of which did anything, and the taskbar pinned a second
  # File Explorer button next to the one already in the start menu.
  use Bacon8.DataCase, async: false

  import Phoenix.ConnTest
  import Phoenix.LiveViewTest
  import Bacon8.LiveHelpers

  @endpoint Bacon8Web.Endpoint

  test "the start menu offers the file manager once, and none of the removed apps" do
    {:ok, view, _html} = live(signed_in(person("member")), "/blog")

    html =
      view
      |> element("[aria-label='Start']")
      |> render_click()

    for removed <- ["Terminal", "Calculator", "Notepad", "Media Player", "Restart"] do
      refute html =~ removed, "start menu still offers #{removed}"
    end

    refute html =~ ">Settings<", "start menu still offers Settings"
    assert html =~ "Files"

    assert html |> String.split("phx-value-app=\"file_manager\"") |> length() == 2,
           "File Manager should be pinned in the start menu only, not also on the taskbar"
  end

  # 2026-10-28: on a phone the navbar has no room for the site's links, so the start menu is how
  # you get round, and visitors who aren't signed in get the taskbar too.
  test "the start menu lists the site's pages; Admin only for staff" do
    {:ok, view, _} = live(signed_in(person("member")), "/blog")
    html = view |> element("[aria-label='Start']") |> render_click()

    for path <- ["/", "/games", "/blog", "/profile", "/profile/security"], do: assert(html =~ ~s(href="#{path}"), "no link to #{path}")
    refute html =~ ">Admin<"

    {:ok, view, _} = live(signed_in(person("admin")), "/blog")
    html = view |> element("[aria-label='Start']") |> render_click()
    assert html =~ ">Admin<"
  end

  test "what active plugins add is in it, each address once, and visitors get nothing of a member's" do
    on_exit(fn -> :persistent_term.erase({Bacon8.Plugins, :active}) end)
    for slug <- ["bacon_store", "chat_channels", "feedback"], do: {:ok, _} = Bacon8.Plugins.activate(slug)

    apps = fn user -> user |> Bacon8.Desktop.Apps.sections() |> Enum.flat_map(&elem(&1, 1)) end
    paths = for %{path: p} <- apps.(person("member")), do: p
    for p <- ["/chat", "/store", "/store/library", "/store/orders", "/feedback"], do: assert(p in paths, "no #{p}")
    assert paths == Enum.uniq(paths)

    assert [{"Explore", guest}] = Bacon8.Desktop.Apps.sections(nil)
    refute Enum.any?(guest, &(&1.path =~ "profile" or &1.path == "/feedback"))
  end

  test "notifications and the calendar open from it, and it closes" do
    {:ok, view, _} = live(signed_in(person("member")), "/blog")

    for event <- ["toggle_notifications", "toggle_calendar"] do
      view |> element("[aria-label='Start']") |> render_click()
      view |> element("#start-menu-wrapper [phx-click=#{event}]") |> render_click()
      refute has_element?(view, "#start-menu-wrapper [phx-click=#{event}]")
    end

    assert has_element?(view, "#calendar-wrapper h3", "Calendar")
    refute has_element?(view, "#calendar-wrapper a[href='/admin/scheduler']"), "the admin's pages are offered to a member"
  end

  test "visitors get the taskbar, with the pages and Login and Register" do
    {:ok, _view, html} = live(build_conn(), "/blog")
    assert html =~ ~s(id="taskbar")
    assert html =~ ~s(id="guest-start-menu")
    for path <- ["/", "/games", "/blog", "/login", "/register"], do: assert(html =~ ~s(href="#{path}"), "no link to #{path}")
    refute html =~ ~s(href="/profile")
  end

  test "the start menu displays the user's gem balance under the avatar" do
    member = person("member")
    {:ok, view, _} = live(signed_in(member), "/blog")
    html = view |> element("[aria-label='Start']") |> render_click()

    assert html =~ ~s(id="start-menu-gems")
    assert html =~ "b8-gem"
  end

  describe "a desktop window" do
    defp with_file_manager do
      {:ok, view, _html} = live(signed_in(person("member")), "/blog")
      view |> element("[aria-label='Start']") |> render_click()
      view |> element("[phx-click=open_app][phx-value-app=file_manager]") |> render_click()
      view
    end

    test "comes back from its taskbar button after it was minimised" do
      view = with_file_manager()
      assert has_element?(view, ".desktop-window")

      view |> element(".desktop-window [phx-click=minimize_window]") |> render_click()
      refute has_element?(view, ".desktop-window")

      view |> element("#taskbar [phx-click=focus_window]") |> render_click()
      assert has_element?(view, ".desktop-window")
    end

    test "makes a folder and deletes it" do
      view = with_file_manager()
      [_, id] = Regex.run(~r/id="window-([^"]+)"/, render(view))

      # what the DesktopWindow hook sends, to the desktop component, once the name is typed
      view |> with_target("#bacon8-desktop") |> render_hook("fm_create_folder", %{"window_id" => id, "name" => "Holiday"})
      assert render(view) =~ "Holiday"

      view |> element("[phx-click=fm_delete_item]") |> render_click()
      refute render(view) =~ "Holiday"
    end
  end

  # LiveView listens for clicks on the window: a phx-click that stops its own click does nothing.
  test "no phx-click button stops its own click" do
    for file <- Path.wildcard("lib/**/*.{ex,heex}") ++ Path.wildcard("plugins/*/lib/**/*.{ex,heex}"),
        [tag] <- Regex.scan(~r/<\w[^<>]*(?:=>[^<>]*)*>/s, File.read!(file)),
        tag =~ "phx-click=" and tag =~ "stopPropagation" do
      flunk("#{file}: #{String.slice(tag, 0, 200)}")
    end
  end
end
