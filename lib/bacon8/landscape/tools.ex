defmodule Bacon8.Landscape.Tools do
  @moduledoc """
  What each landscape tool (`Bacon8.Landscape.Catalogue`) does to a piece of ground: numbers in, numbers out, the same for every game.

  A **piece** is `%{n, m, cell, x0, z0, h, d, p, w}`: `n` columns (x) by `m` rows (z) of heights `cell` metres apart, the first one at
  `x0`, `z0` (metres, as the game counts them), row by row in tuples: `h` the heights as they are (m), `d` how far each already is
  from how the zone was made (cm), `p` its paint (0: as made; `Catalogue.kinds/0`), `w` how high water
  stands there (`level/1`; 0: none was put there, which says nothing of the sea).

  The **dab** is `%{tool, x, z, x2, z2, r, s, level, kind, biome, a, seed, clip}` (`dab/1` cleans what a client sent): the brush's middle, the
  other end of a line, radius (m), strength (0.05..1), the height `flatten` began at, the ground or the biome to paint, the way the player looks
  (radians), a number that stays the same for as long as the button is held, and what `copy` took.

  `run/2` answers `{heights, paint, water}` (tuples; paint and water nil when there is nothing new in them). Nothing outside `box/1` changes, and at its rim
  nothing does, so a piece cut that large is enough.
  """

  alias Bacon8.Landscape.{Catalogue, Noise}

  @doc "A dab out of a client's numbers, every one within its bounds: `{:ok, dab}` or `{:error, text}`."
  def dab(%{"tool" => tool} = p) do
    {lo, hi} = Catalogue.sizes()

    with true <- Catalogue.tool?(tool) || {:error, "Unknown landscape tool."},
         {:ok, x} <- number(p["x"]),
         {:ok, z} <- number(p["z"]) do
      line? = Catalogue.use_of(tool) == "line"
      r = clamp(num(p["r"], 20.0), lo, hi)

      dab = %{
        tool: tool, x: x, z: z,
        x2: if(line?, do: num(p["x2"], x), else: x), z2: if(line?, do: num(p["z2"], z), else: z),
        r: if(tool in ~w(rain slide wind), do: min(r, 75.0), else: r),
        s: clamp(num(p["s"], 0.5), 0.05, 1.0),
        level: p["level"] && num(p["level"], nil),
        kind: kind(p["kind"]),
        biome: if(Catalogue.laid(p["biome"]), do: p["biome"], else: "grassland"),
        a: num(p["a"], 0.0),
        seed: seed(p["press"]),
        clip: nil
      }

      if line?, do: a_line(dab), else: {:ok, dab}
    else
      {:error, _} = e -> e
      _ -> {:error, "The brush is nowhere."}
    end
  end

  def dab(_), do: {:error, "Unknown landscape tool."}

  # as long as one may be (the ground a line covers is counted at once: Landscape.rect/3 has the last word)
  @longest 600.0
  defp a_line(%{r: r} = d) do
    len = :math.sqrt((d.x2 - d.x) ** 2 + (d.z2 - d.z) ** 2)

    cond do
      len < 4.0 -> {:error, "Hold the button and drag from one end to the other."}
      len > @longest -> {:error, "That is #{round(len)} m: #{round(@longest)} m is the longest."}
      true -> {:ok, %{d | r: min(r, 80.0)}}
    end
  end

  defp number(v) when is_number(v) and abs(v) < 1.0e6, do: {:ok, v * 1.0}
  defp number(_), do: {:error, "The brush is nowhere."}
  defp num(v, _) when is_number(v) and abs(v) < 1.0e6, do: v * 1.0
  defp num(_, default), do: default
  defp kind(k) when is_integer(k) and k >= 0, do: min(k, length(Catalogue.kinds()))
  defp kind(_), do: 0
  defp seed(s) when is_binary(s) or is_integer(s), do: :erlang.phash2(s, 9973)
  defp seed(_), do: 1

  @doc "The ground a dab needs and may change: `{west, north, east, south}` in metres."
  def box(%{r: r} = d) do
    # a little more than it changes: what smooths or runs downhill looks at the neighbours
    by =
      case d.tool do
        t when t in ~w(river canyon) -> r * 2.0 + 2.0
        "ridge" -> r * 1.5 + 2.0
        _ -> r + 8.0
      end

    {min(d.x, d.x2) - by, min(d.z, d.z2) - by, max(d.x, d.x2) + by, max(d.z, d.z2) + by}
  end

  # water's height is kept as a whole number: steps of two centimetres from 500 m under nought, 0 for none
  @doc "How high (m) the water kept as `v` stands."
  def level(v), do: v / 50 - 500.0
  defp kept(m), do: round((m + 500.0) * 50) |> max(1) |> min(65_535)

  @doc "What a dab does to a piece: `{heights, paint or nil, water or nil}`."
  def run(piece, d) do
    case work(piece, d) do
      {h, p} -> {h, p, nil}
      all -> all
    end
  end

  # ---------------------------------------------------------------- held

  defp work(piece, %{tool: "raise"} = d), do: lift(piece, d, 1.0)
  defp work(piece, %{tool: "lower"} = d), do: lift(piece, d, -1.0)

  defp work(piece, %{tool: "smooth"} = d) do
    # wide brushes take out wide bumps
    k = d.r / piece.cell / 6 |> round() |> max(1) |> min(8)
    mean = means(piece, k)
    brushed(piece, d, fn i, j, h, w -> h + (mean.(i, j) - h) * w * (0.25 + 0.65 * d.s) end)
  end

  defp work(piece, %{tool: "flatten"} = d) do
    level = d.level || height(piece, d.x, d.z)
    brushed(piece, d, fn _i, _j, h, w -> h + (level - h) * min(1.0, w * 1.6) * (0.15 + 0.6 * d.s) end)
  end

  defp work(piece, %{tool: "roughen"} = d) do
    size = max(d.r / 3, 5.0)
    brushed(piece, d, fn i, j, h, w -> h + d.s * (0.15 + d.r * 0.015) * w * Noise.fbm(x(piece, i) / size, z(piece, j) / size, d.seed, 4) * 1.6 end)
  end

  defp work(piece, %{tool: "terrace"} = d) do
    step = d.r / 5 |> max(2.0) |> min(16.0)

    brushed(piece, d, fn i, j, h, w ->
      # (the layers dip and wave a little, or they look poured)
      v = (h + 0.35 * step * Noise.at(x(piece, i) / 60, z(piece, j) / 60, 7)) / step
      f = v - floor(v)
      to = (floor(v) + smooth(0.34, 0.66, f)) * step
      h + (to - v * step) * w * (0.15 + 0.55 * d.s)
    end)
  end

  defp work(piece, %{tool: "slide"} = d) do
    # steeper than loose rock lies (35 degrees)
    talus = 0.7 * piece.cell
    w = masks(piece, d)
    rate = 0.02 + 0.035 * d.s

    h =
      Enum.reduce(1..8, piece.h, fn _, h ->
        each(piece, fn i, j, at ->
          here = elem(h, at)
          wi = elem(w, at)

          if wi == 0.0 do
            here
          else
            Enum.reduce(around(), here, fn {di, dj, far}, sum ->
              a = i + di
              b = j + dj

              if a < 0 or b < 0 or a >= piece.n or b >= piece.m do
                sum
              else
                o = b * piece.n + a
                there = elem(h, o)
                too = abs(here - there) - talus * far
                if too <= 0, do: sum, else: sum + rate * too * (wi + elem(w, o)) * 0.5 * if(there > here, do: 1, else: -1)
              end
            end)
          end
        end)
        |> List.to_tuple()
      end)

    {h, nil}
  end

  # Water falls evenly, runs to every lower neighbour (the steeper the more) and takes ground along where it is fast and much; where it
  # slows down it lets go of it. One walk from the highest point to the lowest, then a light hand over the cuts.
  defp work(piece, %{tool: "rain"} = d) do
    w = masks(piece, d)
    h = piece.h
    cells = piece.n * piece.m
    order = for(at <- 0..(cells - 1), elem(w, at) > 0.0, do: {-(elem(h, at) + 0.02 * jitter(at, d.seed)), at}) |> Enum.sort()

    {flow, _silt} =
      Enum.reduce(order, {%{}, %{}}, fn {_, at}, {changes, carried} ->
        here = elem(h, at)
        i = rem(at, piece.n)
        j = div(at, piece.n)
        {water, silt} = Map.get(carried, at, {0.0, 0.0})
        water = water + 1.0

        lower =
          for {di, dj, far} <- around(), a = i + di, b = j + dj, a >= 0, b >= 0, a < piece.n, b < piece.m,
              o = b * piece.n + a, fall = (here - elem(h, o)) / (far * piece.cell), fall > 0.0 do
            {o, fall, fall ** 1.6}
          end

        if lower == [] do
          # a hollow: it all stays here
          {Map.put(changes, at, min(silt, 0.3)), carried}
        else
          steepest = lower |> Enum.map(&elem(&1, 1)) |> Enum.max()
          # (a few drops move nothing: what makes a gully is the water of many)
          can = 0.06 * (0.3 + d.s) * max(0.0, water - 5.0) ** 0.6 * min(steepest, 1.5)
          cut = if silt < can, do: -min(0.5 * (can - silt), 1.1) * min(1.0, 1.5 * elem(w, at)), else: 0.3 * (silt - can)
          silt = max(0.0, silt - cut)
          total = lower |> Enum.map(&elem(&1, 2)) |> Enum.sum()

          carried =
            Enum.reduce(lower, carried, fn {o, _, share}, c ->
              f = share / total
              Map.update(c, o, {water * f, silt * f}, fn {a, b} -> {a + water * f, b + silt * f} end)
            end)

          {Map.put(changes, at, cut), carried}
        end
      end)

    got = fn a, b -> if a < 0 or b < 0 or a >= piece.n or b >= piece.m, do: 0.0, else: Map.get(flow, b * piece.n + a, 0.0) end

    h =
      each(piece, fn i, j, at ->
        if elem(w, at) == 0.0 do
          elem(h, at)
        else
          side = (got.(i - 1, j) + got.(i + 1, j) + got.(i, j - 1) + got.(i, j + 1)) / 4
          elem(h, at) + 0.75 * got.(i, j) + 0.25 * side
        end
      end)

    {List.to_tuple(h), nil}
  end

  # The wind comes from behind the player: crests go first, and what it takes settles along its way.
  defp work(piece, %{tool: "wind"} = d) do
    {wx, wz} = ahead(d.a)
    reach = d.r / 5 |> max(piece.cell) |> min(16.0)
    far = for k <- [-1.0, -0.66, -0.33, 0.33, 0.66, 1.0], do: {k * reach * wx, k * reach * wz}

    brushed(piece, d, fn i, j, h, w ->
      {px, pz} = {x(piece, i), z(piece, j)}
      along = (Enum.reduce(far, h, fn {ox, oz}, sum -> sum + height(piece, px + ox, pz + oz) end)) / 7
      # a hollow fills far slower than a crest wears
      by = if along < h, do: 1.0, else: 0.35
      h + (along - h) * w * by * (0.1 + 0.5 * d.s)
    end)
  end

  defp work(piece, %{tool: "snow"} = d) do
    mean = means(piece, max(1, round(6 / piece.cell)))
    snow = Catalogue.paint(:snow)

    settled(piece, d, snow, fn i, j, h, w ->
      lies = smooth(0.74, 0.86, up(piece, i, j))
      deep = 0.03 + 0.5 * max(0.0, mean.(i, j) - h)
      {h + lies * w * d.s * min(deep, 0.5), lies > 0.5}
    end)
  end

  defp work(piece, %{tool: "sand"} = d) do
    mean = means(piece, d.r / 6 / piece.cell |> round() |> max(1) |> min(8))
    sand = Catalogue.paint(:sand)

    settled(piece, d, sand, fn i, j, h, w ->
      hollow = mean.(i, j) - h
      {h + max(0.0, hollow) * w * (0.15 + 0.5 * d.s), hollow > -0.12 and up(piece, i, j) > 0.86}
    end)
  end

  defp work(piece, %{tool: "biome"} = d) do
    laid = Catalogue.laid(d.biome)

    p =
      each(piece, fn i, j, at ->
        {px, pz} = {x(piece, i), z(piece, j)}

        if covers?(piece, d, i, j) do
          up = up(piece, i, j) + 0.035 * Noise.at(px / 11, pz / 11, 21)

          cond do
            up < 0.78 -> laid.steep
            up < 0.90 -> laid.slope
            true ->
              # (even shares out of noise that is mostly near its middle)
              v = 1.0 / (1.0 + :math.exp(-7.0 * Noise.fbm(px / laid.size, pz / laid.size, 31, 3)))
              Enum.find_value(laid.flat, elem(List.last(laid.flat), 1), fn {upto, k} -> v <= upto && k end)
          end
        else
          elem(piece.p, at)
        end
      end)
      |> List.to_tuple()

    {piece.h, if(p == piece.p, do: nil, else: p)}
  end

  defp work(piece, %{tool: "restore"} = d) do
    {h, _} = brushed(piece, d, fn i, j, h, w -> h - elem(piece.d, j * piece.n + i) / 100 * min(1.0, w * 1.5) * (0.2 + 0.8 * d.s) end)
    {h, painted(piece, d, 0), watered(piece, fn i, j, v -> if covers?(piece, d, i, j), do: 0, else: v end)}
  end

  defp work(piece, %{tool: "paint"} = d), do: {piece.h, painted(piece, d, d.kind)}

  # ---------------------------------------------------------------- once

  defp work(piece, %{tool: "hill"} = d) do
    top = d.s * d.r * 0.55
    formed(piece, d, fn _h, q, px, pz -> top * bell(q) * (1.0 + 0.16 * Noise.fbm(px / d.r * 2.2, pz / d.r * 2.2, d.seed, 3)) end)
  end

  defp work(piece, %{tool: "mountain"} = d) do
    top = d.s * d.r * 1.15

    wandering(piece, d, fn _h, q, px, pz ->
      # the foot is not a circle, the crests run into the peak
      q = min(1.0, q * (1.0 + 0.22 * Noise.fbm(px / d.r * 1.7, pz / d.r * 1.7, d.seed + 50, 3)))
      crest = Noise.ridged(px / d.r * 1.8, pz / d.r * 1.8, d.seed, 5)
      cone = (1.0 - q) ** 1.35 * smooth(1.0, 0.8, q)
      top * (cone * (0.62 + 0.5 * crest) + 0.10 * crest * bell(q))
    end)
  end

  defp work(piece, %{tool: "mesa"} = d) do
    top = height(piece, d.x, d.z) + d.s * d.r * 0.6

    wandering(piece, d, fn h, q, px, pz ->
      q = q * (1.0 + 0.14 * Noise.fbm(px / d.r * 2.6, pz / d.r * 2.6, d.seed, 4))
      # the wall, then the heap of rock at its foot
      wall = smooth(0.80, 0.66, q)
      foot = 0.24 * smooth(1.0, 0.74, q)
      max(0.0, top + 0.02 * d.r * Noise.at(px / 14, pz / 14, d.seed + 3) - h) * max(wall, foot)
    end)
  end

  defp work(piece, %{tool: "volcano"} = d) do
    top = d.s * d.r * 0.95

    formed(piece, d, fn _h, q, px, pz ->
      run = 1.0 + 0.10 * Noise.fbm(px / d.r * 3, pz / d.r * 3, d.seed, 4)
      cone = top * max(0.0, 1.0 - q) ** 1.5 * run
      lip = top * (1.0 - 0.2) ** 1.5
      # the mouth: a bowl from the rim in
      if q < 0.2, do: lip * run - top * 0.3 * (1.0 - (q / 0.2) ** 2) * run, else: cone
    end)
  end

  defp work(piece, %{tool: "crater"} = d) do
    deep = d.s * d.r * 0.45

    wandering(piece, d, fn _h, q, px, pz ->
      q = q * (1.0 + 0.07 * Noise.fbm(px / d.r * 4, pz / d.r * 4, d.seed, 3))
      bowl = if q < 0.68, do: -deep * (1.0 - (q / 0.68) ** 2), else: 0.0
      rim = 0.26 * deep * :math.exp(-(((q - 0.72) / 0.11) ** 2)) * smooth(1.0, 0.85, q)
      bowl + rim * (1.0 + 0.5 * Noise.at(px / d.r * 9, pz / d.r * 9, d.seed + 9))
    end)
  end

  # A hollow that would hold water: its shore is as low as the lowest ground round it.
  defp work(piece, %{tool: "basin"} = d) do
    rim = for(k <- 0..47, do: height(piece, d.x + 0.92 * d.r * :math.cos(k * :math.pi() / 24), d.z + 0.92 * d.r * :math.sin(k * :math.pi() / 24))) |> Enum.min()
    deep = d.s * d.r * 0.4
    top = rim - 0.35

    {h, _} =
      wandering(piece, d, fn h, q, px, pz ->
        q = min(1.0, q * (1.0 + 0.2 * Noise.fbm(px / d.r * 2, pz / d.r * 2, d.seed, 3)))
        min(0.0, rim - deep * bell(q) - h) * smooth(1.0, 0.7, q)
      end)

    wet =
      watered(piece, fn i, j, v ->
        q = :math.sqrt((x(piece, i) - d.x) ** 2 + (z(piece, j) - d.z) ** 2) / d.r
        if q < 0.97 and elem(h, j * piece.n + i) < top + 1.2, do: kept(top), else: v
      end)

    {h, nil, wet}
  end

  # From the lowest point under the brush outwards, always over the lowest shore there is: when that shore is the brush's rim the water
  # would run out there, and stands no higher.
  defp work(piece, %{tool: "fill"} = d) do
    inside? = fn i, j -> i > 0 and j > 0 and i < piece.n - 1 and j < piece.m - 1 and weight(piece, d, i, j) > 0.0 end
    under = for(j <- 0..(piece.m - 1), i <- 0..(piece.n - 1), inside?.(i, j), do: {elem(piece.h, j * piece.n + i), i, j})

    if under == [] do
      {piece.h, nil}
    else
      {_, i, j} = low = Enum.min(under)
      {seen, top} = flood(piece, inside?, :gb_sets.singleton(low), MapSet.new([{i, j}]), [], d.level || height(piece, d.x, d.z))
      # (a step up the shore too)
      shore = for({i, j} <- seen, a <- -1..1, b <- -1..1, into: MapSet.new(), do: {i + a, j + b})
      {piece.h, nil, if(seen != [], do: watered(piece, fn i, j, v -> if MapSet.member?(shore, {i, j}), do: kept(top), else: v end))}
    end
  end

  defp work(piece, %{tool: "drain"} = d), do: {piece.h, nil, watered(piece, fn i, j, v -> if weight(piece, d, i, j) > 0.0, do: 0, else: v end)}

  defp work(piece, %{tool: "dunes"} = d) do
    long = d.r / 4 |> max(14.0) |> min(46.0)
    top = d.s * long * 0.26
    {wx, wz} = ahead(d.a)

    formed(piece, d, fn _h, q, px, pz ->
      along = px * wx + pz * wz
      across = -px * wz + pz * wx
      phase = along / long + 0.55 * Noise.fbm(across / long / 2.4, along / long / 3.1, d.seed, 2)
      f = phase - floor(phase)
      # a long back to the wind, a short steep face away from it
      wave = if f < 0.72, do: smooth(0.0, 1.0, f / 0.72), else: 1.0 - smooth(0.0, 1.0, (f - 0.72) / 0.28)
      top * wave * (0.72 + 0.5 * Noise.at(across / long / 1.7, along / long / 1.7, d.seed + 4)) * smooth(1.0, 0.6, q)
    end)
  end

  # What was taken, set down here: turned by how much the player has turned since, its rim blended in.
  defp work(piece, %{tool: "stamp", clip: %{h: _} = clip} = d) do
    base = height(piece, d.x, d.z)
    {c, s} = {:math.cos(d.a - clip.a), :math.sin(d.a - clip.a)}
    scale = clip.r / d.r
    src = %{n: clip.n, m: clip.n, cell: clip.cell, x0: -clip.half, z0: -clip.half, h: clip.h}

    from = fn px, pz ->
      {dx, dz} = {(px - d.x) * scale, (pz - d.z) * scale}
      {dx * c + dz * s, -dx * s + dz * c}
    end

    {h, _} =
      brushed(piece, d, fn i, j, h, _w ->
        {px, pz} = {x(piece, i), z(piece, j)}
        {sx, sz} = from.(px, pz)
        q = :math.sqrt((px - d.x) ** 2 + (pz - d.z) ** 2) / d.r
        h + (base + height(src, sx, sz) / scale * (0.5 + d.s) - h) * smooth(1.0, 0.72, q)
      end)

    paint =
      each(piece, fn i, j, at ->
        {px, pz} = {x(piece, i), z(piece, j)}
        q = :math.sqrt((px - d.x) ** 2 + (pz - d.z) ** 2) / d.r

        if q < 0.85 do
          {sx, sz} = from.(px, pz)
          a = round((sx + clip.half) / clip.cell) |> max(0) |> min(clip.n - 1)
          b = round((sz + clip.half) / clip.cell) |> max(0) |> min(clip.n - 1)
          elem(clip.p, b * clip.n + a)
        else
          elem(piece.p, at)
        end
      end)
      |> List.to_tuple()

    {h, if(paint == piece.p, do: nil, else: paint)}
  end

  # ---------------------------------------------------------------- from one point to another

  defp work(piece, %{tool: "ridge"} = d) do
    top = d.s * d.r * 0.95
    l = line(d)

    lined(piece, l, d.r * 1.5, fn h, t, side, px, pz ->
      side = side + d.r * 0.55 * Noise.fbm(t * l.len / d.r / 1.6, 3.7, d.seed, 3)
      q = min(1.0, abs(side) / d.r)
      ends = smooth(0.0, 0.18, t) * smooth(1.0, 0.82, t)
      crest = 0.72 + 0.4 * Noise.fbm(t * l.len / d.r / 1.1, 8.1, d.seed + 20, 3)
      h + top * (1.0 - q) ** 1.25 * ends * crest * (0.72 + 0.42 * Noise.ridged(px / d.r * 1.6, pz / d.r * 1.6, d.seed, 4))
    end)
  end

  defp work(piece, %{tool: "river"} = d) do
    l = line(d)
    # the brush is as wide as the valley floor it winds over
    off = winding(d, l, 2.6, 0.6)
    bed = downhill(piece, l, off, d.s * d.r * 0.3)
    near = middle(d, l, off)

    deep = d.s * d.r * 0.3
    # how high it stands: under the lowest ground so far, so it runs down as its bed does
    top = fn t -> bed.(t) + 0.62 * deep end
    across = fn t, px, pz ->
      {t, side} = near.(t, px, pz)
      e = ends(d, l, t)
      {t, e, side / (d.r * 0.62 * (0.3 + 0.7 * e))}
    end

    {h, _} =
      lined(piece, l, d.r * 1.6, fn h, t, _side, px, pz ->
        {t, e, q} = across.(t, px, pz)
        cut = if q < 1.0, do: min(h, bed.(t) + max(0.0, h - bed.(t)) * smooth(0.2, 1.0, q)), else: h
        # along a hillside the lower bank is built up, or the water would hang over it
        bank = if q > 0.7, do: top.(t) + 0.3 - 1.5 * smooth(1.0, 1.6, q) * max(0.0, q - 1.0) * d.r, else: -1.0e9
        h + (max(cut, min(bank, top.(t) + 0.3)) - h) * e
      end)

    wet =
      watered(piece, fn i, j, v ->
        {px, pz} = {x(piece, i), z(piece, j)}
        {t, _, far} = beside(l, px, pz)

        if far < d.r * 1.6 do
          {t, e, q} = across.(t, px, pz)
          # (a step up the bank too: what is drawn of it ends in the ground)
          if q < 1.1 and e > 0.15 and elem(h, j * piece.n + i) < top.(t) + 1.2, do: kept(top.(t)), else: v
        else
          v
        end
      end)

    {h, nil, wet}
  end

  defp work(piece, %{tool: "canyon"} = d) do
    l = line(d)
    off = winding(d, l, 3.4, 0.95)
    floor = downhill(piece, l, off, d.s * d.r * 0.95)
    near = middle(d, l, off)

    lined(piece, l, d.r * 2.0, fn h, t, _side, px, pz ->
      {t, side} = near.(t, px, pz)
      e = ends(d, l, t)
      q = side / (d.r * (0.3 + 0.7 * e)) * (1.0 + 0.3 * Noise.fbm(px / d.r * 2.2, pz / d.r * 2.2, d.seed + 30, 3))

      if q >= 1.0 do
        h
      else
        # three ledges between the floor and the rim
        v = smooth(0.34, 1.0, q) * 3
        f = v - floor(v)
        up = (floor(v) + smooth(0.35, 1.0, f)) / 3
        h + (min(h, floor.(t) + max(0.0, h - floor.(t)) * min(1.0, up)) - h) * e
      end
    end)
  end

  defp work(piece, %{tool: "ramp"} = d) do
    l = line(d)
    {from, to} = {height(piece, d.x, d.z), height(piece, d.x2, d.z2)}
    lined(piece, l, d.r, fn h, t, side, _, _ -> h + (from + (to - from) * t - h) * smooth(1.0, 0.55, abs(side) / d.r) * (0.4 + 0.6 * d.s) end)
  end

  defp work(piece, %{tool: "road"} = d) do
    l = line(d)
    # the ground along the middle, its bumps taken out over thirty metres
    way = profile(piece, l, fn _ -> 0.0 end)
    last = tuple_size(way) - 1
    wide = max(2, round(15.0 / l.step))
    even = for(k <- 0..last, do: for(o <- -wide..wide, do: elem(way, max(0, min(last, k + o)))) |> Enum.sum() |> Kernel./(2 * wide + 1)) |> List.to_tuple()
    at = fn t -> along(even, t) end
    {h, _} = lined(piece, l, d.r, fn h, t, side, _, _ -> h + (at.(t) - h) * smooth(1.0, 0.5, abs(side) / d.r) * smooth(0.0, 0.03, t) * smooth(1.0, 0.97, t) end)
    if d.kind == 0, do: {h, nil}, else: {h, laid(piece, l, d)}
  end

  defp work(piece, _), do: {piece.h, nil}

  # ---------------------------------------------------------------- copying

  @doc "What `copy` takes with it: the ground under the brush, from the height of its middle."
  def copy(piece, d) do
    k = ceil(d.r / piece.cell)
    base = height(piece, d.x, d.z)
    side = for(j <- -k..k, i <- -k..k, do: {d.x + i * piece.cell, d.z + j * piece.cell})
    h = for({px, pz} <- side, do: height(piece, px, pz) - base) |> List.to_tuple()
    at = fn v, from, most -> round((v - from) / piece.cell) |> max(0) |> min(most - 1) end
    p = for({px, pz} <- side, do: elem(piece.p, at.(pz, piece.z0, piece.m) * piece.n + at.(px, piece.x0, piece.n))) |> List.to_tuple()
    %{n: 2 * k + 1, half: k * piece.cell, cell: piece.cell, r: d.r, a: d.a, h: h, p: p}
  end

  # ---------------------------------------------------------------- what they share

  defp lift(piece, d, by) do
    dz = by * d.s * (0.12 + d.r * 0.035)
    brushed(piece, d, fn _i, _j, h, w -> h + dz * w end)
  end

  # `f.(i, j, height, weight)` for every point under the brush, 1 in its middle and 0 at its rim
  defp brushed(piece, d, f) do
    {each(piece, fn i, j, at ->
       h = elem(piece.h, at)
       w = weight(piece, d, i, j)
       if w == 0.0, do: h, else: f.(i, j, h, w)
     end)
     |> List.to_tuple(), nil}
  end

  # a landform: `f.(height, q, x, z)` metres to add, `q` 0 in the middle and 1 at the rim
  defp formed(piece, d, f) do
    {each(piece, fn i, j, at ->
       h = elem(piece.h, at)
       {px, pz} = {x(piece, i), z(piece, j)}
       q = :math.sqrt((px - d.x) ** 2 + (pz - d.z) ** 2) / d.r
       if q >= 1.0, do: h, else: h + f.(h, q, px, pz)
     end)
     |> List.to_tuple(), nil}
  end

  # the same, for a form whose rim wanders in and out: it still ends where the brush does
  defp wandering(piece, d, f), do: formed(piece, d, fn h, q, px, pz -> f.(h, q, px, pz) * smooth(1.0, 0.86, q) end)

  # along a line: `f.(height, t, side, x, z)` the new height, `t` 0..1 along it and `side` metres off it (right is more)
  defp lined(piece, l, by, f) do
    {each(piece, fn i, j, at ->
       h = elem(piece.h, at)
       {px, pz} = {x(piece, i), z(piece, j)}
       {t, side, far} = beside(l, px, pz)
       if far >= by, do: h, else: f.(h, t, side, px, pz)
     end)
     |> List.to_tuple(), nil}
  end

  defp laid(piece, l, d) do
    each(piece, fn i, j, at ->
      {px, pz} = {x(piece, i), z(piece, j)}
      {_t, _side, far} = beside(l, px, pz)
      if far < d.r * 0.45 + 0.4 * Noise.at(px / 5, pz / 5, 3), do: d.kind, else: elem(piece.p, at)
    end)
    |> List.to_tuple()
  end

  defp painted(piece, d, kind) do
    p = each(piece, fn i, j, at -> if covers?(piece, d, i, j), do: kind, else: elem(piece.p, at) end) |> List.to_tuple()
    if p == piece.p, do: nil, else: p
  end

  # Under the brush, as far as paint goes: no kind of ground ends in a circle. The stronger the brush the nearer to its rim.
  defp covers?(piece, d, i, j) do
    w = weight(piece, d, i, j)
    w > 0.0 and w + 0.16 * Noise.at(x(piece, i) / 9, z(piece, j) / 9, 11) > 0.5 * (1.0 - 0.8 * d.s)
  end

  # `f.(i, j, height, weight)`: `{new height, whether the ground there is covered with `kind`}`
  defp settled(piece, d, kind, f) do
    both =
      each(piece, fn i, j, at ->
        {h, p} = {elem(piece.h, at), elem(piece.p, at)}
        w = weight(piece, d, i, j)

        if w == 0.0 do
          {h, p}
        else
          {h2, covered?} = f.(i, j, h, w)
          {h2, if(covered? and covers?(piece, d, i, j), do: kind, else: p)}
        end
      end)

    p = both |> Enum.map(&elem(&1, 1)) |> List.to_tuple()
    {both |> Enum.map(&elem(&1, 0)) |> List.to_tuple(), if(p == piece.p, do: nil, else: p)}
  end

  # how level the ground is at a point: 1 flat, 0 a wall
  defp up(piece, i, j) do
    dx = at(piece, i + 1, j) - at(piece, i - 1, j)
    dz = at(piece, i, j + 1) - at(piece, i, j - 1)
    y = 2 * piece.cell
    y / :math.sqrt(dx * dx + dz * dz + y * y)
  end

  defp line(d) do
    {dx, dz} = {d.x2 - d.x, d.z2 - d.z}
    len = :math.sqrt(dx * dx + dz * dz)
    %{x: d.x, z: d.z, ux: dx / len, uz: dz / len, len: len, step: 2.0}
  end

  defp beside(l, px, pz) do
    {dx, dz} = {px - l.x, pz - l.z}
    t = clamp((dx * l.ux + dz * l.uz) / l.len, 0.0, 1.0)
    {cx, cz} = {dx - l.ux * t * l.len, dz - l.uz * t * l.len}
    {t, -dx * l.uz + dz * l.ux, :math.sqrt(cx * cx + cz * cz)}
  end

  # the heights along the line, `off.(t)` metres beside it
  defp profile(piece, l, off) do
    k = max(2, ceil(l.len / l.step))

    for(i <- 0..k, do: (t = i / k) && height(piece, l.x + l.ux * t * l.len - l.uz * off.(t), l.z + l.uz * t * l.len + l.ux * off.(t)))
    |> List.to_tuple()
  end

  defp along(tuple, t) do
    v = t * (tuple_size(tuple) - 1)
    i = min(trunc(v), tuple_size(tuple) - 2)
    a = elem(tuple, i)
    a + (elem(tuple, i + 1) - a) * (v - i)
  end

  # a bed that never climbs, `deep` metres under the lowest ground so far, from the higher end to the lower one
  defp downhill(piece, l, off, deep) do
    way = profile(piece, l, off) |> Tuple.to_list()
    back? = List.last(way) > hd(way)
    way = if back?, do: Enum.reverse(way), else: way
    {bed, _} = Enum.map_reduce(way, hd(way), fn h, low -> {min(h, low) - deep, min(h, low)} end)
    bed = (if back?, do: Enum.reverse(bed), else: bed) |> List.to_tuple()
    fn t -> along(bed, t) end
  end

  # 1 along the middle, and over the last brush's width at either end down to 0: a cut narrows and comes up to the ground there
  defp ends(d, l, t), do: smooth(0.0, min(0.3, d.r * 1.3 / l.len), t) * smooth(1.0, max(0.7, 1.0 - d.r * 1.3 / l.len), t)

  # how far beside the line water would have gone, `long` brushes a bend and `most` of one to either side
  defp winding(d, l, long, most), do: fn t -> d.r * clamp(2.5 * most * Noise.at(t * l.len / d.r / long, 1.3, d.seed), -most, most) * ends(d, l, t) end

  # `near.(t, x, z)`: the nearest place on a winding line to a point that is beside `t` of the straight one: `{t, metres}`
  defp middle(d, l, off) do
    step = max(2.0, d.r / 8)
    k = max(2, ceil(l.len / step))
    points = for(i <- 0..k, do: (t = i / k) && {l.x + l.ux * t * l.len - l.uz * off.(t), l.z + l.uz * t * l.len + l.ux * off.(t)}) |> List.to_tuple()
    far = ceil(d.r * 1.6 / (l.len / k))

    fn t, px, pz ->
      c = round(t * k)

      {best, at} =
        Enum.reduce(max(0, c - far)..min(k - 1, c + far)//1, {1.0e12, 0.0}, fn i, {best, at} ->
          {ax, az} = elem(points, i)
          {bx, bz} = elem(points, i + 1)
          {dx, dz} = {bx - ax, bz - az}
          f = clamp(((px - ax) * dx + (pz - az) * dz) / (dx * dx + dz * dz), 0.0, 1.0)
          {ex, ez} = {px - ax - dx * f, pz - az - dz * f}
          v = ex * ex + ez * ez
          if v < best, do: {v, (i + f) / k}, else: {best, at}
        end)

      {at, :math.sqrt(best)}
    end
  end

  # the mean height of the square `k` points round each point, out of running sums
  defp means(%{n: n, m: m} = piece, k) do
    row0 = Tuple.duplicate(0.0, n + 1)

    {rows, _} =
      Enum.map_reduce(0..(m - 1), row0, fn j, above ->
        {row, _} = Enum.map_reduce(0..(n - 1), 0.0, fn i, left -> (left = left + elem(piece.h, j * n + i)) && {left + elem(above, i + 1), left} end)
        row = List.to_tuple([0.0 | row])
        {row, row}
      end)

    sums = List.to_tuple([row0 | rows])

    fn i, j ->
      {a, b} = {max(0, i - k), min(n - 1, i + k) + 1}
      {c, d} = {max(0, j - k), min(m - 1, j + k) + 1}
      {up, down} = {elem(sums, c), elem(sums, d)}
      (elem(down, b) - elem(down, a) - elem(up, b) + elem(up, a)) / ((b - a) * (d - c))
    end
  end

  # the next lowest shore, until it is higher than the water may stand or lies on the rim: `{the points under water, how high it stands}`
  defp flood(piece, inside?, edge, met, wet, top) do
    if :gb_sets.is_empty(edge) do
      {wet, top}
    else
      {{h, i, j}, edge} = :gb_sets.take_smallest(edge)

      cond do
        h >= top -> {wet, top}
        not inside?.(i, j) -> {Enum.filter(wet, fn {a, b} -> at(piece, a, b) < h end), h}
        true ->
          {edge, met} =
            Enum.reduce([{1, 0}, {-1, 0}, {0, 1}, {0, -1}], {edge, met}, fn {a, b}, {edge, met} ->
              o = {i + a, j + b}
              if MapSet.member?(met, o), do: {edge, met}, else: {:gb_sets.add({at(piece, i + a, j + b), i + a, j + b}, edge), MapSet.put(met, o)}
            end)

          flood(piece, inside?, edge, met, [{i, j} | wet], top)
      end
    end
  end

  # the water there from now on, `f.(i, j, as it is)`; nil when that is how it was
  defp watered(piece, f) do
    w = each(piece, fn i, j, at -> f.(i, j, elem(piece.w, at)) end) |> List.to_tuple()
    if w == piece.w, do: nil, else: w
  end

  defp masks(piece, d), do: each(piece, fn i, j, _ -> weight(piece, d, i, j) end) |> List.to_tuple()

  defp weight(piece, d, i, j) do
    {dx, dz} = {x(piece, i) - d.x, z(piece, j) - d.z}
    q = (dx * dx + dz * dz) / (d.r * d.r)
    if q >= 1.0, do: 0.0, else: (1.0 - q) * (1.0 - q)
  end

  defp each(%{n: n, m: m}, f), do: for(j <- 0..(m - 1), i <- 0..(n - 1), do: f.(i, j, j * n + i))

  defp around, do: [{-1, 0, 1.0}, {1, 0, 1.0}, {0, -1, 1.0}, {0, 1, 1.0}, {-1, -1, 1.4142}, {1, -1, 1.4142}, {-1, 1, 1.4142}, {1, 1, 1.4142}]

  defp jitter(at, seed), do: :erlang.phash2({at, seed}, 1000) / 1000
  defp bell(q), do: (1.0 - q * q) * (1.0 - q * q)
  defp ahead(a), do: {:math.sin(a), :math.cos(a)}
  defp x(p, i), do: p.x0 + i * p.cell
  defp z(p, j), do: p.z0 + j * p.cell
  defp at(p, i, j), do: elem(p.h, (j |> max(0) |> min(p.m - 1)) * p.n + (i |> max(0) |> min(p.n - 1)))

  @doc "A piece's height at a point (m)."
  def height(p, px, pz) do
    gx = clamp((px - p.x0) / p.cell, 0.0, p.n - 1.0)
    gz = clamp((pz - p.z0) / p.cell, 0.0, p.m - 1.0)
    i = min(trunc(gx), max(0, p.n - 2))
    j = min(trunc(gz), max(0, p.m - 2))
    {fx, fz} = {gx - i, gz - j}
    (at(p, i, j) * (1 - fx) + at(p, i + 1, j) * fx) * (1 - fz) + (at(p, i, j + 1) * (1 - fx) + at(p, i + 1, j + 1) * fx) * fz
  end

  # 0 at `a`, 1 at `b` (either may be the larger)
  defp smooth(a, b, v) do
    t = clamp((v - a) / (b - a), 0.0, 1.0)
    t * t * (3.0 - 2.0 * t)
  end

  defp clamp(v, lo, hi), do: v |> max(lo) |> min(hi)
end
