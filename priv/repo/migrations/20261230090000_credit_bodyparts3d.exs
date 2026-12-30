defmodule Bacon8.Repo.Migrations.CreditBodyparts3d do
  use Ecto.Migration

  # Adds a "Bones" section to the Credits page (/pages/credits) for BodyParts3D, whose bones the
  # skeletons, liches and trophies of Bacon World and Tears of Babylon are made from (CC BY 4.0:
  # the credit must be given). As 20261023000000_credit_cc0_textures: it only appends a row, when
  # the page exists and doesn't mention BodyParts3D yet. `down` changes nothing.

  @html """
  <h2>Bones</h2>
  <p>The bones of the skeletons, liches and trophies: <a href="https://dbarchive.biosciencedbc.jp/en/bodyparts3d/lic.html">BodyParts3D</a>, © The Database Center for Life Science, licensed under <a href="https://creativecommons.org/licenses/by/4.0/">CC Attribution 4.0 International</a>. We fitted them to our characters, made them lighter and painted them.</p>
  """

  def up do
    # `content` is a text column holding the page builder's JSON (rows > columns > blocks).
    %{rows: rows} = repo().query!("SELECT id, content FROM pages WHERE slug = 'credits'")

    for [id, raw] <- rows, is_binary(raw), not String.contains?(raw, "BodyParts3D"),
        {:ok, %{} = content} <- [Jason.decode(raw)] do
      row = %{"columns" => [%{"width" => "full", "blocks" => [%{"type" => "text", "content" => @html}]}]}
      updated = Map.update(content, "rows", [row], fn r when is_list(r) -> r ++ [row]; _ -> [row] end)
      repo().query!("UPDATE pages SET content = $2, updated_at = NOW() WHERE id = $1", [id, Jason.encode!(updated)])
    end
  end

  def down, do: :ok
end
