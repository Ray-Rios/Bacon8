defmodule Bacon8.Landscape.Noise do
  @moduledoc "Smooth noise over the plane for the landscape's tools: the same numbers at the same place for the same seed, whichever zone asks."
  import Bitwise

  @doc "Between -1 and 1, waves about one unit long."
  def at(x, z, seed) do
    i = floor(x)
    j = floor(z)
    fx = x - i
    fz = z - j
    u = fx * fx * fx * (fx * (fx * 6 - 15) + 10)
    v = fz * fz * fz * (fz * (fz * 6 - 15) + 10)
    a = grad(i, j, seed, fx, fz)
    b = grad(i + 1, j, seed, fx - 1, fz)
    c = grad(i, j + 1, seed, fx, fz - 1)
    d = grad(i + 1, j + 1, seed, fx - 1, fz - 1)
    1.45 * ((a + (b - a) * u) * (1 - v) + (c + (d - c) * u) * v)
  end

  # one of sixteen directions, by the corner
  @dirs for(k <- 0..15, do: {:math.cos(k * :math.pi() / 8), :math.sin(k * :math.pi() / 8)}) |> List.to_tuple()
  defp grad(i, j, seed, x, z) do
    h = band(i * 374_761_393 + j * 668_265_263 + seed * 144_665, 0x3FFFFFF)
    h = band(bxor(h, h >>> 13) * 1_274_126_177, 0xFFFFFFFF)
    {dx, dz} = elem(@dirs, band(h >>> 15, 15))
    dx * x + dz * z
  end

  @doc "`octaves` of it, each half as strong and twice as fine."
  def fbm(x, z, seed, octaves), do: fbm(x, z, seed, octaves, 1.0, 0.0, 0.0)
  defp fbm(_x, _z, _seed, 0, _a, sum, norm), do: sum / norm
  defp fbm(x, z, seed, k, a, sum, norm), do: fbm(x * 2.03 + 17.1, z * 2.03 - 9.3, seed + 1, k - 1, a * 0.5, sum + a * at(x, z, seed), norm + a)

  @doc "Sharp crests and round hollows (0..1): what mountains are made of."
  def ridged(x, z, seed, octaves), do: ridged(x, z, seed, octaves, 1.0, 1.0, 0.0, 0.0)
  defp ridged(_x, _z, _seed, 0, _a, _prev, sum, norm), do: sum / norm

  defp ridged(x, z, seed, k, a, prev, sum, norm) do
    r = 1.0 - abs(at(x, z, seed))
    r = r * r
    # the finer crests only run where the coarse ones do
    ridged(x * 2.07 + 5.7, z * 2.07 + 11.9, seed + 1, k - 1, a * 0.5, r, sum + a * r * prev, norm + a)
  end
end
