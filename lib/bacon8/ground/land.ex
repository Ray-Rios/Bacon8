defmodule Bacon8.Ground.Land do
  @moduledoc """
  Land made from numbers, for any game's zones (Bacon World's world since 2026-11-02, `BaconWorld.WorldGen`; the hub's since 2027-01-01).
  One function of a place in the world (`height/4`), so zones made side by side meet by themselves whatever the order they are made in, and the
  same seed gives the same land again.

  `grid/6` is a zone of it at full detail, `sketch/6` a coarse one for a picture, a hundred times quicker.
  """

  import Bitwise

  alias Bacon8.Ground.Files

  @default_seed 8_808
  @coarse 8.0

  @typedoc """
  How the land differs from the world's own: `hills` and `mountains` in percent of it (100: as it is), `water` from -100 (the
  sea far off) to 100 (islands).
  """
  @type shape :: %{hills: number, mountains: number, water: number}
  @plain %{hills: 100, mountains: 100, water: 0}

  @doc "The world's own shape."
  def plain, do: @plain
  def default_seed, do: @default_seed

  @doc "The form's fields of a \"New ground\" (strings) as options, each within its range."
  def options(params) do
    whole = fn key, lo, hi, otherwise ->
      case Integer.parse(to_string(params[key] || "")) do
        {n, _} -> n |> max(lo) |> min(hi)
        :error -> otherwise
      end
    end

    %{
      variation: whole.("variation", 0, 9_999, 0),
      hills: whole.("hills", 0, 250, 100),
      mountains: whole.("mountains", 0, 250, 100),
      water: whole.("water", -100, 100, 0),
      nodes: if(params["nodes"] in ~w(keep clear fill), do: params["nodes"], else: "keep")
    }
  end

  @doc "The seed of a variation (`options/1`): 0 is the world's own."
  def seed(variation), do: @default_seed + variation * 1_009

  @doc """
  A zone's heights (metres): `samples` to a side over `size` metres from `corner` (`{x, z}` in the world), row 0 north. `over`: what is
  made of each (`fn world_x, world_z, height`), as they are without one. `report`: `fn stage, percent`.
  """
  def grid({wx0, wz0}, size, samples, seed, shape, opts \\ []) do
    report = opts[:report] || fn _, _ -> :ok end
    over = opts[:over]
    report.("sampling the world", 0)
    nc = round(size / @coarse) + 1
    pad = 2
    # coarse samples, -pad .. nc - 1 + pad, in world space
    coarse =
      for cj <- -pad..(nc - 1 + pad) do
        for(ci <- -pad..(nc - 1 + pad), do: height(wx0 + ci * @coarse, wz0 + cj * @coarse, seed, shape)) |> List.to_tuple()
      end

    report.("shaping the land", 30)
    :erlang.garbage_collect()
    fine_cell = size / (samples - 1)
    up = round(@coarse / fine_cell)

    # along x for every coarse row, then along z
    xs = for(row <- coarse, do: for(i <- 0..(samples - 1), do: cr_at(row, i / up + pad)) |> List.to_tuple()) |> List.to_tuple()

    # a row at a time into the grid (float32): the whole zone as floats would be over a gigabyte
    Files.build(samples, fn j ->
      if rem(j, 128) == 0, do: report.("detailing", 30 + div(j * 65, samples))
      u = j / up + pad
      k = trunc(u)
      t = u - k
      r0 = elem(xs, k - 1)
      r1 = elem(xs, k)
      r2 = elem(xs, min(k + 1, tuple_size(xs) - 1))
      r3 = elem(xs, min(k + 2, tuple_size(xs) - 1))
      wz = wz0 + j * fine_cell

      for i <- 0..(samples - 1) do
        wx = wx0 + i * fine_cell
        h = catmull(elem(r0, i), elem(r1, i), elem(r2, i), elem(r3, i), t) + detail(wx, wz, seed)
        if over, do: over.(wx, wz, h), else: h
      end
    end)
  end

  @doc """
  The same land, `n` samples to a side and without the finest detail: for a picture of it before it is made. A tenth of a second
  where `grid/6` takes ten.
  """
  def sketch({wx0, wz0}, size, n, seed, shape, opts \\ []) do
    cell = size / (n - 1)
    over = opts[:over]

    Files.build(n, fn j ->
      wz = wz0 + j * cell

      for i <- 0..(n - 1) do
        wx = wx0 + i * cell
        h = height(wx, wz, seed, shape)
        if over, do: over.(wx, wz, h), else: h
      end
    end)
  end

  defp cr_at(row, u) do
    k = trunc(u)
    t = u - k
    n = tuple_size(row)
    catmull(elem(row, max(k - 1, 0)), elem(row, k), elem(row, min(k + 1, n - 1)), elem(row, min(k + 2, n - 1)), t)
  end

  defp catmull(p0, p1, p2, p3, t) do
    t2 = t * t
    t3 = t2 * t
    0.5 * (2 * p1 + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t2 + (-p0 + 3 * p1 - 3 * p2 + p3) * t3)
  end

  # ---------------------------------------------------------------- the world function

  @doc "The land's height (m) at world position x, z."
  def height(x, z, seed \\ @default_seed, shape \\ @plain) do
    # domain warp: hills and ridges bend instead of running in grid lines
    wx = x + 420.0 * (fbm(x / 2600.0, z / 2600.0, seed + 11, 3) - 0.5)
    wz = z + 420.0 * (fbm(x / 2600.0 + 7.3, z / 2600.0 - 3.1, seed + 13, 3) - 0.5)

    # mostly land: seas where the continent value is low, a coast band, then lowlands to uplands
    continent = fbm(wx / 14000.0, wz / 14000.0, seed + 1, 3) - shape.water * 0.0014
    base = -90.0 + 250.0 * smooth((continent - 0.24) / 0.36)

    # (the grid the finer noise lies on stands askew to the map, and is bent a little: no edge of it shows)
    tx = 0.8 * x - 0.6 * z
    tz = 0.6 * x + 0.8 * z
    rx = tx + 150.0 * bends(tx / 1900.0, tz / 1900.0, seed + 11)
    rz = tz + 150.0 * bends(tx / 1900.0 + 7.3, tz / 1900.0 - 3.1, seed + 13)
    hills = worn(rx / 1100.0, rz / 1100.0, seed + 2) * 1.25 * shape.hills

    # (more than the world's own mountains also stand where it has none)
    more = max(shape.mountains - 100, 0) / 100
    mask = smooth((fbm(x / 6000.0, z / 6000.0, seed + 3, 2) - 0.42 + 0.14 * more) / 0.2)
    tall = if shape.mountains > 100, do: 760.0 * (1.0 + 0.35 * more), else: 7.6 * shape.mountains
    there = mask * smooth((continent - 0.32) / 0.25)
    ridges = if there > 0.0, do: crests(rx / 2200.0, rz / 2200.0, seed + 4) * tall * there, else: 0.0

    (base + hills + ridges) |> max(-140.0) |> min(1300.0)
  end

  @doc false
  def detail(x, z, seed), do: (vnoise(x / 14.0, z / 14.0, seed + 9) - 0.5) * 1.2

  @doc "A slow unevenness of the world, 0 to 1, the same wherever it is asked: how far new land takes to meet the old (`Bacon8.Ground.Fit`)."
  def rough(x, z), do: fbm(x / 900.0, z / 900.0, 77, 4)

  @doc false
  def fbm(x, z, seed, octaves) do
    {sum, _amp, norm} =
      Enum.reduce(0..(octaves - 1), {0.0, 1.0, 0.0}, fn o, {s, a, n} ->
        f = 1 <<< o
        {s + a * vnoise(x * f, z * f, seed + o * 101), a * 0.5, n + a}
      end)

    sum / norm
  end

  # Hills worn by water: each octave half the size of the one before and turned against it, and it does the less the steeper the land already
  # is, so slopes come out smooth with gullies down them and the roughness gathers on tops and in the flats. About -0.7 to 0.7.
  defp worn(x, z, seed), do: worn(x, z, seed, 6, 1.0, 1.0, 0.0, 0.0, 0.0, 0.0)

  defp worn(_x, _z, _seed, 0, _amp, _c, _s, _ex, _ez, sum), do: sum

  defp worn(x, z, seed, k, amp, c, s, ex, ez, sum) do
    {v, dx, dz} = gnoise(x, z, seed)
    # (the slope in the first octave's directions)
    ex = ex + dx * c + dz * s
    ez = ez - dx * s + dz * c
    sum = sum + amp * v / (1.0 + ex * ex + ez * ez)
    worn((0.8 * x - 0.6 * z) * 2.0, (0.6 * x + 0.8 * z) * 2.0, seed + 101, k - 1, amp * 0.48, c * 0.8 - s * 0.6, s * 0.8 + c * 0.6, ex, ez, sum)
  end

  # Mountain crests, 0 to 1: high where the noise crosses zero, rounded there, and each finer octave only on what stands out already. (Until
  # 2027-01-01 they were made of `vnoise`: its zero lines run along its grid, so the land was covered with square worms.)
  @crest_norm Enum.sum(for k <- 0..5, do: 0.46 ** k)
  defp crests(x, z, seed), do: crests(x, z, seed, 6, 1.0, 1.0, 0.0) / @crest_norm

  defp crests(_x, _z, _seed, 0, _amp, _w, sum), do: sum

  defp crests(x, z, seed, k, amp, w, sum) do
    {v, _, _} = gnoise(x, z, seed)
    r = max(1.0 - :math.sqrt(2.25 * v * v + 0.01), 0.0)
    r = r * r * w
    crests((0.8 * x - 0.6 * z) * 2.03, (0.6 * x + 0.8 * z) * 2.03, seed + 131, k - 1, amp * 0.46, min(r * 1.6, 1.0), sum + amp * r)
  end

  defp bends(x, z, seed) do
    {a, _, _} = gnoise(x, z, seed)
    {b, _, _} = gnoise((0.8 * x - 0.6 * z) * 2.0, (0.6 * x + 0.8 * z) * 2.0, seed + 101)
    a + 0.5 * b
  end

  # gradient noise, about -0.7 to 0.7, and its slope: a direction at each corner of the grid, nothing at the corner itself
  @ways for(k <- 0..255, do: {:math.cos(k * :math.pi() / 128), :math.sin(k * :math.pi() / 128)}) |> List.to_tuple()
  defp gnoise(x, z, seed) do
    ix = floor_i(x)
    iz = floor_i(z)
    fx = x - ix
    fz = z - iz
    u = fx * fx * fx * (fx * (fx * 6.0 - 15.0) + 10.0)
    v = fz * fz * fz * (fz * (fz * 6.0 - 15.0) + 10.0)
    du = 30.0 * fx * fx * (fx * (fx - 2.0) + 1.0)
    dv = 30.0 * fz * fz * (fz * (fz - 2.0) + 1.0)
    {ax, az} = elem(@ways, hash_i(ix, iz, seed) &&& 255)
    {bx, bz} = elem(@ways, hash_i(ix + 1, iz, seed) &&& 255)
    {cx, cz} = elem(@ways, hash_i(ix, iz + 1, seed) &&& 255)
    {dx, dz} = elem(@ways, hash_i(ix + 1, iz + 1, seed) &&& 255)
    a = ax * fx + az * fz
    b = bx * (fx - 1.0) + bz * fz
    c = cx * fx + cz * (fz - 1.0)
    d = dx * (fx - 1.0) + dz * (fz - 1.0)
    k = a - b - c + d
    uv = u * v

    {a + u * (b - a) + v * (c - a) + uv * k, ax + u * (bx - ax) + v * (cx - ax) + uv * (ax - bx - cx + dx) + du * (v * k + b - a),
     az + u * (bz - az) + v * (cz - az) + uv * (az - bz - cz + dz) + dv * (u * k + c - a)}
  end

  # value noise in [0, 1), smoothly interpolated
  defp vnoise(x, z, seed) do
    ix = floor_i(x)
    iz = floor_i(z)
    fx = x - ix
    fz = z - iz
    sx = fx * fx * (3 - 2 * fx)
    sz = fz * fz * (3 - 2 * fz)
    a = hash(ix, iz, seed)
    b = hash(ix + 1, iz, seed)
    c = hash(ix, iz + 1, seed)
    d = hash(ix + 1, iz + 1, seed)
    (a + (b - a) * sx) * (1 - sz) + (c + (d - c) * sx) * sz
  end

  defp floor_i(v) do
    t = trunc(v)
    if v < t, do: t - 1, else: t
  end

  defp hash(ix, iz, seed), do: hash_i(ix, iz, seed) / 16_777_216

  defp hash_i(ix, iz, seed) do
    h = band(ix * 374_761_393 + iz * 668_265_263 + seed * 2_246_822_519, 0xFFFFFFFF)
    h = band(bxor(h, h >>> 13) * 1_274_126_177, 0xFFFFFFFF)
    band(bxor(h, h >>> 16), 0xFFFFFF)
  end

  @doc false
  def smooth(t) do
    t = t |> max(0.0) |> min(1.0)
    t * t * (3 - 2 * t)
  end
end
