defmodule Bacon8.RefundsPageTest do
  # What 20270102100000_finish_refunds_page takes out of the refunds page as it was seeded, and that it touches nothing else.
  use ExUnit.Case, async: true

  @dir Path.expand("../../priv/repo/migrations", __DIR__)

  setup_all do
    # (the migrations aren't compiled with the app)
    unless Code.ensure_loaded?(Bacon8.Repo.Migrations.FinishRefundsPage), do: Code.require_file("20270102100000_finish_refunds_page.exs", @dir)
    :ok
  end

  test "the notice and the gaps go, the rest stays word for word" do
    seed = File.read!(Path.join(@dir, "20261021000000_add_legal_placeholder_pages.exs"))
    [_, draft] = Regex.run(~r/@draft """\n(.*?)"""/s, seed)
    [_, page] = Regex.run(~r/\{"refunds",.*?"""\n(.*?)"""\}/s, seed)
    block = %{"type" => "html", "data" => %{"html" => draft <> page}, "n" => 3}
    done = apply(Bacon8.Repo.Migrations.FinishRefundsPage, :finish, [%{"rows" => [%{"columns" => [[block]]}]}])
    html = done["rows"] |> hd() |> Map.fetch!("columns") |> hd() |> hd() |> get_in(["data", "html"])

    for gone <- ["Draft", "LAWYER", "[TIME]", "reviewed"], do: refute(html =~ gone, gone)
    for kept <- ["<h2>All sales are final</h2>", "where the law requires it.</p>", "after an hour, contact", "most problems are quicker to fix directly"], do: assert(html =~ kept, kept)
    # what somebody wrote since is theirs
    assert apply(Bacon8.Repo.Migrations.FinishRefundsPage, :finish, ["<p>No refunds. [sic]</p>"]) == "<p>No refunds. [sic]</p>"
  end
end
