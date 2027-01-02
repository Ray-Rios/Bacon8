defmodule Bacon8.Ground.Files do
  @moduledoc """
  The ground of any game's zone as a grid of heights, its picture, and the heightmaps World Creator reads and writes (Bacon World's until
  2027-01-01, `BaconWorld.TerrainFiles`, which keeps its own files): 16-bit greyscale PNG and 16-bit RAW (big- or little-endian), square,
  any size, 0..65535 between a minimum and a maximum (World Creator's Min/Max readout) given beside the file; or 32-bit floats.

  **Heights are a grid**: `%{n: samples, bin: <<float32 native, row by row>>}` (`grid/1`, `build/2`, `at/3`, `row/2`), row 0 north, 17 MB
  for a 2049² zone. They were tuples of floats until the first production run (2026-11-02): over a gigabyte for one zone, and the pod
  (1 GiB limit) was killed mid-zone. Everything here works a row at a time.
  """

  import Bitwise

  # ---------------------------------------------------------------- the grid

  @doc "A grid from rows (each a list or tuple of floats): mostly for tests."
  def grid(rows) do
    rows = Enum.map(Enum.to_list(rows_list(rows)), &rows_list/1)
    n = length(rows)
    %{n: n, bin: IO.iodata_to_binary(for(r <- rows, do: for(h <- r, into: <<>>, do: <<h * 1.0::float-32-native>>)))}
  end

  defp rows_list(t) when is_tuple(t), do: Tuple.to_list(t)
  defp rows_list(l) when is_list(l), do: l

  @doc "A grid from `n` rows given by `fun.(j)` (a list of `n` floats each), built a row at a time."
  def build(n, fun) do
    bin =
      IO.iodata_to_binary(
        for j <- 0..(n - 1) do
          # each row's lists are garbage at once: collect every 64 rows so the heap doesn't grow
          # to hundreds of MB before the VM gets round to it (the pod's memory limit is 1 GiB)
          if rem(j, 64) == 63, do: :erlang.garbage_collect()
          for(h <- fun.(j), into: <<>>, do: <<h * 1.0::float-32-native>>)
        end
      )

    true = byte_size(bin) == n * n * 4
    %{n: n, bin: bin}
  end

  @doc "Height at column `i`, row `j`."
  def at(%{n: n, bin: bin}, i, j) do
    <<v::float-32-native>> = :binary.part(bin, (j * n + i) * 4, 4)
    v
  end

  @doc "Row `j` as a list of floats."
  def row(%{n: n, bin: bin}, j), do: for(<<v::float-32-native <- :binary.part(bin, j * n * 4, n * 4)>>, do: v)

  @doc "{lowest, highest}."
  def range(%{n: n} = g) do
    Enum.reduce(0..(n - 1), {1.0e9, -1.0e9}, fn j, {lo, hi} ->
      r = row(g, j)
      {min(lo, Enum.min(r)), max(hi, Enum.max(r))}
    end)
  end

  # ---------------------------------------------------------------- the preview

  @doc """
  A shaded colour picture of the heights, `size` px square (PNG). `sea`: the water's level, or nil where there is none (then it is a desert's
  colours, by how high the land stands between `lo` and `hi`). `cell`: metres between two samples (a zone's 2, or a coarse
  sketch's: the light falls the same on both).
  """
  def preview_png(%{n: n} = g, size, lo, hi, sea, cell \\ 2.0) do
    steep = 0.02 * 2.0 / cell
    f = (n - 1) / (size - 1)
    at = fn i, j -> at(g, clampi(i, n), clampi(j, n)) end

    pixels =
      for y <- 0..(size - 1) do
        j = round(y * f)

        for x <- 0..(size - 1), into: <<>> do
          i = round(x * f)
          h = at.(i, j)
          # light from the north-west
          dx = at.(i + 2, j) - at.(i - 2, j)
          dz = at.(i, j + 2) - at.(i, j - 2)
          shade = clampf(0.75 + (-dx - dz) * steep, 0.35, 1.25)
          {r, gr, b} = if sea, do: colour(h, sea), else: desert((h - lo) / max(hi - lo, 1.0))
          <<clamp8(r * shade), clamp8(gr * shade), clamp8(b * shade)>>
        end
      end

    png(size, size, 8, 2, pixels)
  end

  # sand in the hollows, ochre, and red rock to pale tops
  @sands [{0.0, {196, 164, 116}}, {0.3, {178, 138, 92}}, {0.6, {150, 104, 74}}, {0.85, {168, 134, 110}}, {1.0, {214, 200, 184}}]
  defp desert(a) do
    a = clampf(a, 0.0, 1.0)
    {{from, {r0, g0, b0}}, {to, {r1, g1, b1}}} = @sands |> Enum.zip(tl(@sands)) |> Enum.find(fn {_, {to, _}} -> a <= to end)
    t = (a - from) / (to - from)
    {r0 + (r1 - r0) * t, g0 + (g1 - g0) * t, b0 + (b1 - b0) * t}
  end

  defp colour(h, sea) when h < sea do
    d = clampf((sea - h) / 60.0, 0.0, 1.0)
    {40 - 20 * d, 110 - 50 * d, 170 - 60 * d}
  end

  defp colour(h, sea) do
    a = h - sea

    cond do
      a < 3 -> {200, 190, 140}
      a < 120 -> {80 + a * 0.3, 140 - a * 0.1, 70}
      a < 350 -> {120 + (a - 120) * 0.2, 128 - (a - 120) * 0.1, 80}
      a < 600 -> {140, 130, 120}
      true -> {235, 235, 240}
    end
  end

  # ---------------------------------------------------------------- World Creator heightmaps

  @doc "A 16-bit greyscale PNG of the heights, 0..65535 between `lo` and `hi`."
  def export_png16(%{n: n} = g, lo, hi) do
    span = max(hi - lo, 1.0e-6)
    lines = for j <- 0..(n - 1), do: for(h <- row(g, j), into: <<>>, do: <<norm16(h, lo, span)::big-unsigned-16>>)
    png(n, n, 16, 0, lines)
  end

  @doc "16-bit RAW (big-endian, as World Creator writes it) of the heights, 0..65535 between `lo` and `hi`."
  def export_raw16(%{n: n} = g, lo, hi) do
    span = max(hi - lo, 1.0e-6)
    IO.iodata_to_binary(for j <- 0..(n - 1), do: for(h <- row(g, j), into: <<>>, do: <<norm16(h, lo, span)::big-unsigned-16>>))
  end

  defp norm16(h, lo, span), do: round((h - lo) / span * 65535) |> max(0) |> min(65535)

  @doc """
  A World Creator heightmap (PNG or RAW 16-bit, or RAW in 32-bit floats: the metres themselves) as a grid of metres, resampled
  to `samples` square. `opts`: `:min`, `:max` (metres for 0 and 65535; not asked of floats), `:endian` (`:big` or `:little`,
  16-bit RAW only). `{:ok, grid}` or `{:error, message}`.
  """
  def import_heightmap(bin, samples, opts) do
    lo = opts[:min] * 1.0
    hi = opts[:max] * 1.0

    with :no <- floats(bin, samples),
         {:ok, n, big} <- decode(bin, opts[:endian] || :big) do
      # big: n² unsigned 16-bit big-endian samples, one binary
      scale = (hi - lo) / 65535
      {:ok, resample16(big, n, samples, fn v -> lo + v * scale end)}
    end
  end

  # RAW in 32-bit floats (World Creator: bit depth Float32, true height): n x n x 4 bytes, which no square 16-bit map has; whichever
  # byte order gives heights a world can have. {:ok, grid}, {:error, message} or :no.
  defp floats(<<137, 80, 78, 71, _::binary>>, _), do: :no

  defp floats(bin, samples) do
    n = round(:math.sqrt(byte_size(bin) / 4))

    if n > 1 and n * n * 4 == byte_size(bin) do
      some = for k <- 0..255, do: :binary.part(bin, div(k * (n * n - 1), 255) * 4, 4)
      sane? = fn read -> Enum.all?(some, fn b -> v = read.(b); is_float(v) and abs(v) < 12_000 and (v == 0.0 or abs(v) > 1.0e-6) end) end
      little = fn b -> case b do <<v::little-float-32>> -> v; _ -> nil end end
      big = fn b -> case b do <<v::big-float-32>> -> v; _ -> nil end end

      read = cond do sane?.(little) -> little; sane?.(big) -> big; true -> nil end

      if read,
        do: {:ok, resample(n, samples, fn i, j -> read.(:binary.part(bin, (j * n + i) * 4, 4)) || 0.0 end, & &1)},
        else: {:error, "A RAW heightmap in 32-bit floats must hold metres; these numbers aren't heights."}
    else
      :no
    end
  end

  # -> {:ok, n, <<n² uint16 big-endian>>}
  defp decode(<<137, 80, 78, 71, 13, 10, 26, 10, _::binary>> = png, _), do: decode_png16(png)

  defp decode(raw, endian) do
    count = div(byte_size(raw), 2)
    n = round(:math.sqrt(count))

    cond do
      rem(byte_size(raw), 2) != 0 or n * n != count ->
        {:error, "A RAW heightmap must be 16-bit and square (this one is #{byte_size(raw)} bytes)."}

      endian == :little ->
        {:ok, n, for(<<v::little-unsigned-16 <- raw>>, into: <<>>, do: <<v::big-unsigned-16>>)}

      true ->
        {:ok, n, raw}
    end
  end

  # 16-bit greyscale PNGs only (World Creator's height export); not interlaced
  defp decode_png16(<<_sig::binary-8, rest::binary>>) do
    chunks = png_chunks(rest, [])

    case List.keyfind(chunks, "IHDR", 0) do
      {"IHDR", <<w::32, h::32, 16, 0, _c, _f, 0>>} when w == h ->
        data = chunks |> Enum.filter(&(elem(&1, 0) == "IDAT")) |> Enum.map(&elem(&1, 1)) |> IO.iodata_to_binary()
        raw = :zlib.uncompress(data)
        {:ok, w, unfilter(raw, w * 2, 2, h)}

      {"IHDR", <<w::32, h::32, depth, colour, _::binary>>} ->
        {:error, "The PNG must be square 16-bit greyscale, not interlaced (this one is #{w}x#{h}, #{depth}-bit, colour type #{colour})."}

      _ ->
        {:error, "That isn't a PNG I can read."}
    end
  end

  defp png_chunks(<<len::32, type::binary-4, data::binary-size(len), _crc::32, rest::binary>>, acc),
    do: png_chunks(rest, [{type, data} | acc])

  defp png_chunks(_, acc), do: Enum.reverse(acc)

  # undo the PNG row filters; the image's bytes, row after row
  defp unfilter(raw, stride, bpp, h) do
    {rows, _} =
      Enum.map_reduce(0..(h - 1), :binary.copy(<<0>>, stride), fn j, prev ->
        <<filter, line::binary-size(stride)>> = :binary.part(raw, j * (stride + 1), stride + 1)
        cur = unfilter_line(filter, line, prev, bpp)
        {cur, cur}
      end)

    IO.iodata_to_binary(rows)
  end

  defp unfilter_line(0, line, _prev, _bpp), do: line

  defp unfilter_line(2, line, prev, _bpp) do
    for {a, b} <- Enum.zip(:binary.bin_to_list(line), :binary.bin_to_list(prev)), into: <<>>, do: <<band(a + b, 255)>>
  end

  defp unfilter_line(f, line, prev, bpp) when f in [1, 3, 4] do
    up = prev |> :binary.bin_to_list() |> List.to_tuple()

    {out, _} =
      line
      |> :binary.bin_to_list()
      |> Enum.with_index()
      |> Enum.reduce({[], %{}}, fn {x, i}, {acc, seen} ->
        a = if i >= bpp, do: Map.fetch!(seen, i - bpp), else: 0
        b = elem(up, i)
        c = if i >= bpp, do: elem(up, i - bpp), else: 0

        p =
          case f do
            1 -> a
            3 -> div(a + b, 2)
            4 -> paeth(a, b, c)
          end

        v = band(x + p, 255)
        {[v | acc], Map.put(seen, i, v)}
      end)

    out |> Enum.reverse() |> :binary.list_to_bin()
  end

  defp paeth(a, b, c) do
    p = a + b - c
    pa = abs(p - a)
    pb = abs(p - b)
    pc = abs(p - c)

    cond do
      pa <= pb and pa <= pc -> a
      pb <= pc -> b
      true -> c
    end
  end

  # bilinear resampling of n² uint16 (big-endian, one binary) to a `samples` grid, through `f`
  defp resample16(big, n, samples, f),
    do: resample(n, samples, fn i, j -> <<x::big-unsigned-16>> = :binary.part(big, (j * n + i) * 2, 2); x end, f)

  @doc "A grid at another number of samples to a side (bilinear)."
  def resized(%{n: n} = g, samples), do: resample(n, samples, fn i, j -> at(g, i, j) end, & &1)

  defp resample(n, samples, v, f) do
    s = (n - 1) / (samples - 1)

    build(samples, fn j ->
      gj = j * s
      j0 = min(trunc(gj), n - 2)
      fj = gj - j0

      for i <- 0..(samples - 1) do
        gi = i * s
        i0 = min(trunc(gi), n - 2)
        fi = gi - i0
        a = v.(i0, j0) * (1 - fi) + v.(i0 + 1, j0) * fi
        b = v.(i0, j0 + 1) * (1 - fi) + v.(i0 + 1, j0 + 1) * fi
        f.(a * (1 - fj) + b * fj)
      end
    end)
  end

  # ---------------------------------------------------------------- PNG writing

  # colour 0 grey, 2 RGB; `lines` one binary per row (unfiltered)
  defp png(w, h, depth, colour, lines) do
    idat = :zlib.compress(Enum.map(lines, &[0, &1]))
    ihdr = <<w::32, h::32, depth, colour, 0, 0, 0>>
    <<137, 80, 78, 71, 13, 10, 26, 10>> <> chunk("IHDR", ihdr) <> chunk("IDAT", idat) <> chunk("IEND", <<>>)
  end

  defp chunk(type, data), do: <<byte_size(data)::32>> <> type <> data <> <<:erlang.crc32(type <> data)::32>>

  defp clampi(i, n), do: i |> max(0) |> min(n - 1)
  defp clampf(v, lo, hi), do: v |> max(lo) |> min(hi)
  defp clamp8(v), do: v |> round() |> max(0) |> min(255)
end
