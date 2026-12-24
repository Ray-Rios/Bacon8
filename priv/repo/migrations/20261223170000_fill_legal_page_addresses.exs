defmodule Bacon8.Repo.Migrations.FillLegalPageAddresses do
  use Ecto.Migration

  # The legal pages were seeded with a blank for each mail address
  # (20261021000000_add_legal_placeholder_pages). Only those blanks are replaced, so
  # whatever the owner has edited since stays, and nothing is published or unpublished.
  # Billing and privacy have no mailbox of their own: both go to support.
  # `down` changes nothing.

  @slugs ~w(terms privacy refunds copyright contact)

  @blanks [
    {"[SUPPORT EMAIL]", "support@bacon8.net"},
    {"[BILLING EMAIL]", "support@bacon8.net"},
    {"[PRIVACY EMAIL]", "support@bacon8.net"},
    {"[ABUSE EMAIL]", "abuse@bacon8.net"},
    {"[EMAIL, e.g. a legal@ alias]", "legal@bacon8.net"}
  ]

  def up do
    %{rows: rows} = repo().query!("SELECT id, content FROM pages WHERE slug = ANY($1)", [@slugs])

    # `content` is a text column holding the page builder's JSON (rows > columns > blocks).
    for [id, raw] <- rows, is_binary(raw), {:ok, content} <- [Jason.decode(raw)] do
      filled = fill(content)

      if filled != content do
        repo().query!("UPDATE pages SET content = $2, updated_at = NOW() WHERE id = $1", [id, Jason.encode!(filled)])
      end
    end
  end

  def down, do: :ok

  defp fill(%{} = map), do: Map.new(map, fn {k, v} -> {k, fill(v)} end)
  defp fill(list) when is_list(list), do: Enum.map(list, &fill/1)

  defp fill(text) when is_binary(text) do
    Enum.reduce(@blanks, text, fn {blank, address}, acc ->
      String.replace(acc, blank, ~s(<a href="mailto:#{address}">#{address}</a>))
    end)
  end

  defp fill(other), do: other
end
