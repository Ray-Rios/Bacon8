defmodule Bacon8Web.AuthRegisterTest do
  # A sign-up the site refuses must say why, not crash the form (the page just reset, 2026-10-28).
  use Bacon8.DataCase, async: false

  import Phoenix.ConnTest
  import Phoenix.LiveViewTest
  import Bacon8.LiveHelpers

  @endpoint Bacon8Web.Endpoint

  defp submit(view, email, name, adult \\ "true") do
    view
    |> form("form", user: Map.merge(%{"email" => email, "name" => name, "password" => "a-Long-password-1"}, if(adult, do: %{"adult" => adult}, else: %{})))
    |> render_submit()
  end

  test "the box \"I am 18 or older\" is on the sign-up form only, and without it there is no account" do
    {:ok, view, html} = live(build_conn(), "/register")
    assert html =~ "I am 18 or older"
    {:ok, _, login} = live(build_conn(), "/login")
    refute login =~ "I am 18 or older"

    email = "young-#{System.unique_integer([:positive])}@example.com"
    assert submit(view, email, "young#{System.unique_integer([:positive])}", nil) =~ "18 or older to make an account"
    assert Bacon8.Accounts.get_user_by_email(email) == nil

    submit(view, email, "young#{System.unique_integer([:positive])}")
    assert %{adult_confirmed_at: %DateTime{}, role: _} = Bacon8.Accounts.get_user_by_email(email)
  end

  test "an email already in use is reported" do
    taken = person("member")
    {:ok, view, _} = live(build_conn(), "/register")

    html = submit(view, taken.email, "someone_new")

    assert Process.alive?(view.pid)
    assert html =~ "already exists"
  end

  test "a user name already in use is reported" do
    taken = person("member")
    {:ok, view, _} = live(build_conn(), "/register")

    html = submit(view, "fresh-#{System.unique_integer([:positive])}@example.com", taken.name)

    assert Process.alive?(view.pid)
    assert html =~ "already taken"
  end
end
