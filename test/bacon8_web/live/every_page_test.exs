defmodule Bacon8Web.EveryPageTest do
  @moduledoc """
  Every page of the site and its plugins opens: the first (plain) response, then the live
  connection. A page that only one person ever visits has nobody else to notice that a new
  Phoenix or LiveView version broke it (My Uploads, 2026: LiveView 1.1 refused the name of one
  of its assigns, and the page answered 500).

  Pages whose address needs an id or a slug are left to their own tests.
  """
  use Bacon8.DataCase, async: false

  import Phoenix.ConnTest
  import Phoenix.LiveViewTest
  import Bacon8.LiveHelpers

  @endpoint Bacon8Web.Endpoint

  setup do
    # a plugin's pages answer 404 while it is switched off
    for mod <- Bacon8.Plugins.installed(), do: {:ok, _} = Bacon8.Plugins.activate(mod.slug())

    # Bacon World, where it is installed, would read thousands of model files first
    Application.put_env(:bacon8, BaconWorld.Models, roots: [])

    on_exit(fn ->
      Application.delete_env(:bacon8, BaconWorld.Models)
      :persistent_term.erase({Bacon8.Plugins, :active})
    end)
  end

  defp pages do
    for %{plug: Phoenix.LiveView.Plug, verb: :get, path: path} <- Bacon8Web.Router.__routes__(),
        not String.contains?(path, [":", "*"]),
        uniq: true,
        do: path
  end

  test "there are pages to try" do
    assert "/games" in pages()
    assert "/profile/uploads" in pages()
    assert "/admin/security" in pages()
  end

  for role <- ~w(admin member visitor) do
    test "every page opens, or sends you elsewhere, for: #{role}" do
      user = if unquote(role) != "visitor", do: person(unquote(role))

      broken =
        for path <- pages(), problem = problem(user, path), do: {path, problem}

      assert broken == []
    end
  end

  # nil when the page opened or redirected; otherwise what it said.
  defp problem(user, path) do
    conn = if user, do: signed_in(user), else: build_conn()

    case live(conn, path) do
      {:ok, view, _html} ->
        # (what it sent itself in mount/handle_params is handled too)
        render(view)
        nil

      {:error, {kind, %{to: _}}} when kind in [:redirect, :live_redirect] ->
        nil

      other ->
        inspect(other, limit: 5)
    end
  rescue
    error -> Exception.message(error) |> String.slice(0, 300)
  catch
    :exit, reason -> inspect(reason, limit: 8) |> String.slice(0, 300)
  end
end
