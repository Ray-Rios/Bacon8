defmodule Bacon8.Ground.SavesTest do
  # Whole grounds kept under a name, for every game (2027-01-02): what comes back is what went in, paint and water too.
  use Bacon8.DataCase, async: false

  alias Bacon8.Ground.{Files, Fit, Land, Saves, WorldCreator}
  alias Bacon8.Landscape

  defp grid(n, high \\ 60.0), do: Files.build(n, fn j -> for i <- 0..(n - 1), do: 20.0 + high * :math.sin(i / 23) * :math.cos(j / 31) + i * 0.13 end)
  defp ground(grid, extra \\ %{}), do: Map.merge(%{grid: grid, size_m: 400.0, x0: -200.0, z0: -200.0, sea: 18.0, paint: nil, water: nil}, extra)
  defp off(a, b), do: Enum.max(for j <- 0..(a.n - 1), i <- 0..(a.n - 1), do: abs(Files.at(a, i, j) - Files.at(b, i, j)))

  test "a ground kept is that ground again, to the centimetre, with its paint and water" do
    g = grid(201)
    paint = for(j <- 0..200, i <- 0..200, into: <<>>, do: <<if(i > j, do: rem(i, 11), else: 0)>>)
    water = for(j <- 0..200, i <- 0..200, into: <<>>, do: <<if(i + j < 90, do: 25_900 + i, else: 0)::little-16>>)
    {:ok, s} = Saves.keep("some_game", "z1", ground(g, %{paint: paint, water: water}), name: "  Before the river ", who: "Ana")
    assert %{name: "Before the river", who: "Ana", samples: 201, kind: "save", heights: nil} = s
    assert [%{id: id, heights: nil}] = Saves.list("some_game", "z1")
    assert id == s.id
    s = Saves.get("some_game", to_string(id))
    assert off(g, Saves.grid(s)) < 0.0051
    assert Saves.paint(s) == paint and Saves.water(s) == water
    assert <<0x89, "PNG", _::binary>> = Saves.preview(s)
    # as a game fetches it
    bin = Saves.counted(s)
    assert byte_size(bin) == 201 * 201 * 2
    <<k::little-16>> = :binary.part(bin, (70 * 201 + 33) * 2, 2)
    assert_in_delta s.lo + k * s.step, Files.at(g, 33, 70), 0.0051

    # a zone with more than 655 m between its lowest and highest point
    {:ok, high} = Saves.keep("some_game", "z1", ground(grid(101, 900.0)), name: "High")
    assert high.step > 0.02 and off(grid(101, 900.0), Saves.grid(high)) < 0.02
    assert Saves.counts("some_game") == %{"z1" => 2}

    assert {:error, _} = Saves.keep("some_game", "z1", ground(g), name: " ")
    assert {:ok, %{name: "Other"}} = Saves.rename(s, "Other")
    assert Saves.get("another_game", id) == nil
    Saves.delete(s)
    assert [%{name: "High"}] = Saves.list("some_game", "z1")
  end

  test "what is kept by itself: the last five; one given a name of its own stays" do
    g = ground(grid(33))
    all = for i <- 1..7, do: elem(Saves.auto("some_game", "z2", g, "Before #{i}"), 1)
    assert Enum.map(Saves.list("some_game", "z2"), & &1.name) == for(i <- 7..3//-1, do: "Before #{i}")
    {:ok, _} = Saves.rename(Enum.at(all, 2), "The good one")
    for i <- 8..14, do: Saves.auto("some_game", "z2", g, "Before #{i}")
    names = Enum.map(Saves.list("some_game", "z2"), & &1.name)
    assert "The good one" in names and length(names) == 6
  end

  test "a zone's paint and water move to another ground, wherever a game counts its points from" do
    # 150 points from (-75, -75): part squares on every side
    n = 150
    paint = for(j <- 0..(n - 1), i <- 0..(n - 1), into: <<>>, do: <<if(div(i, 20) == 3, do: 1 + rem(j, 10), else: 0)>>)
    water = for(j <- 0..(n - 1), i <- 0..(n - 1), into: <<>>, do: <<if(i < 9 and j < 9, do: 30_000 + i * j, else: 0)::little-16>>)
    assert Landscape.layers("some_game", "a", n, {-75, -75}) == {nil, nil}
    :ok = Landscape.lay("some_game", "a", n, {-75, -75}, paint, water)
    assert Landscape.layers("some_game", "a", n, {-75, -75}) == {paint, water}
    {_, p, w} = Landscape.changes("some_game", "a", {-75 + 65, -75 + 4, 1, 1})
    assert p == {5} and w == {0}
    # only those squares that have something are kept, and what was there before goes
    rev = Landscape.revision("some_game", "a")
    :ok = Landscape.lay("some_game", "a", n, {-75, -75}, nil, water)
    assert Landscape.layers("some_game", "a", n, {-75, -75}) == {nil, water}
    assert Landscape.revision("some_game", "a") == rev + 1
    # heights too, when they are given; and `over/4` is the ground with them
    dh = for(j <- 0..(n - 1), i <- 0..(n - 1), into: <<>>, do: <<if(i == 70 and j == 9, do: -250, else: 0)::little-signed-16>>)
    :ok = Landscape.lay("some_game", "a", n, {-75, -75}, nil, water, dh)
    flat = Files.build(n, fn _ -> List.duplicate(10.0, n) end)
    now = Landscape.over(flat, "some_game", "a", {-75, -75})
    assert_in_delta Files.at(now, 70, 9), 7.5, 0.001
    assert Files.at(now, 71, 9) == 10.0
    :ok = Landscape.lay("some_game", "a", n, {-75, -75}, nil, nil, nil)
    assert Landscape.over(flat, "some_game", "a", {-75, -75}) == flat
  end

  test "a World Creator project of any size gives its heights back" do
    g = grid(257)
    wcr = WorldCreator.project(g, "Rim", 2048)
    assert wcr =~ ~s("TerrainWidth": 2048) and not (wcr =~ ~r/"(TerrainWidth|TerrainHeight)": 4096/)
    assert {:ok, back, _} = wcr |> WorldCreator.heights() |> then(&{:ok, &1, nil})
    assert back.n == 1024
    assert_in_delta Files.at(back, 512, 512), Files.at(g, 128, 128), 0.6
  end

  test "land that stays as it is meets what is beside it" do
    land = Land.sketch({0.0, 0.0}, 2048.0, 129, Land.seed(7), Land.plain())
    beside = fn {u, v} -> 40.0 + 10 * :math.sin(u * 9) + 5 * v end
    done = Fit.fit(land, {0, 0}, 2048.0, %{{1, 0} => beside})
    for j <- [20, 64, 100], do: assert_in_delta(Files.at(done, 128, j), beside.({0.0, j / 128}), 0.01)
    # the far side never felt it
    for j <- 0..128, do: assert(Files.at(done, 0, j) == Files.at(land, 0, j))
  end
end
