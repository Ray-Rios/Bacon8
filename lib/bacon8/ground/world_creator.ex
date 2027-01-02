defmodule Bacon8.Ground.WorldCreator do
  @moduledoc """
  A zone's land as a World Creator project (2027-01-01): that program opens projects (`.wcr`) and nothing else from its own
  start; a heightmap only goes in as a layer of one.

  A `.wcr` is JSON. Ours is `priv/world_creator/zone.wcr`, taken from a project the owner saved with World Creator 2027.1: a bare
  terrain of 4096 m with one sculpt layer over all of it, which holds the heights, and one export preset ("Bacon8": the height map as
  16-bit RAW, which the import on a game's World page reads). What the format says nowhere and was worked out from that project,
  and from how World Creator showed the first one of ours (the owner's screenshot of 2027-01-01):

    * a layer's `Data` is its samples, little-endian 32-bit floats, deflated (raw, flushed but not ended), in base64; as many to a side as
      `Resolution` says: **line by line from the west to the east, each line from the south to the north** (ours lay a quarter turn to the right);
    * **1.0 is 106.5 m**: land of -31.7 to 522.6 m written at 100 m read -33 to 556, and 65 m read 69;
    * `LevelStep` is the step of the terrain's refinement the layer is laid on at: the 10th, or the land comes out smoothed.

  `$type` has to come first in its object, so the file is filled in as text, never read and written again as JSON.
  """

  alias Bacon8.Ground.Files, as: TerrainFiles

  @template Path.expand("../../../priv/world_creator/zone.wcr", __DIR__)
  @external_resource @template
  @project File.read!(@template)

  # samples to a side: the most a sculpt layer takes. The zone has 2049: a sample every 4 m instead of every 2.
  @side 1024
  @unit_m 106.5

  @doc "A project with a zone's heights (a grid of metres, `size_m` metres square) in it."
  def project(grid, name \\ "Ground", size_m \\ 4096) do
    @project
    |> sized(round(size_m))
    |> String.replace("@@NAME@@", name |> to_string() |> String.replace(~r/[^\p{L}\p{N} _.()-]/u, ""))
    |> String.replace("@@HEIGHTS@@", data(grid))
  end

  # every place and size of the terrain in the file, which was saved at 4096 m (the numbers that aren't one have other names)
  defp sized(text, 4096), do: text

  defp sized(text, size) do
    Regex.replace(~r/"(X|Y|Width|Height|TerrainWidth|TerrainHeight)": (4096|2048)(\.0)?/, text, fn _, key, n, point ->
      ~s("#{key}": #{if n == "4096", do: size, else: div(size, 2)}#{point})
    end)
  end

  defp data(%{n: n} = grid) do
    z = :zlib.open()
    :ok = :zlib.deflateInit(z, :default, :deflated, -15, 8, :default)
    # a sample is the middle of its square: halfway between two of the zone's
    at = fn k -> (k + 0.5) / @side * (n - 1) end

    # a line of the project's for each place from the west, and in it from the south: across the rows of the zone
    rows =
      for i <- 0..(@side - 1) do
        u = at.(i)
        i0 = min(trunc(u), n - 2)
        s = u - i0

        line =
          for j <- (@side - 1)..0//-1, into: <<>> do
            v = at.(j)
            j0 = min(trunc(v), n - 2)
            t = v - j0
            up = TerrainFiles.at(grid, i0, j0) * (1 - s) + TerrainFiles.at(grid, i0 + 1, j0) * s
            down = TerrainFiles.at(grid, i0, j0 + 1) * (1 - s) + TerrainFiles.at(grid, i0 + 1, j0 + 1) * s
            <<(up * (1 - t) + down * t) / @unit_m::little-float-32>>
          end

        :zlib.deflate(z, line)
      end

    last = :zlib.deflate(z, <<>>, :sync)
    :zlib.close(z)
    Base.encode64(IO.iodata_to_binary([rows, last]))
  end

  @doc "The heights in a project of ours (metres), as a grid: for the tests."
  def heights(wcr) do
    [_, data] = Regex.run(~r/"Data": "([A-Za-z0-9+\/=]+)"/, wcr)
    z = :zlib.open()
    :ok = :zlib.inflateInit(z, -15)
    bin = z |> :zlib.inflate(Base.decode64!(data)) |> IO.iodata_to_binary()
    sample = fn i, j -> <<v::little-float-32>> = :binary.part(bin, (i * @side + @side - 1 - j) * 4, 4); v * @unit_m end
    TerrainFiles.build(@side, fn j -> for i <- 0..(@side - 1), do: sample.(i, j) end)
  end
end
