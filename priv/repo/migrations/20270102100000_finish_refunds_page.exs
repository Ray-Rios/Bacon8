defmodule Bacon8.Repo.Migrations.FinishRefundsPage do
  use Ecto.Migration

  # The refunds page is public (the store's checkout links to it) and still wore the draft notice and two gaps it was seeded with
  # (20261021000000_add_legal_placeholder_pages). The owner, 2027-01-01: take the notice off. Only those are changed, so whatever
  # was edited since stays. `down` changes nothing.

  @gaps [
    # the notice, whatever the page builder made of its white space and its style
    {~r/<div[^>]*>\s*<strong>\s*Draft\.?\s*<\/strong>.*?<\/div>\s*/s, ""},
    # "except where the law requires it." already says it
    {~r/\s*\[LAWYER:[^\]]*\]/s, ""},
    {~r/after\s+\[TIME\]/, "after an hour"}
  ]

  def up do
    %{rows: rows} = repo().query!("SELECT id, content FROM pages WHERE slug = 'refunds'")

    # `content` is a text column holding the page builder's JSON (rows > columns > blocks)
    for [id, raw] <- rows, is_binary(raw), {:ok, content} <- [Jason.decode(raw)], done = finish(content), done != content do
      repo().query!("UPDATE pages SET content = $2, updated_at = NOW() WHERE id = $1", [id, Jason.encode!(done)])
    end
  end

  def down, do: :ok

  @doc false
  def finish(%{} = map), do: Map.new(map, fn {k, v} -> {k, finish(v)} end)
  def finish(list) when is_list(list), do: Enum.map(list, &finish/1)
  def finish(text) when is_binary(text), do: Enum.reduce(@gaps, text, fn {gap, with_}, acc -> Regex.replace(gap, acc, with_) end)
  def finish(other), do: other
end
