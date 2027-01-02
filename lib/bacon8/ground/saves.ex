defmodule Bacon8.Ground.Saves do
  @autos 5
  @moduledoc """
  Whole grounds of any game's zones, kept under a name (2027-01-02, the owner: "There also needs to be a way to save the zone changes made in
  landscape mode so that the zone can preserved, exported to world-creator, and reimported"). Table `game_grounds`.

  A save has the heights as they are, with everything landscape mode did to them, the paint and the water (`Bacon8.Landscape`): it needs
  nothing else to be that zone again, whatever became of the ground it was taken from. 3 to 5 MB for a zone of 2049 points a side.

    * `keep/4` writes one; `list/2` and `get/1` say what there is (without the heavy parts); `grid/1`, `paint/1` and `water/1` give them back.
    * `auto/3`: kept by itself, before a ground that was changed is replaced. The last #{@autos} of a zone stay.
    * What a game does with one (make it the zone's ground again) is the game's own: `BaconWorld.WorldEditor.restore/3` for Bacon World.

  Heights are kept to the centimetre where the zone's lowest and highest point are less than 655 m apart, and to a 65,535th of that
  otherwise; as the differences from point to point, which pack five times as small.
  """

  import Bitwise
  import Ecto.Query
  alias Bacon8.GamesRepo
  alias Bacon8.Ground.{Files, Save}

  @light ~w(id game_slug zone kind name who by made samples size_m x0 z0 lo hi step sea inserted_at updated_at)a

  @doc """
  Keeps a ground. `ground`: `%{grid, size_m, x0, z0, sea, paint, water}`, `paint` a byte a point and `water` a little-endian uint16 a point
  (`Bacon8.Landscape.layers/4`) or nil. `about`: `:name`, and when known `:kind`, `:who`, `:by`, `:made`. `{:ok, save}` or `{:error, text}`.
  """
  def keep(game, zone, %{grid: %{n: n} = grid} = ground, about) do
    {lo, hi} = Files.range(grid)
    lo = Float.floor(lo * 1.0, 2)
    step = max(0.01, Float.ceil((hi - lo) / 65_535, 6))

    save = %Save{
      game_slug: game, zone: zone, kind: about[:kind] || "save", who: about[:who], by: about[:by], made: about[:made] || %{}, samples: n,
      size_m: ground.size_m * 1.0, x0: ground.x0 * 1.0, z0: ground.z0 * 1.0, lo: lo, hi: hi * 1.0, step: step, sea: ground[:sea] && ground.sea * 1.0,
      heights: pack(grid, lo, step), paint: ground[:paint] && :zlib.compress(ground.paint), water: ground[:water] && :zlib.compress(ground.water),
      preview: Files.preview_png(grid, 192, lo, hi, ground[:sea], ground.size_m / (n - 1))
    }

    case save |> Save.name_changeset(about[:name] || "") |> GamesRepo.insert(timeout: 60_000) do
      {:ok, save} -> {:ok, light(save)}
      {:error, _} -> {:error, "A name of 1 to 60 characters."}
    end
  end

  @doc "As `keep/4`, by itself; the oldest of a zone go."
  def auto(game, zone, ground, name, made \\ %{}) do
    with {:ok, save} <- keep(game, zone, ground, name: name, kind: "auto", made: made) do
      last = GamesRepo.one(from s in Save, where: s.game_slug == ^game and s.zone == ^zone and s.kind == "auto", order_by: [desc: s.id], offset: @autos, limit: 1, select: s.id)
      if last, do: GamesRepo.delete_all(from s in Save, where: s.game_slug == ^game and s.zone == ^zone and s.kind == "auto" and s.id <= ^last)
      {:ok, save}
    end
  end

  @doc "A zone's saves, newest first, without what weighs."
  def list(game, zone), do: GamesRepo.all(from s in Save, where: s.game_slug == ^game and s.zone == ^zone and s.kind in ["save", "auto"], order_by: [desc: s.id], select: struct(s, ^@light))

  @doc "How many saves each zone has: `%{zone => number}`."
  def counts(game), do: GamesRepo.all(from s in Save, where: s.game_slug == ^game and s.kind in ["save", "auto"], group_by: s.zone, select: {s.zone, count(s.id)}) |> Map.new()

  @doc "One, without what weighs, or nil."
  def get(game, id) do
    with {id, ""} <- Integer.parse(to_string(id)), do: GamesRepo.one(from s in Save, where: s.game_slug == ^game and s.id == ^id, select: struct(s, ^@light)), else: (_ -> nil)
  end

  defp light(save), do: %{save | heights: nil, paint: nil, water: nil, preview: nil}

  def rename(%Save{} = save, name) do
    case save |> Save.name_changeset(name) |> Ecto.Changeset.put_change(:kind, "save") |> GamesRepo.update() do
      {:ok, save} -> {:ok, save}
      _ -> {:error, "A name of 1 to 60 characters."}
    end
  end

  def delete(%Save{id: id}) do
    GamesRepo.delete_all(from s in Save, where: s.id == ^id)
    :ok
  end

  @doc "Everything kept of a zone that is no more, its ground too."
  def delete_all(game, zone) do
    GamesRepo.delete_all(from s in Save, where: s.game_slug == ^game and s.zone == ^zone)
    :ok
  end

  # ---------------------------------------------------------------- what weighs

  defp field(%Save{id: id}, field), do: GamesRepo.one(from(s in Save, where: s.id == ^id, select: field(s, ^field)), timeout: 60_000)

  @doc "A small picture of it (PNG)."
  def preview(%Save{} = save), do: field(save, :preview)

  @doc "Its paint, a byte a point, or nil."
  def paint(%Save{} = save), do: if(b = field(save, :paint), do: :zlib.uncompress(b))

  @doc "Its water, a little-endian uint16 a point (`Bacon8.Landscape.Tools.level/1`), or nil."
  def water(%Save{} = save), do: if(b = field(save, :water), do: :zlib.uncompress(b))

  @doc "Its heights (m), a grid of `Bacon8.Ground.Files`."
  def grid(%Save{samples: n, lo: lo, step: step} = save) do
    case field(save, :heights) do
      nil -> nil
      b -> Files.build(n, rows(:zlib.uncompress(b), n, fn ks -> for k <- ks, do: lo + k * step end))
    end
  end

  @doc "Its heights as little-endian uint16: metres are `lo + k * step`. What a game fetches."
  def counted(%Save{samples: n} = save) do
    read = rows(:zlib.uncompress(field(save, :heights)), n, fn ks -> for k <- ks, into: <<>>, do: <<k::little-16>> end)
    IO.iodata_to_binary(for j <- 0..(n - 1), do: read.(j))
  end

  @doc """
  A ground for a game to fetch, all little-endian: `"GRND"`, `uint32` the points a side, then as 32-bit floats the lowest height (m), the
  metres a step is, the zone's width and the place of its first point (x, z), all 28 bytes; then the heights as uint16 steps, row by row from
  the north, deflated (zlib).
  """
  def file(%Save{} = s) do
    [<<"GRND", s.samples::little-32, s.lo::little-float-32, s.step::little-float-32, s.size_m::little-float-32, s.x0::little-float-32, s.z0::little-float-32>>, :zlib.compress(counted(s))]
    |> IO.iodata_to_binary()
  end

  @doc """
  A ground that ships with a plugin: the same 28 bytes, with the heights packed as they are here (the differences, high bytes and then low
  ones, deflated), which is a third of the size. `%{grid, size_m, x0, z0}`.
  """
  def shipped(path) do
    <<"GRND", n::little-32, lo::little-float-32, step::little-float-32, size::little-float-32, x0::little-float-32, z0::little-float-32, packed::binary>> = File.read!(path)
    %{grid: Files.build(n, rows(:zlib.uncompress(packed), n, fn ks -> for k <- ks, do: lo + k * step end)), size_m: size, x0: x0, z0: z0}
  end

  # ---------------------------------------------------------------- how heights are packed: the change from the point before it, less the same
  # change a row further north; the high bytes of all, then the low ones

  @doc false
  def pack(%{n: n} = grid, lo, step) do
    {his, los, _} =
      Enum.reduce(0..(n - 1), {[], [], nil}, fn j, {his, los, above} ->
        if rem(j, 128) == 127, do: :erlang.garbage_collect()
        k = for h <- Files.row(grid, j), do: round((h - lo) / step) |> max(0) |> min(65_535)
        d = [hd(k) | Enum.zip_with(tl(k), k, &(&1 - &2))]
        d2 = if above, do: Enum.zip_with(d, above, &(&1 - &2)), else: d
        {[for(v <- d2, into: <<>>, do: <<band(v, 0xFFFF) >>> 8>>) | his], [for(v <- d2, into: <<>>, do: <<band(v, 0xFF)>>) | los], d}
      end)

    :zlib.compress([Enum.reverse(his), Enum.reverse(los)])
  end

  # A reader of rows, asked for them in order (`Files.build/2` does)
  defp rows(bin, n, out) do
    key = {__MODULE__, make_ref()}
    half = n * n

    fn j ->
      above = if j == 0, do: nil, else: Process.get(key)
      his = :binary.part(bin, j * n, n)
      los = :binary.part(bin, half + j * n, n)
      d2 = Enum.zip_with(:erlang.binary_to_list(his), :erlang.binary_to_list(los), &(&1 * 256 + &2))
      d = if above, do: Enum.zip_with(d2, above, &band(&1 + &2, 0xFFFF)), else: d2
      if j == n - 1, do: Process.delete(key), else: Process.put(key, d)
      {ks, _} = Enum.map_reduce(d, 0, fn v, sum -> k = band(sum + v, 0xFFFF); {k, k} end)
      out.(ks)
    end
  end
end
