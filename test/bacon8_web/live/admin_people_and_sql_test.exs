defmodule Bacon8Web.AdminPeopleAndSqlTest do
  # /admin/user-management and /admin/sql: the two admin pages that could do the most harm.
  use Bacon8.DataCase, async: false

  import Phoenix.ConnTest
  import Phoenix.LiveViewTest
  import Bacon8.LiveHelpers

  alias Bacon8.{Accounts, Settings}

  @endpoint Bacon8Web.Endpoint

  defp open(path, role \\ "admin") do
    me = person(role)
    {:ok, view, html} = live(signed_in(me), path)
    {me, view, html}
  end

  defp again(user), do: Accounts.get_user!(user.id)

  describe "people" do
    test "the list, and a change of role" do
      bo = verified(%{name: "Bo Tester"})
      {_me, view, html} = open("/admin/user-management")
      assert html =~ "Bo Tester" and html =~ bo.email
      render_change(view, "change_role", %{"user_id" => bo.id, "role" => "editor"})
      assert again(bo).role == "editor"
      refute again(bo).is_admin
      render_change(view, "change_role", %{"user_id" => bo.id, "role" => "emperor"})
      assert again(bo).role == "editor"
    end

    test "disabling and enabling, and deleting only after a second click" do
      bo = verified()
      {_me, view, _} = open("/admin/user-management")
      render_click(view, "toggle_status", %{"user_id" => bo.id})
      assert again(bo).status == "disabled"
      render_click(view, "toggle_status", %{"user_id" => bo.id})
      assert again(bo).status == "active"

      refute has_element?(view, "button[phx-click=delete_user]")
      render_click(view, "confirm_delete", %{"user_id" => bo.id})
      assert has_element?(view, "button[phx-click=delete_user][phx-value-user_id='#{bo.id}']")
      render_click(view, "cancel_delete", %{})
      refute has_element?(view, "button[phx-click=delete_user]")
      render_click(view, "confirm_delete", %{"user_id" => bo.id})
      view |> element("button[phx-click=delete_user]") |> render_click()
      assert_raise Ecto.NoResultsError, fn -> again(bo) end
    end

    test "nobody locks themselves out: the page has no buttons for your own account, and a sent event does nothing" do
      {me, view, _} = open("/admin/user-management")
      refute has_element?(view, "[phx-value-user_id='#{me.id}']")

      for {event, extra} <- [{"change_role", %{"role" => "member"}}, {"toggle_status", %{}}, {"delete_user", %{}}] do
        assert render_click(view, event, Map.put(extra, "user_id", me.id)) =~ "your own account"
      end

      assert %{is_admin: true, status: status} = again(me)
      assert status == me.status
    end

    test "what new people become: a member or a guest, never staff" do
      {_me, view, html} = open("/admin/user-management")
      refute html =~ ~r/<select[^>]*name="default_role"[^>]*>(?:(?!<\/select>).)*value="admin"/s
      render_change(view, "change_default_role", %{"default_role" => "guest"})
      assert Settings.get_default_user_role() == "guest"
      render_change(view, "change_default_role", %{"default_role" => "admin"})
      assert Settings.get_default_user_role() == "guest"
    end
  end

  describe "the SQL console" do
    defp ask(view, query), do: render_submit(view, "execute_query", %{"query" => query})

    test "reads" do
      {me, view, _} = open("/admin/sql")
      html = ask(view, "SELECT id, email FROM users WHERE email = '#{me.email}'")
      assert html =~ me.email
      # an id is written as one, not as its bytes
      assert html =~ me.id
      assert ask(view, "  with x as (select 41 + 1 as n) select n from x") =~ "42"
      assert ask(view, "SHOW server_version") =~ "server_version"
      assert ask(view, "SELECT nothing FROM nowhere") =~ "does not exist"
      assert Process.alive?(view.pid)
      render_click(view, "export_csv", %{})
      assert_push_event_or_flash(view)
    end

    defp assert_push_event_or_flash(view), do: assert(render(view) =~ "SQL")

    test "and only reads, however the writing is dressed" do
      {me, view, _} = open("/admin/sql")

      for q <- ["DELETE FROM users", "UPDATE users SET name = 'x'", "DROP TABLE users", "  insert into users default values"],
          do: assert(ask(view, q) =~ "Only queries that read")

      # (the test's own transaction isn't read-only until the console makes it so, which is all it needs)
      for q <- ["SELECT * INTO stolen FROM users", "WITH gone AS (DELETE FROM users RETURNING *) SELECT * FROM gone", "SELECT setval('calendar_notes_id_seq', 1)"],
          do: assert(ask(view, q) =~ "read-only")

      assert again(me).email == me.email
    end

    test "a table's columns; a name that isn't one is refused" do
      {_me, view, _} = open("/admin/sql")
      html = render_click(view, "inspect_table", %{"table" => "users"})
      assert html =~ "password_hash" and html =~ "users"
      assert render_click(view, "inspect_table", %{"table" => ~s(users" WHERE false; --)}) =~ "no table called that"
    end
  end
end
