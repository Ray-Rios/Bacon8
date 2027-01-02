defmodule Bacon8.LandscapeTest do
  # The land changed while a game runs, for every game (2027-01-02): what each tool does to a piece of ground, what is kept of it,
  # who may, and undo and redo.
  use Bacon8.DataCase, async: false

  alias Bacon8.Landscape
  alias Bacon8.Landscape.{Catalogue, Tools}

  @grid %{cell: 2.0, x0: 0.0, z0: 0.0}

  defp admin, do: %{id: Ecto.UUID.generate(), role: "member", is_admin: true}
  # a slope with a bump in it
  defp made(i, j), do: 20.0 + i * 0.1 + 3.0 * :math.sin(i / 7) * :math.cos(j / 9)

  defp ground(game, zone) do
    fn i0, j0, n, m ->
      {d, _, _} = Landscape.changes(game, zone, {i0, j0, n, m})
      for(j <- 0..(m - 1), i <- 0..(n - 1), do: made(i0 + i, j0 + j) + elem(d, j * n + i) / 100) |> List.to_tuple()
    end
  end

  defp dab(tool, extra \\ %{}), do: Map.merge(%{"tool" => tool, "x" => 200.0, "z" => 200.0, "r" => 30.0, "s" => 0.5, "press" => "p1", "who" => "Ana"}, extra)
  defp go(user, params, zone \\ "z1"), do: Landscape.stroke("bacon_world", zone, user, params, %{grid: @grid, read: ground("bacon_world", zone)})
  defp at(zone, i, j), do: elem(elem(Landscape.changes("bacon_world", zone, {i, j, 1, 1}), 0), 0)
  defp paint(zone, i, j), do: elem(elem(Landscape.changes("bacon_world", zone, {i, j, 1, 1}), 1), 0)

  test "only admins, only what it knows, and only so much" do
    for who <- [%{id: Ecto.UUID.generate(), role: "gm", is_admin: false}, %{id: Ecto.UUID.generate(), role: "guest"}, nil] do
      assert {:error, "Only admins change the land."} = go(who, dab("raise"))
      assert Landscape.payload_for(who) == nil
    end

    a = admin()
    assert %{tools: [_ | _], biomes: [_ | _], kinds: kinds, max_r: most} = Landscape.payload_for(a)
    # a game without water has no tools for water alone, and says what the others leave there
    ids = fn game -> Enum.map(Landscape.payload_for(a, game).tools, & &1.id) end
    assert ids.("bacon_world") -- ids.("tears_of_babylon") == ~w(fill drain)
    assert Enum.find(Landscape.payload_for(a, "tears_of_babylon").tools, &(&1.id == "river")).name == "River bed"
    assert length(kinds) == 10
    assert {:error, _} = go(a, dab("teleport"))
    assert {:error, _} = go(a, dab("raise", %{"x" => "here"}))
    assert {:error, "Hold the button" <> _} = go(a, dab("ramp"))
    assert {:error, "That is" <> _} = go(a, dab("canyon", %{"x2" => 5000.0, "z2" => 200.0}))
    assert {:error, "Nothing copied" <> _} = go(a, dab("stamp"))
    assert Landscape.revision("bacon_world", "z1") == 0
    # a brush as wide as the client likes is as wide as the server allows
    {:ok, d} = Tools.dab(dab("raise", %{"r" => 9000.0, "s" => 50}))
    assert d.r == most and d.s == 1.0
    # and the largest of them fits
    for s <- Catalogue.tools() do
      {:ok, d} = Tools.dab(dab(s.id, %{"r" => 9000.0, "x2" => 540.0, "z2" => 260.0, "x" => 300.0}))
      assert {:ok, {_, _, n, m}} = Landscape.rect(d, @grid)
      assert n * m <= Landscape.max_points(), s.id
    end
  end

  test "every tool changes the ground under its brush and nothing beyond it, and heights stay numbers" do
    n = 121
    h = for(j <- 0..(n - 1), i <- 0..(n - 1), do: made(i, j)) |> List.to_tuple()
    none = Tuple.duplicate(0, n * n)
    piece = %{n: n, m: n, cell: 2.0, x0: 0.0, z0: 0.0, h: h, d: Tuple.duplicate(150, n * n), p: none, w: Tuple.duplicate(26_000, n * n)}
    {:ok, c} = Tools.dab(dab("copy", %{"x" => 120.0, "z" => 120.0}))
    clip = Tools.copy(%{piece | p: Tuple.duplicate(3, n * n)}, c)

    for s <- Catalogue.tools(), s.id != "copy" do
      {:ok, d} = Tools.dab(dab(s.id, %{"x" => 90.0, "z" => 120.0, "x2" => 150.0, "z2" => 130.0, "r" => 24.0, "kind" => 9, "a" => 0.7}))
      {h2, p2, w2} = Tools.run(piece, %{d | clip: clip})
      assert tuple_size(h2) == n * n
      {west, north, east, south} = Tools.box(d)

      changed =
        for k <- 0..(n * n - 1), abs(elem(h2, k) - elem(h, k)) > 0.001 or (p2 != nil and elem(p2, k) != 0) or (w2 != nil and elem(w2, k) != 26_000) do
          assert is_float(elem(h2, k)) and abs(elem(h2, k)) < 200
          {x, z} = {rem(k, n) * 2.0, div(k, n) * 2.0}
          assert x > west and x < east and z > north and z < south, "#{s.id} at #{x}, #{z}"
          k
        end

      assert changed != [] or s.id in ~w(slide fill), s.id
    end
  end

  test "raise and lower, flatten and smooth do what they say" do
    n = 61
    piece = fn f -> %{n: n, m: n, cell: 2.0, x0: 0.0, z0: 0.0, h: for(j <- 0..(n - 1), i <- 0..(n - 1), do: f.(i, j)) |> List.to_tuple(), d: nil, p: nil, w: Tuple.duplicate(0, n * n)} end
    mid = 30 * n + 30
    brush = fn t, e -> {:ok, d} = Tools.dab(Map.merge(dab(t), Map.merge(%{"x" => 60.0, "z" => 60.0, "r" => 40.0}, e))); d end
    flat = piece.(fn _, _ -> 10.0 end)
    {up, _, _} = Tools.run(flat, brush.("raise", %{}))
    {down, _, _} = Tools.run(flat, brush.("lower", %{}))
    assert elem(up, mid) > 10.2 and elem(down, mid) < 9.8
    assert_in_delta elem(up, mid) - 10, 10 - elem(down, mid), 1.0e-9
    assert elem(up, mid) > elem(up, mid + 10)

    bumpy = piece.(fn i, j -> 10.0 + rem(i + j, 2) end)
    spread = fn h -> Enum.max(for(k <- -3..3, do: elem(h, mid + k))) - Enum.min(for(k <- -3..3, do: elem(h, mid + k))) end
    {s, _, _} = Tools.run(bumpy, brush.("smooth", %{"s" => 1.0}))
    assert spread.(s) < 0.2
    {f, _, _} = Enum.reduce(1..12, {bumpy.h, nil, nil}, fn _, {h, _, _} -> Tools.run(%{bumpy | h: h}, brush.("flatten", %{"s" => 1.0, "level" => 14.0})) end)
    assert_in_delta elem(f, mid), 14.0, 0.02
  end

  test "a river bed only ever runs downhill" do
    n = 201
    h = for(j <- 0..(n - 1), i <- 0..(n - 1), do: made(i, j)) |> List.to_tuple()
    piece = %{n: n, m: n, cell: 2.0, x0: 0.0, z0: 0.0, h: h, d: nil, p: nil, w: Tuple.duplicate(0, n * n)}
    {:ok, d} = Tools.dab(dab("river", %{"x" => 360.0, "z" => 200.0, "x2" => 40.0, "z2" => 200.0, "r" => 24.0}))
    {h2, _, _} = Tools.run(piece, d)
    # the lowest point across it, from the high end to the low one (the ends come up to the ground)
    low = for i <- 150..50//-1, do: Enum.min(for(j <- 70..130, do: elem(h2, j * n + i)))
    for [a, b] <- Enum.chunk_every(low, 2, 1, :discard), do: assert(b <= a + 0.25)
    assert hd(low) < Enum.min(for(j <- 70..130, do: elem(h, j * n + 150)))
  end

  # how deep the water is at each point of a piece after a dab: {depth, i, j}, only where there is some
  defp wet(h, w, n), do: for(k <- 0..(tuple_size(h) - 1), elem(w, k) > 0, (deep = Tools.level(elem(w, k)) - elem(h, k)) > 0, do: {deep, rem(k, n), div(k, n)})

  test "a river runs between its banks, a lake in its hollow, and water fills a hollow no higher than its lowest shore" do
    n = 201
    zero = Tuple.duplicate(0, n * n)
    piece = fn f -> %{n: n, m: n, cell: 2.0, x0: 0.0, z0: 0.0, h: for(j <- 0..(n - 1), i <- 0..(n - 1), do: f.(i, j)) |> List.to_tuple(), d: zero, p: zero, w: zero} end
    dry? = fn h, w, set -> Enum.all?(set, fn {_, i, j} -> Enum.all?([{1, 0}, {-1, 0}, {0, 1}, {0, -1}], fn {a, b} -> k = (j + b) * n + i + a; elem(w, k) > 0 or elem(h, k) >= 0 and elem(h, k) + 0.06 >= Tools.level(elem(w, j * n + i)) end) end) end

    # straight down a slope, and along one
    for {to, slope, drop} <- [{%{"x2" => 60.0, "z2" => 200.0}, 0.1, 3}, {%{"x2" => 340.0, "z2" => 340.0}, 0.15, nil}] do
      land = piece.(fn i, j -> 60.0 + i * slope + 1.5 * :math.sin(i / 9) * :math.cos(j / 7) end)
      {:ok, d} = Tools.dab(dab("river", Map.merge(%{"x" => 340.0, "z" => 60.0, "r" => 20.0, "s" => 0.7}, to)))
      {h, nil, w} = Tools.run(land, d)
      river = wet(h, w, n)
      assert length(river) > 400
      assert Enum.max(river) |> elem(0) > 1.2 and Enum.max(river) |> elem(0) < 6
      assert dry?.(h, w, river), "it stands over its bank"
      # it comes down with the slope
      if drop do
        levels = for {_, i, j} <- river, do: {i, Tools.level(elem(w, j * n + i))}
        assert elem(Enum.min(levels), 1) < elem(Enum.max(levels), 1) - drop
      end
    end

    flat = piece.(fn i, j -> 40.0 + 0.3 * :math.sin(i / 5) * :math.cos(j / 6) end)
    {:ok, d} = Tools.dab(dab("basin", %{"x" => 200.0, "z" => 200.0, "r" => 50.0}))
    {h, nil, w} = Tools.run(flat, d)
    lake = wet(h, w, n)
    assert Enum.max(lake) |> elem(0) > 8
    assert dry?.(h, w, lake)
    assert lake |> Enum.map(fn {_, i, j} -> elem(w, j * n + i) end) |> Enum.uniq() |> length() == 1

    # a bowl with a notch in its side: it would run out through the notch
    bowl = piece.(fn i, j -> r = :math.sqrt((i - 100) ** 2 + (j - 100) ** 2); if(i > 100 and abs(j - 100) < 2 and r > 10, do: 23.0, else: 20.0 + min(12.0, r * r / 60)) end)
    {:ok, d} = Tools.dab(dab("fill", %{"x" => 200.0, "z" => 200.0, "r" => 60.0, "level" => 30.0}))
    {h, nil, w} = Tools.run(bowl, d)
    pool = wet(h, w, n)
    assert pool != [] and h == bowl.h
    assert_in_delta Enum.max(pool) |> elem(0), 3.0, 0.05
    # and only up to where one points, when that is lower
    {_, nil, w} = Tools.run(bowl, %{d | level: 21.5})
    assert_in_delta wet(h, w, n) |> Enum.max() |> elem(0), 1.5, 0.05
    # drained
    {:ok, d} = Tools.dab(dab("drain", %{"x" => 200.0, "z" => 200.0, "r" => 70.0}))
    assert {_, nil, gone} = Tools.run(%{bowl | w: w}, d)
    assert wet(h, gone, n) == []
  end

  test "kept apart from the ground, square by square, and only what is newer is sent" do
    a = admin()
    # over the corner of four squares (point 128, 128)
    assert {:ok, c} = go(a, dab("hill", %{"x" => 256.0, "z" => 256.0}))
    assert c.rev == 1 and byte_size(c.h) == c.n * c.m * 2 and c.p == nil
    assert Enum.map(Landscape.tiles("bacon_world", "z1"), &{&1.tx, &1.tz}) == [{1, 1}, {2, 1}, {1, 2}, {2, 2}]
    top = at("z1", 128, 128)
    assert top > 500
    <<v::little-signed-16>> = :binary.part(c.h, ((128 - c.j0) * c.n + 128 - c.i0) * 2, 2)
    assert v == top

    assert {:ok, %{rev: 2, p: p}} = go(a, dab("paint", %{"kind" => 9, "x" => 60.0, "z" => 60.0, "press" => "p2"}))
    assert is_binary(p)
    assert paint("z1", 30, 30) == 9 and at("z1", 30, 30) == 0
    assert [%{tx: 0, tz: 0, h: nil, rev: 2}] = Landscape.tiles("bacon_world", "z1", 1)
    assert <<"LAND", 2::little-32, 5::little-32, _::binary>> = Landscape.pack("bacon_world", "z1")
    assert <<"LAND", 2::little-32, 1::little-32, 0::little-signed-16, 0::little-signed-16, 2::little-16, one::binary>> = Landscape.pack("bacon_world", "z1", 1)
    assert byte_size(one) == 4096
    assert <<"LAND", 2::little-32, 0::little-32>> = Landscape.pack("bacon_world", "z1", 2)
    # a biome lays more than one kind, a cliff's on a cliff
    {:ok, c} = go(a, dab("biome", %{"biome" => "badlands", "x" => 600.0, "z" => 600.0, "r" => 100.0, "s" => 1.0, "press" => "p3"}), "z3")
    assert length(Enum.uniq(:binary.bin_to_list(c.p))) >= 4
    # water is its third layer, and an undo drains it
    assert {:ok, %{w: w} = lake} = go(a, dab("basin", %{"x" => 300.0, "z" => 300.0, "press" => "p4"}), "z4")
    assert byte_size(w) == lake.n * lake.m * 2
    assert <<"LAND", 1::little-32, _::binary-8, 5::little-16, _::binary>> = Landscape.pack("bacon_world", "z4")
    assert Enum.any?(Tuple.to_list(elem(Landscape.changes("bacon_world", "z4", {140, 140, 20, 20}), 2)), &(&1 > 0))
    {:ok, %{changes: [%{w: w}]}} = Landscape.undo("bacon_world", a)
    assert is_binary(w) and Enum.all?(:binary.bin_to_list(w), &(&1 == 0))
    assert Enum.all?(Landscape.tiles("bacon_world", "z4"), &(&1.w == nil and &1.h == nil))
    {:ok, _} = Landscape.redo("bacon_world", a)
    assert Enum.any?(Landscape.tiles("bacon_world", "z4"), &is_binary(&1.w))
    # other zones and other games know nothing of it
    assert Landscape.revisions("bacon_world", ["z1", "z2"]) == %{"z1" => 2}
    assert Landscape.revision("tears_of_babylon", "z1") == 0
    # an account that left: nothing of a zone is kept when its ground goes
    Landscape.forget("bacon_world", "z1")
    assert Landscape.tiles("bacon_world", "z1") == [] and Landscape.history("bacon_world", "z1") == []
  end

  test "undo takes the whole press back, leaves what others did, and redo does it again" do
    {ana, ben} = {admin(), admin()}
    for _ <- 1..3, do: {:ok, _} = go(ana, dab("raise"))
    raised = at("z1", 100, 100)
    assert {:ok, _} = go(ben, dab("raise", %{"press" => "b1"}))
    both = at("z1", 100, 100)
    assert both > raised
    assert {:ok, _} = go(ana, dab("paint", %{"kind" => 8, "press" => "p2"}))

    assert {:ok, %{tool: "paint", changes: [c]}} = Landscape.undo("bacon_world", ana)
    assert paint("z1", 100, 100) == 0 and c.rev == 6
    assert {:ok, %{tool: "raise"}} = Landscape.undo("bacon_world", ana)
    assert_in_delta at("z1", 100, 100), both - raised, 1
    assert {:error, "Nothing of yours" <> _} = Landscape.undo("bacon_world", ana)

    assert {:ok, %{tool: "raise"}} = Landscape.redo("bacon_world", ana)
    assert at("z1", 100, 100) == both
    assert {:ok, %{tool: "paint"}} = Landscape.redo("bacon_world", ana)
    assert paint("z1", 100, 100) == 8
    assert {:error, "Nothing to do again."} = Landscape.redo("bacon_world", ana)

    # something new after an undo: what was taken back stays so
    {:ok, _} = Landscape.undo("bacon_world", ana)
    {:ok, _} = go(ana, dab("lower", %{"press" => "p3"}))
    assert {:error, _} = Landscape.redo("bacon_world", ana)
    assert [%{tool: "lower", who: "Ana"} | _] = Landscape.history("bacon_world", "z1")
  end

  test "restore brings the ground back to how it was made, paint and all" do
    a = admin()
    {:ok, _} = go(a, dab("mountain"))
    {:ok, _} = go(a, dab("paint", %{"kind" => 9}))
    for _ <- 1..30, do: go(a, dab("restore", %{"r" => 60.0, "s" => 1.0, "press" => "r"}))
    {d, p, _} = Landscape.changes("bacon_world", "z1", {88, 88, 25, 25})
    assert Enum.max(Enum.map(Tuple.to_list(d), &abs/1)) <= 2
    assert Enum.all?(Tuple.to_list(p), &(&1 == 0))
  end

  test "copied here, stamped there" do
    a = admin()
    {:ok, _} = go(a, dab("hill", %{"r" => 20.0}))
    assert {:ok, :copied} = go(a, dab("copy"))
    assert Landscape.revision("bacon_world", "z1") == 1
    assert {:ok, _} = go(a, dab("stamp", %{"x" => 600.0, "z" => 600.0, "press" => "s"}), "z2")
    # as high over its foot as the one it was taken from
    here = made(100, 100) + at("z1", 100, 100) / 100 - (made(108, 100) + at("z1", 108, 100) / 100)
    there = made(300, 300) + at("z2", 300, 300) / 100 - (made(308, 300) + at("z2", 308, 300) / 100)
    assert_in_delta here, there, 0.6
  end
end
