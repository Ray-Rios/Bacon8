defmodule Bacon8.Ground.Turns do
  @moduledoc """
  The ways a heightmap can lie. Programs differ in which side a map begins at, and whether its lines go east or north; land that left here
  and comes back changed is still mostly itself, so it is turned when that is plainly what it is (`likely/2`).
  """

  alias Bacon8.Ground.Files

  @doc "The ways a heightmap can be turned before it is the land, and what a page calls them."
  def all do
    [none: "As it is in the file", north_south: "North and south changed over", east_west: "East and west changed over", half: "Half a turn", right: "A quarter turn to the right",
     left: "A quarter turn to the left", over: "Rows and columns changed over", over_half: "Rows and columns changed over, and half a turn"]
  end

  # where in the file the point `i`, `j` (samples from the west, from the north) of the land is
  defp turn(:none, i, j, _), do: {i, j}
  defp turn(:north_south, i, j, last), do: {i, last - j}
  defp turn(:east_west, i, j, last), do: {last - i, j}
  defp turn(:half, i, j, last), do: {last - i, last - j}
  defp turn(:right, i, j, last), do: {j, last - i}
  defp turn(:left, i, j, last), do: {last - j, i}
  defp turn(:over, i, j, _), do: {j, i}
  defp turn(:over_half, i, j, last), do: {last - j, last - i}

  @doc "The grid, turned."
  def turned(grid, :none), do: grid

  def turned(%{n: n} = g, how) do
    Files.build(n, fn j ->
      for i <- 0..(n - 1) do
        {a, b} = turn(how, i, j, n - 1)
        Files.at(g, a, b)
      end
    end)
  end

  @doc "Which way `grid` lies beside the land there now (`there.(u, v)`: its height at 0..1 from the west and the north); `:none` unless it is plainly another."
  def likely(%{n: n} = grid, there) do
    at = for j <- 0..40, i <- 0..40, do: {i, j}
    now = for {i, j} <- at, do: there.(i / 40, j / 40)

    alike =
      for {how, _} <- all(), into: %{} do
        {how, likeness(now, for({i, j} <- at, {a, b} = turn(how, i, j, 40), do: Files.at(grid, round(a / 40 * (n - 1)), round(b / 40 * (n - 1)))))}
      end

    {how, best} = Enum.max_by(alike, &elem(&1, 1))
    if best > 0.8 and best > alike.none + 0.3, do: how, else: :none
  end

  # how alike two lists of heights are, -1 to 1
  defp likeness(a, b) do
    n = length(a)
    {ma, mb} = {Enum.sum(a) / n, Enum.sum(b) / n}
    {ab, aa, bb} = Enum.zip_reduce(a, b, {0.0, 0.0, 0.0}, fn x, y, {ab, aa, bb} -> {ab + (x - ma) * (y - mb), aa + (x - ma) ** 2, bb + (y - mb) ** 2} end)
    if aa * bb > 0, do: ab / :math.sqrt(aa * bb), else: 0.0
  end
end
