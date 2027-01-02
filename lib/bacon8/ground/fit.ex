defmodule Bacon8.Ground.Fit do
  @moduledoc """
  A zone's land bent near its sides to meet what lies round it (2027-01-01; Bacon World's `NewGround.fit/4`, for every game's zones).

  `around` is what stays as it is: `%{{dx, dz} => height}`, for each of the eight cells round the zone that has one,
  `height` a function of a place in **that** zone, `{u, v}` from 0 to 1 (west to east, north to south). Each side is shifted by what it is off,
  fading inward, and a corner by what the corner is off: so a side shared with a zone made at the same time comes out the same from both,
  though only one of the two has a neighbour that stays at its end.

  The shift of a side is taken apart: its lie (smooth over some 300 m, nothing left over at the corners) fades over `band` metres and six
  more for each it is off, further in some places than in others, or a lake put among mountains has a straight shore along
  the line; the small bumps on top of it are gone within `@fine_m`, or they run inland as straight streaks.
  """

  alias Bacon8.Ground.{Files, Land}

  @band 700.0
  # (the far side of a zone must not feel this one: no more than the least `warp` of its width, 4096 m; of a smaller zone as much less)
  @band_most 0.439453125
  @fine_m 90.0

  @doc """
  `land` (any number of samples to a side over `size` metres) of the zone at cell `{gx, gz}`, met with `around`. `band`: how far in it goes at least.
  """
  def fit(land, cell_at, size, around, band \\ @band)
  def fit(land, _cell_at, _size, around, _band) when around == %{}, do: land

  def fit(%{n: n} = land, {gx, gz}, size, around, band) do
    last = n - 1
    cell = size / last
    band = min(band, size * 0.171)

    own = %{
      west: fn k -> Files.at(land, 0, k) end,
      east: fn k -> Files.at(land, last, k) end,
      north: fn k -> Files.at(land, k, 0) end,
      south: fn k -> Files.at(land, k, last) end
    }

    # how far off each corner is: the mean of what the zones round it that stay say
    corner = fn {cx, cz}, {i, j} ->
      said = for dx <- [cx - 1, cx], dz <- [cz - 1, cz], {dx, dz} != {0, 0}, height = around[{dx, dz}], do: height.({if(dx < cx, do: 1.0, else: 0.0), if(dz < cz, do: 1.0, else: 0.0)})
      if said == [], do: 0.0, else: Enum.sum(said) / length(said) - Files.at(land, i, j)
    end

    nw = corner.({0, 0}, {0, 0})
    ne = corner.({1, 0}, {last, 0})
    sw = corner.({0, 1}, {0, last})
    se = corner.({1, 1}, {last, last})

    if Enum.all?([nw, ne, sw, se], &(&1 == 0.0)) and not Enum.any?([{-1, 0}, {1, 0}, {0, -1}, {0, 1}], &is_map_key(around, &1)) do
      land
    else
      # a side that stays: {its lie, its bumps}, by sample; one with nobody there is only bent at its ends (nil)
      side = fn name, cell_off, from, to ->
        if height = around[cell_off] do
          off = for k <- 0..last, do: height.(edge_of(name, k / last)) - own[name].(k)
          lie = lie_of(off, from, to, max(1, round(150.0 / cell)))
          {List.to_tuple(lie), off |> Enum.zip_with(lie, &(&1 - &2)) |> List.to_tuple()}
        end
      end

      west = side.(:west, {-1, 0}, nw, sw)
      east = side.(:east, {1, 0}, ne, se)
      north = side.(:north, {0, -1}, nw, ne)
      south = side.(:south, {0, 1}, sw, se)

      reach = fn lie -> min(band + 6.0 * abs(lie), size * @band_most) end
      # (a side nobody stands at: what its two ends are off says how far those go in)
      ends = fn a, b -> for(k <- 0..last, do: a + (b - a) * smooth(k / last)) |> List.to_tuple() end
      far = fn kept, a, b -> if(kept, do: elem(kept, 0), else: ends.(a, b)) |> Tuple.to_list() |> Enum.map(reach) |> List.to_tuple() end
      {bw, be, bn, bs} = {far.(west, nw, sw), far.(east, ne, se), far.(north, nw, ne), far.(south, sw, se)}

      # how much further in, or less far, it goes here: by the place in the world, so two zones agree along the side they share
      m = 128
      warp = for(b <- 0..m, a <- 0..m, do: 0.45 + 1.1 * Land.rough((gx + a / m) * size, (gz + b / m) * size)) |> List.to_tuple()

      warp_at = fn i, j ->
        {u, v} = {i * m / last, j * m / last}
        {a, b} = {min(trunc(u), m - 1), min(trunc(v), m - 1)}
        {fu, fv} = {u - a, v - b}
        at = b * (m + 1) + a
        top = elem(warp, at) * (1 - fu) + elem(warp, at + 1) * fu
        low = elem(warp, at + m + 1) * (1 - fu) + elem(warp, at + m + 2) * fu
        top * (1 - fv) + low * fv
      end

      fine = for(k <- 0..last, do: 1.0 - smooth(k * cell / @fine_m)) |> List.to_tuple()
      lie = fn kept, k -> if kept, do: elem(elem(kept, 0), k), else: nil end
      bump = fn kept, k, d -> if kept && elem(fine, d) > 0.0, do: elem(fine, d) * elem(elem(kept, 1), k), else: 0.0 end

      Files.build(n, fn j ->
        {lw, le} = {lie.(west, j), lie.(east, j)}

        land
        |> Files.row(j)
        |> Enum.with_index(fn h, i ->
          k = warp_at.(i, j) * cell
          {dw, de, du, dd} = {i * k / elem(bw, j), (last - i) * k / elem(be, j), j * k / elem(bn, i), (last - j) * k / elem(bs, i)}

          if dw >= 1.0 and de >= 1.0 and du >= 1.0 and dd >= 1.0 do
            h
          else
            {fw, fe, fu, fd} = {1.0 - smooth(dw), 1.0 - smooth(de), 1.0 - smooth(du), 1.0 - smooth(dd)}
            # what each side asks for here (nobody there: what its ends do), and what the corners have had twice
            {cw, ce} = {fu * nw + fd * sw, fu * ne + fd * se}
            {cu, cd} = {fw * nw + fe * ne, fw * sw + fe * se}
            {w, e} = {lw || cw, le || ce}
            {u, d} = {lie.(north, i) || cu, lie.(south, i) || cd}

            h + fw * (w - cw) + fe * (e - ce) + fu * u + fd * d +
              bump.(west, j, i) + bump.(east, j, last - i) + bump.(north, i, j) + bump.(south, i, last - j)
          end
        end)
      end)
    end
  end

  # A side's shift without its bumps: the mean over `r` samples to each side, twice, of what is left when its two ends are taken off; nothing
  # of it is at the ends (turned over there).
  defp lie_of(off, from, to, r) do
    last = length(off) - 1
    line = for k <- 0..last, do: from + (to - from) * k / last
    rest = Enum.zip_with(off, line, &(&1 - &2))
    smoothed = rest |> mean_over(r) |> mean_over(r)
    Enum.zip_with(smoothed, line, &(&1 + &2))
  end

  defp mean_over(list, r) do
    t = List.to_tuple(list)
    last = tuple_size(t) - 1
    get = fn k -> cond do k < 0 -> -elem(t, min(-k, last)); k > last -> -elem(t, max(2 * last - k, 0)); true -> elem(t, k) end end
    first = Enum.sum(for k <- -r..r, do: get.(k))

    {out, _} = Enum.map_reduce(0..last, first, fn k, sum -> {sum / (2 * r + 1), sum - get.(k - r) + get.(k + r + 1)} end)
    out
  end

  # where the neighbour touches us, `at` 0..1 along the side (from the west, or from the north)
  defp edge_of(:west, at), do: {1.0, at}
  defp edge_of(:east, at), do: {0.0, at}
  defp edge_of(:north, at), do: {at, 1.0}
  defp edge_of(:south, at), do: {at, 0.0}

  defp smooth(t), do: Land.smooth(t)
end
