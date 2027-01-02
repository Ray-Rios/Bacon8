defmodule Bacon8.Landscape do
  @keep 400
  @moduledoc """
  The ground of every game's zones, changed while the game runs (2027-01-02, the owner: "create custom tools to change the landscape
  in real-time? Mostly lock it down to admin users").

  A zone's ground stays what it was made as: a file of heights. What was changed since is kept here, for any game, by game slug and
  zone: how far each point is from how it was made (centimetres, up to 327 m either way), the ground it was painted with and how high
  water stands there (`Tools.level/1`), in squares of 64 x 64 points (`game_land_tiles`). So "as it was made" is always there to go back to, a zone made over starts clean
  (Bacon World names its zones here by their ground, not by their slug), and what a game must fetch is only what was touched.

    * **Points** are counted, not measured: `i` to the east and `j` to the south, `cell` metres apart, from wherever the game's zone
      counts them (Bacon World: from its north-west corner; the others: from their middle, so they may be below zero).
    * **The tools** are `Bacon8.Landscape.Catalogue`, what they do `Bacon8.Landscape.Tools`. `stroke/5` runs one on a piece of ground
      and keeps what it did; `commit/5` only keeps it (Bacon World runs them over the line between zones itself).
    * **Who**: admins (`allowed?/1`). A dab's numbers are held within bounds on the server; a piece is at most `max_points/0` big.
    * **Undo and redo** (`undo/2`, `redo/2`): a player's own last press, every dab of it, in every zone it touched. What others did to the
      same ground since stays. The last #{@keep} dabs of a zone are kept.
    * **Revisions**: every change takes the zone's next one; `pack/3` gives the squares newer than one, for browsers and game servers.

  The HTTP API is `Bacon8Web.Api.LandscapeController` (`/api/games/:game_slug/land/...`).
  """

  import Bitwise
  import Ecto.Query
  alias Bacon8.{Building, GamesRepo}
  alias Bacon8.Landscape.{Catalogue, Stroke, Tile, Tools}

  @side 64
  @points @side * @side
  @max_points 110_000
  @limit 32_767
  @clips :bacon8_land_clips

  def side, do: @side
  def max_points, do: @max_points

  @doc "Only admins change the land."
  def allowed?(user), do: Building.admin?(user)

  # ---------------------------------------------------------------- what is there

  @doc "The zone's revision: 0 while nothing was ever changed."
  def revision(game, zone), do: GamesRepo.one(from t in Tile, where: t.game_slug == ^game and t.zone == ^zone, select: max(t.rev)) || 0

  @doc "The revisions of many zones at once: `%{zone => revision}`, only those that were changed."
  def revisions(game, zones) do
    GamesRepo.all(from t in Tile, where: t.game_slug == ^game and t.zone in ^zones, group_by: t.zone, select: {t.zone, max(t.rev)}) |> Map.new()
  end

  @doc "The squares changed after revision `since`: `[%{tx, tz, rev, h, p, w}]`, `h` 64 x 64 signed 16-bit centimetres, `p` as many bytes, `w` as many unsigned 16-bit heights of water, or nil."
  def tiles(game, zone, since \\ 0) do
    GamesRepo.all(from t in Tile, where: t.game_slug == ^game and t.zone == ^zone and t.rev > ^since, order_by: [t.tz, t.tx])
    |> Enum.map(&open/1)
  end

  @doc """
  `tiles/3` as one file for a game to read, all little-endian: `"LAND"`, `uint32` the zone's revision, `uint32` how many squares; then each:
  `int16` tx, `int16` tz, `uint16` 1 when it has heights + 2 when it has paint + 4 when it has water, and those (8,192, 4,096 and 8,192
  bytes). A square with none is as it was made again.
  """
  def pack(game, zone, since \\ 0) do
    list = tiles(game, zone, since)
    rev = list |> Enum.map(& &1.rev) |> Enum.max(fn -> revision(game, zone) end)

    squares =
      for t <- list do
        flags = if(t.h, do: 1, else: 0) + if(t.p, do: 2, else: 0) + if(t.w, do: 4, else: 0)
        [<<t.tx::little-signed-16, t.tz::little-signed-16, flags::little-16>>, t.h || "", t.p || "", t.w || ""]
      end

    IO.iodata_to_binary(["LAND", <<rev::little-32, length(list)::little-32>>, squares])
  end

  defp open(%Tile{} = t), do: %{tx: t.tx, tz: t.tz, rev: t.rev, h: t.h && :zlib.uncompress(t.h), p: t.p && :zlib.uncompress(t.p), w: t.w && :zlib.uncompress(t.w)}

  @doc "What was changed in a rectangle of points: `{d, p, w}`, tuples of centimetres, paint and water, row by row."
  def changes(game, zone, {i0, j0, n, m}) do
    squares = squares(game, zone, {i0, j0, n, m}) |> Map.new(&{{&1.tx, &1.tz}, open(&1)})

    if squares == %{} do
      none = Tuple.duplicate(0, n * m)
      {none, none, none}
    else
      pick = fn read ->
        for(j <- j0..(j0 + m - 1), i <- i0..(i0 + n - 1), do: read.(squares[{i >>> 6, j >>> 6}], ((j &&& 63) <<< 6) + (i &&& 63))) |> List.to_tuple()
      end

      {pick.(fn s, at -> if s && s.h, do: s16(s.h, at), else: 0 end), pick.(fn s, at -> if s && s.p, do: :binary.at(s.p, at), else: 0 end),
       pick.(fn s, at -> if s && s.w, do: u16(s.w, at), else: 0 end)}
    end
  end

  @doc """
  The paint and the water of a whole square of `n` x `n` points from `{i0, j0}`: `{paint, water}`, a byte and a little-endian uint16 a point
  row by row, each nil when there is none (`lay/6` puts them on another ground).
  """
  def layers(game, zone, n, {i0, j0} \\ {0, 0}) do
    squares = squares(game, zone, {i0, j0, n, n}) |> Map.new(&{{&1.tx, &1.tz}, open(&1)})
    {whole(squares, :p, 1, n, {i0, j0}), whole(squares, :w, 2, n, {i0, j0})}
  end

  @doc "A ground as it is now: `grid` (`Bacon8.Ground.Files`), how the zone was made, with what was changed of it. Its first point is `{i0, j0}`."
  def over(%{n: n} = grid, game, zone, {i0, j0} \\ {0, 0}) do
    squares = squares(game, zone, {i0, j0, n, n}) |> Map.new(&{{&1.tx, &1.tz}, open(&1)})

    case whole(squares, :h, 2, n, {i0, j0}) do
      nil ->
        grid

      by ->
        Bacon8.Ground.Files.build(n, fn j ->
          Enum.zip_with(Bacon8.Ground.Files.row(grid, j), for(<<v::little-signed-16 <- :binary.part(by, j * n * 2, n * 2)>>, do: v), &(&1 + &2 / 100))
        end)
    end
  end

  defp whole(squares, which, wide, n, {i0, j0}) do
    if Enum.any?(squares, fn {_, s} -> s[which] end) do
      none = :binary.copy(<<0>>, @side * wide)

      for j <- j0..(j0 + n - 1) do
        for tx <- (i0 >>> 6)..((i0 + n - 1) >>> 6) do
          {a, b} = {max(i0, tx * @side), min(i0 + n, (tx + 1) * @side)}
          s = squares[{tx, j >>> 6}]
          if s && s[which], do: :binary.part(s[which], (((j &&& 63) <<< 6) + (a - tx * @side)) * wide, (b - a) * wide), else: :binary.part(none, 0, (b - a) * wide)
        end
      end
      |> IO.iodata_to_binary()
    end
  end

  @doc """
  Lays a whole square's paint and water (`layers/4`) on a zone, in place of what paint and water it had. `heights`: `:keep`, or how far each point
  is to be from how the zone was made, little-endian signed 16-bit centimetres (nil: none of them). `:ok`.
  """
  def lay(game, zone, n, {i0, j0}, paint, water, heights \\ :keep) do
    locked(game, zone, fn ->
      rev = revision(game, zone) + 1
      now = DateTime.utc_now() |> DateTime.truncate(:second)
      had = squares(game, zone, {i0, j0, n, n}) |> Map.new(&{{&1.tx, &1.tz}, &1})

      for tz <- (j0 >>> 6)..((j0 + n - 1) >>> 6), tx <- (i0 >>> 6)..((i0 + n - 1) >>> 6) do
        {p, w} = {cut(paint, 1, n, {i0, j0}, tx, tz), cut(water, 2, n, {i0, j0}, tx, tz)}
        old = had[{tx, tz}]
        h = if heights == :keep, do: old && old.h, else: cut(heights, 2, n, {i0, j0}, tx, tz)

        # (a square that was something and is nothing now is told too)
        if p || w || (heights != :keep and h != nil) || (old && (old.p || old.w || (heights != :keep and old.h))) do
          GamesRepo.insert!(%Tile{game_slug: game, zone: zone, tx: tx, tz: tz, rev: rev, h: h, p: p, w: w, inserted_at: now, updated_at: now},
            on_conflict: {:replace, [:rev, :h, :p, :w, :updated_at]}, conflict_target: [:game_slug, :zone, :tx, :tz])
        end
      end

      :ok
    end)
  end

  # one square of it, packed, or nil when nothing is there
  defp cut(nil, _, _, _, _, _), do: nil

  defp cut(bin, wide, n, {i0, j0}, tx, tz) do
    {x, z} = {tx * @side, tz * @side}
    {a, b} = {max(i0, x), min(i0 + n, x + @side)}

    for j <- z..(z + @side - 1) do
      if j < j0 or j >= j0 + n do
        :binary.copy(<<0>>, @side * wide)
      else
        [:binary.copy(<<0>>, (a - x) * wide), :binary.part(bin, ((j - j0) * n + (a - i0)) * wide, (b - a) * wide), :binary.copy(<<0>>, (x + @side - b) * wide)]
      end
    end
    |> IO.iodata_to_binary()
    |> packed()
  end

  defp s16(bin, at) do
    <<v::little-signed-16>> = :binary.part(bin, at * 2, 2)
    v
  end

  defp u16(bin, at) do
    <<v::little-16>> = :binary.part(bin, at * 2, 2)
    v
  end

  defp squares(game, zone, {i0, j0, n, m}) do
    {tx0, tx1, tz0, tz1} = {i0 >>> 6, (i0 + n - 1) >>> 6, j0 >>> 6, (j0 + m - 1) >>> 6}
    GamesRepo.all(from t in Tile, where: t.game_slug == ^game and t.zone == ^zone and t.tx >= ^tx0 and t.tx <= ^tx1 and t.tz >= ^tz0 and t.tz <= ^tz1)
  end

  # ---------------------------------------------------------------- a dab

  @doc """
  One dab by `user` in a game's zone. `params` is what the client sent (`Tools.dab/1`, and `press`); `grid` says where the zone's points
  are, `%{cell, x0, z0}` (the place of point 0, 0 in metres); `read.(i0, j0, n, m)` answers that rectangle's heights as they are (m), a
  tuple row by row; `rect` (`{i0, j0, n, m}`) when the game chose the piece itself, else the dab's own (`rect/3`). `{:ok, change}` (`commit/5`), `{:ok, :copied}`, `{:ok, :nothing}` or `{:error, text}`.
  """
  def stroke(game, zone, user, params, %{grid: grid, read: read} = opts) do
    with true <- allowed?(user) || {:error, "Only admins change the land."},
         {:ok, dab} <- dab(user, params),
         {:ok, {i0, j0, n, m} = rect} <- if(opts[:rect], do: {:ok, opts.rect}, else: rect(dab, grid, opts[:within])) do
      locked(game, zone, fn ->
        {d, p, w} = changes(game, zone, rect)
        piece = %{n: n, m: m, cell: grid.cell, x0: grid.x0 + i0 * grid.cell, z0: grid.z0 + j0 * grid.cell, h: read.(i0, j0, n, m), d: d, p: p, w: w}

        if dab.tool == "copy" do
          keep_clip(user, Tools.copy(piece, dab))
          {:ok, :copied}
        else
          {h, paint, water} = Tools.run(piece, dab)
          about = about(user, params, dab)
          # (where its points are is kept with it, for an undo to know what stands on them)
          about = put_in(about, [:params, "grid"], %{"cell" => grid.cell, "x0" => grid.x0, "z0" => grid.z0})
          with {:ok, %{} = change} <- commit(game, zone, rect, {difference(piece, h), paint, water}, about), do: {:ok, Map.put(change, :grid, grid)}
        end
      end)
    end
  end

  @doc "A client's dab, cleaned, with what the player copied when it is a stamp."
  def dab(user, params) do
    with {:ok, dab} <- Tools.dab(params) do
      case dab.tool do
        "stamp" -> if c = clip(user), do: {:ok, %{dab | clip: c}}, else: {:error, "Nothing copied yet: use Copy first."}
        _ -> {:ok, dab}
      end
    end
  end

  @doc "The points a dab needs: `{:ok, {i0, j0, n, m}}`, cut to `within` (`{i0, j0, n, m}`, the zone's own) when the zone ends somewhere."
  def rect(dab, grid, within \\ nil) do
    {w, n, e, s} = Tools.box(dab)
    {i0, i1} = {floor((w - grid.x0) / grid.cell), ceil((e - grid.x0) / grid.cell)}
    {j0, j1} = {floor((n - grid.z0) / grid.cell), ceil((s - grid.z0) / grid.cell)}

    {i0, j0, i1, j1} =
      case within do
        {a, b, c, d} -> {max(i0, a), max(j0, b), min(i1, a + c - 1), min(j1, b + d - 1)}
        nil -> {i0, j0, i1, j1}
      end

    cond do
      i1 <= i0 or j1 <= j0 -> {:error, "The brush is off the map."}
      (i1 - i0 + 1) * (j1 - j0 + 1) > @max_points -> {:error, "That is too much ground at once: a smaller brush, or a shorter line."}
      true -> {:ok, {i0, j0, i1 - i0 + 1, j1 - j0 + 1}}
    end
  end

  @doc "How far a tool's heights are from the piece's own, in whole centimetres."
  def difference(piece, h), do: for(k <- 0..(tuple_size(h) - 1), do: round((elem(h, k) - elem(piece.h, k)) * 100)) |> List.to_tuple()

  @doc "Who did it, for the log."
  def about(user, params, dab) do
    %{user_id: Map.get(user, :id), who: params["who"], press: to_string(params["press"] || Ecto.UUID.generate()) |> String.slice(0, 64), tool: dab.tool,
      params: dab |> Map.drop([:clip, :tool, :seed]) |> Map.new(fn {k, v} -> {to_string(k), v} end)}
  end

  @doc """
  Keeps what a dab did to a rectangle of points: `dh` centimetres to add, `paint` and `water` what is there from now on or nil, as tuples row
  by row. Answers `{:ok, %{zone, rev, i0, j0, n, m, h, p, w}}`: how the rectangle is now (`h` little-endian signed 16-bit centimetres from how
  the zone was made, `p` bytes or nil, `w` little-endian unsigned 16-bit or nil), which is what every client is sent, and `by`, how far each point really went (a tuple, for what stands there:
  `Bacon8.Building.settle/4`); `{:ok, :nothing}` when nothing changed. Call it inside `locked/3`.
  """
  def commit(game, zone, {i0, j0, n, m} = rect, {dh, paint, water}, about) do
    {before, _, _} = changes(game, zone, rect)
    had = squares(game, zone, rect) |> Map.new(&{{&1.tx, &1.tz}, open(&1)})
    rev = revision(game, zone) + 1
    now = DateTime.utc_now() |> DateTime.truncate(:second)
    none = :binary.copy(<<0>>, @points)

    rows =
      for tz <- (j0 >>> 6)..((j0 + m - 1) >>> 6), tx <- (i0 >>> 6)..((i0 + n - 1) >>> 6) do
        old = had[{tx, tz}]
        {oh, op, ow} = {(old && old.h) || <<none::binary, none::binary>>, (old && old.p) || none, (old && old.w) || <<none::binary, none::binary>>}

        # which of the square's points the rectangle has
        at = fn k ->
          i = (tx <<< 6) + (k &&& 63) - i0
          j = (tz <<< 6) + (k >>> 6) - j0
          if i >= 0 and j >= 0 and i < n and j < m, do: j * n + i
        end

        h =
          for k <- 0..(@points - 1), into: <<>> do
            v = s16(oh, k)

            case at.(k) do
              nil -> <<v::little-signed-16>>
              o -> <<(v + elem(dh, o)) |> max(-@limit) |> min(@limit)::little-signed-16>>
            end
          end

        p =
          if paint,
            do: for(k <- 0..(@points - 1), into: <<>>, do: <<if(o = at.(k), do: elem(paint, o), else: :binary.at(op, k))>>),
            else: op

        w =
          if water,
            do: for(k <- 0..(@points - 1), into: <<>>, do: <<if(o = at.(k), do: elem(water, o), else: u16(ow, k))::little-16>>),
            else: ow

        %{tx: tx, tz: tz, oh: oh, op: op, ow: ow, h: h, p: p, w: w}
      end
      |> Enum.filter(&(&1.h != &1.oh or &1.p != &1.op or &1.w != &1.ow))

    if rows == [] do
      {:ok, :nothing}
    else
      for r <- rows do
        GamesRepo.insert!(
          %Tile{game_slug: game, zone: zone, tx: r.tx, tz: r.tz, rev: rev, h: packed(r.h), p: packed(r.p), w: packed(r.w), updated_by: about.user_id, inserted_at: now, updated_at: now},
          on_conflict: {:replace, [:rev, :h, :p, :w, :updated_by, :updated_at]},
          conflict_target: [:game_slug, :zone, :tx, :tz]
        )
      end

      if about[:press], do: log(game, zone, rect, rows, had, about, now)
      {d, p, w} = changes(game, zone, rect)
      # (said when there is any, and when the last of it has just gone)
      painted? = paint != nil or Enum.any?(Tuple.to_list(p), &(&1 != 0))
      wet? = water != nil or Enum.any?(Tuple.to_list(w), &(&1 != 0))

      {:ok,
       %{zone: zone, rev: rev, i0: i0, j0: j0, n: n, m: m, h: for(v <- Tuple.to_list(d), into: <<>>, do: <<v::little-signed-16>>),
         p: if(painted?, do: :erlang.list_to_binary(Tuple.to_list(p))), w: if(wet?, do: for(v <- Tuple.to_list(w), into: <<>>, do: <<v::little-16>>)), by: Enum.zip_with(Tuple.to_list(d), Tuple.to_list(before), &(&1 - &2)) |> List.to_tuple()}}
    end
  end

  defp packed(bin), do: if(bin == :binary.copy(<<0>>, byte_size(bin)), do: nil, else: :zlib.compress(bin))

  # What really changed (a height at its limit changed less than was asked), square by square
  defp log(game, zone, _rect, rows, _had, about, now) do
    change =
      for r <- rows do
        %{tx: r.tx, tz: r.tz,
          dh: if(r.h != r.oh, do: for(k <- 0..(@points - 1), into: <<>>, do: <<s16(r.h, k) - s16(r.oh, k)::little-signed-32>>)),
          p0: if(r.p != r.op, do: r.op), p1: if(r.p != r.op, do: r.p), w0: if(r.w != r.ow, do: r.ow), w1: if(r.w != r.ow, do: r.w)}
      end

    GamesRepo.insert!(%Stroke{
      game_slug: game, zone: zone, press: about.press, tool: about.tool, user_id: about.user_id, who: about[:who], params: about[:params] || %{},
      change: :erlang.term_to_binary(change, compressed: 6), inserted_at: now
    })

    # a new change after an undo: what was taken back can't be done again on top of it
    GamesRepo.delete_all(from s in Stroke, where: s.game_slug == ^game and s.user_id == ^about.user_id and s.undone)

    if :rand.uniform(20) == 1 do
      last = GamesRepo.one(from s in Stroke, where: s.game_slug == ^game and s.zone == ^zone, order_by: [desc: s.id], offset: @keep, limit: 1, select: s.id)
      if last, do: GamesRepo.delete_all(from s in Stroke, where: s.game_slug == ^game and s.zone == ^zone and s.id <= ^last)
    end
  end

  @doc "Runs `fun` while nobody else changes this zone's ground."
  def locked(game, zone, fun) do
    {:ok, out} =
      GamesRepo.transaction(fn ->
        GamesRepo.query!("SELECT pg_advisory_xact_lock($1)", [:erlang.phash2({game, zone}, 2_000_000_000)])
        fun.()
      end, timeout: 30_000)

    out
  end

  # ---------------------------------------------------------------- undo and redo

  @doc "Takes `user`'s last press back, in every zone of `game` it touched: `{:ok, %{tool, changes: [change]}}` (as `commit/5`) or `{:error, text}`."
  def undo(game, user), do: again(game, user, false, -1)

  @doc "Does the press again that was last taken back."
  def redo(game, user), do: again(game, user, true, 1)

  defp again(game, user, undone?, by) do
    mine = from s in Stroke, where: s.game_slug == ^game and s.user_id == ^user.id and s.undone == ^undone?
    order = if undone?, do: [asc: :id], else: [desc: :id]

    with true <- allowed?(user) || {:error, "Only admins change the land."},
         %{press: press, tool: tool} <- GamesRepo.one(from s in mine, order_by: ^order, limit: 1, select: %{press: s.press, tool: s.tool}) do
      strokes = GamesRepo.all(from s in mine, where: s.press == ^press, order_by: s.id)

      changes =
        for {zone, list} <- Enum.group_by(strokes, & &1.zone), change = back(game, zone, list, by, user), is_map(change), do: change

      GamesRepo.update_all(from(s in Stroke, where: s.id in ^Enum.map(strokes, & &1.id)), set: [undone: not undone?])
      {:ok, %{tool: tool, changes: changes}}
    else
      nil -> {:error, if(undone?, do: "Nothing to do again.", else: "Nothing of yours to take back.")}
      e -> e
    end
  end

  # all the dabs of a press in one zone, as one change
  defp back(game, zone, strokes, by, user) do
    squares =
      strokes
      |> Enum.flat_map(&:erlang.binary_to_term(&1.change, [:safe]))
      |> Enum.group_by(&{&1.tx, &1.tz})
      |> Map.new(fn {at, list} -> {at, summed(list, by)} end)

    {{tx0, _}, {tx1, _}} = squares |> Map.keys() |> Enum.min_max_by(&elem(&1, 0))
    {{_, tz0}, {_, tz1}} = squares |> Map.keys() |> Enum.min_max_by(&elem(&1, 1))
    rect = {i0, j0, n, m} = {tx0 * @side, tz0 * @side, (tx1 - tx0 + 1) * @side, (tz1 - tz0 + 1) * @side}

    locked(game, zone, fn ->
      {_, p, w} = changes(game, zone, rect)
      get = fn k -> i = i0 + rem(k, n); j = j0 + div(k, n); {squares[{i >>> 6, j >>> 6}], ((j &&& 63) <<< 6) + (i &&& 63)} end
      all = 0..(n * m - 1)
      dh = for(k <- all, do: (case get.(k) do {%{dh: d}, at} when is_tuple(d) -> elem(d, at); _ -> 0 end)) |> List.to_tuple()

      # paint and water: back to what was there, where nobody else has been since
      layer = fn which, now, read ->
        if Enum.any?(squares, fn {_, s} -> s[which] != nil end) do
          for(k <- all, do: (case get.(k) do
            {%{^which => {a, b}}, at} -> if((v = read.(a, at)) != (to = read.(b, at)) and elem(now, k) == v, do: to, else: elem(now, k))
            _ -> elem(now, k)
          end)) |> List.to_tuple()
        end
      end

      case commit(game, zone, rect, {dh, layer.(:p, p, &:binary.at/2), layer.(:w, w, &u16/2)}, %{user_id: user.id}) do
        {:ok, %{} = change} -> with_grid(change, List.first(strokes).params["grid"])
        _ -> nil
      end
    end)
  end

  defp with_grid(change, %{"cell" => cell, "x0" => x0, "z0" => z0}), do: Map.put(change, :grid, %{cell: cell, x0: x0, z0: z0})
  defp with_grid(change, _), do: change

  defp summed(list, by) do
    dhs = for %{dh: d} when is_binary(d) <- list, do: for(<<v::little-signed-32 <- d>>, do: v * by)
    %{dh: if(dhs != [], do: Enum.zip_with(dhs, &Enum.sum/1) |> List.to_tuple()), p: from_to(list, :p0, :p1, by), w: from_to(list, :w0, :w1, by)}
  end

  # undo goes from what the last dab left to what was there before the first one: `{from, to}`, or nil when none of them touched it
  defp from_to(list, was, is, by) do
    case Enum.filter(list, & &1[is]) do
      [] -> nil
      [first | _] = some -> if by < 0, do: {List.last(some)[is], first[was]}, else: {first[was], List.last(some)[is]}
    end
  end

  @doc "The last changes in a zone, newest first: `[%{tool, who, at, undone}]`, a press a row."
  def history(game, zone, most \\ 20) do
    GamesRepo.all(
      from s in Stroke, where: s.game_slug == ^game and s.zone == ^zone, group_by: [s.press, s.tool, s.who, s.undone], order_by: [desc: max(s.id)], limit: ^most,
        select: %{tool: s.tool, who: s.who, undone: s.undone, at: max(s.inserted_at), dabs: count(s.id)}
    )
  end

  @doc "Forgets everything ever changed in a zone (its ground is gone)."
  def forget(game, zone) do
    GamesRepo.delete_all(from t in Tile, where: t.game_slug == ^game and t.zone == ^zone)
    GamesRepo.delete_all(from s in Stroke, where: s.game_slug == ^game and s.zone == ^zone)
    :ok
  end

  # ---------------------------------------------------------------- what somebody copied

  @doc false
  def ensure_clips do
    if :ets.whereis(@clips) == :undefined, do: :ets.new(@clips, [:named_table, :public, :set])
    :ok
  rescue
    ArgumentError -> :ok
  end

  def keep_clip(user, clip), do: (ensure_clips(); :ets.insert(@clips, {user.id, clip}))

  def clip(user) do
    ensure_clips()
    case :ets.lookup(@clips, user.id) do
      [{_, c}] -> c
      _ -> nil
    end
  end

  @doc "The tools of a game's window (`Catalogue.payload/1`), or nil for who may not use them."
  def payload_for(user, game \\ "bacon_world"), do: if(allowed?(user), do: Catalogue.payload(game))
end
