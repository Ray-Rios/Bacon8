defmodule Bacon8.Landscape.Catalogue do
  @moduledoc """
  The tools of landscape mode (Shift+`, 2027-01-01, the owner: "just like "`" brings up the build tools ... raising/lowering terrain,
  ground biomes, weathering effects, rivers"): one list for every game. What each does to the ground is `Bacon8.Landscape.Tools`.

  `use`: how it is done with the tool in hand.
    * `hold` - it works for as long as the button is held, wherever the brush goes
    * `press` - once, where the brush is
    * `line` - from where the button goes down to where it is let go

  `icon`: the strokes of a 24 x 24 picture (an SVG path), one colour. `r`: the brush's radius (m) a tool starts with. `pick`: what else the window asks for with it (`"kind"`, `"biome"`). Undo and redo
  are buttons of the window, not tools.
  """

  @groups ["Sculpt", "Landforms", "Water", "Weathering", "Ground", "Edit"]

  @tools [
    %{id: "raise", icon: "M3 19c4 0 5-6 9-6s5 6 9 6M12 10V3M9 6l3-3 3 3", name: "Raise", group: "Sculpt", use: "hold", r: 20, about: "Lifts the ground under the brush."},
    %{id: "lower", icon: "M3 12c4 0 5 7 9 7s5-7 9-7M12 2v9M9 8l3 3 3-3", name: "Lower", group: "Sculpt", use: "hold", r: 20, about: "Sinks the ground under the brush."},
    %{id: "smooth", icon: "M3 17c4 0 5-5 9-5s5 5 9 5M5 7c3-3 6 2 9-1s4 0 5 0", name: "Smooth", group: "Sculpt", use: "hold", r: 20, about: "Takes the bumps out. A wide brush takes out wide bumps."},
    %{id: "flatten", icon: "M3 18h18M12 4v9M8 9l4 4 4-4", name: "Flatten", group: "Sculpt", use: "hold", r: 20, about: "Brings everything to the height of the spot where you began."},
    %{id: "roughen", icon: "M3 18l3-6 3 4 3-8 3 7 3-4 3 7", name: "Roughen", group: "Sculpt", use: "hold", r: 25, about: "Breaks smooth ground up into bumps and hollows."},
    %{id: "terrace", icon: "M3 19h5v-4h5v-4h5V7h3", name: "Terraces", group: "Sculpt", use: "hold", r: 40, about: "Cuts slopes into steps, as layers of rock do. A wide brush cuts high steps."},
    %{id: "ramp", icon: "M3 19h18V7z", name: "Ramp", group: "Sculpt", use: "line", r: 12, about: "An even slope from one point to another."},
    %{id: "hill", icon: "M3 18c4 0 5-11 9-11s5 11 9 11z", name: "Hill", group: "Landforms", use: "press", r: 50, about: "A round hill as wide as the brush."},
    %{id: "mountain", icon: "M2 19L9 5l4 7 2-3 7 10zM7 9l2 2 2-1", name: "Mountain", group: "Landforms", use: "press", r: 130, about: "A mountain with ridges and a peak."},
    %{id: "ridge", icon: "M2 18l4-7 3 3 4-9 4 8 2-2 3 7", name: "Ridge", group: "Landforms", use: "line", r: 40, about: "A jagged ridge from one point to another."},
    %{id: "mesa", icon: "M2 19l4-4 1-8h10l1 8 4 4z", name: "Mesa", group: "Landforms", use: "press", r: 70, about: "A flat top with steep walls."},
    %{id: "volcano", icon: "M2 19l7-10h6l7 10zM9 9c1 2 5 2 6 0M12 6V3M9 5L8 3M15 5l1-2", name: "Volcano", group: "Landforms", use: "press", r: 130, about: "A cone with a crater in its top."},
    %{id: "crater", icon: "M2 11c2-2 4-2 5-1 1 7 9 7 10 0 1-1 3-1 5 1M2 20h20", name: "Crater", group: "Landforms", use: "press", r: 25, about: "A hole with a raised rim, as a blast leaves it."},
    %{id: "dunes", icon: "M2 17c4 0 6-8 9-8 1 4 3 5 5 6 1-2 2-3 3-3 1 2 2 4 3 5M2 20h20", name: "Dunes", group: "Landforms", use: "press", r: 100, about: "Rows of dunes, blown the way you look."},
    %{id: "river", icon: "M7 2c0 5 6 5 6 10s-6 5-6 10M13 2c0 5 6 5 6 10s-6 5-6 10", name: "River", group: "Water", use: "line", r: 20, about: "A winding river with banks. It only ever runs downhill, whichever end you begin at."},
    %{id: "canyon", icon: "M2 6h6v5h2v7h4v-7h2V6h6", name: "Canyon", group: "Water", use: "line", r: 45, about: "A deep cut with stepped walls and a flat floor."},
    %{id: "basin", icon: "M2 8c4 0 4 10 10 10s6-10 10-10M6 12h12", name: "Lake", group: "Water", use: "press", r: 60, about: "A hollow with gentle shores, full of water."},
    %{id: "fill", icon: "M3 5v14h18V5M3 11c2-2 4 2 6 0s4 2 6 0 4 2 6 0", name: "Fill with water", group: "Water", use: "press", r: 60, about: "Fills the hollow under the brush up to the height you point at, or until it would run over."},
    %{id: "drain", icon: "M4 4h16l-6 8v8l-4-3v-5zM9 21h6", name: "Drain", group: "Water", use: "hold", r: 30, about: "Takes the water away."},
    %{id: "rain", icon: "M7 13a4 4 0 0 1 0-8 5 5 0 0 1 9-1 4.5 4.5 0 0 1 1 9zM8 16l-1 4M12 16l-1 4M16 16l-1 4", name: "Rain", group: "Weathering", use: "hold", r: 60, about: "Water runs off and cuts gullies where it gathers."},
    %{id: "slide", icon: "M3 4v15h18M3 4l8 8M13 13l1 1M16 15l1 1M12 17h1M9 15h1", name: "Landslide", group: "Weathering", use: "hold", r: 50, about: "What is too steep slides down and heaps up at the foot."},
    %{id: "wind", icon: "M3 9h11a3 3 0 1 0-3-3M3 13h14a3 3 0 1 1-3 3M3 17h7", name: "Wind", group: "Weathering", use: "hold", r: 50, about: "Wears crests down and draws the land out the way you look."},
    %{id: "snow", icon: "M12 3v18M4 7.5l16 9M20 7.5l-16 9", name: "Snowfall", group: "Weathering", use: "hold", r: 60, about: "Snow settles where it isn't too steep, deepest in the hollows."},
    %{id: "sand", icon: "M2 18c5 0 7-7 11-7s5 7 9 7M6 8h.1M10 5h.1M15 7h.1M19 4h.1", name: "Drifting sand", group: "Weathering", use: "hold", r: 50, about: "Sand fills the hollows and leaves the crests bare."},
    %{id: "paint", icon: "M14 4l6 6-8 8H6v-6zM12 6l6 6M4 21h16", name: "Paint", group: "Ground", use: "hold", r: 12, pick: "kind", about: "Covers the ground with one kind."},
    %{id: "biome", icon: "M12 2l6 9H6zM12 7l7 10H5zM12 17v5", name: "Biome", group: "Ground", use: "hold", r: 60, pick: "biome", about: "Lays a whole country: what lies on the flat, on the slopes and on the cliffs."},
    %{id: "road", icon: "M8 3L4 21M16 3l4 18M12 4v3M12 10v4M12 17v4", name: "Road", group: "Ground", use: "line", r: 6, pick: "kind", about: "A level way that follows the land, laid with the kind you picked."},
    %{id: "copy", icon: "M8 8h12v12H8zM4 16V4h12", name: "Copy", group: "Edit", use: "press", r: 40, about: "Takes the shape and paint under the brush."},
    %{id: "stamp", icon: "M9 3h6l-1 8h4v4H6v-4h4zM5 20h14", name: "Stamp", group: "Edit", use: "press", r: 40, about: "Sets down what you copied, turned the way you look."},
    %{id: "restore", icon: "M4 12a8 8 0 1 0 3-6M7 2v5h5", name: "Restore", group: "Edit", use: "hold", r: 30, about: "Brings the ground back to how the zone was made, paint and all."}
  ]

  # The kinds of ground, in the order of Bacon World's shader (ground-paint.ts LAYERS); painted as `index + 1`, 0 is "as made".
  @kinds ~w(meadow dry clover soil outcrop cliff scree sand snow cobbles)
  @kind_names ["Meadow", "Dry grass", "Clover", "Soil", "Mossy rock", "Cliff", "Loose stones", "Sand", "Snow", "Cobbles"]

  # A country: what lies on the flat (kind and share, laid in patches `size` metres wide), on its slopes and where it is too steep
  @biomes [
    %{id: "grassland", name: "Grassland", flat: [meadow: 6, clover: 3, dry: 1], slope: "dry", steep: "outcrop", size: 40},
    %{id: "forest", name: "Forest floor", flat: [clover: 5, soil: 3, meadow: 2], slope: "outcrop", steep: "outcrop", size: 18},
    %{id: "savanna", name: "Savanna", flat: [dry: 7, soil: 2, sand: 1], slope: "soil", steep: "cliff", size: 45},
    %{id: "swamp", name: "Swamp", flat: [soil: 5, clover: 4, outcrop: 1], slope: "soil", steep: "outcrop", size: 14},
    %{id: "highland", name: "Highlands", flat: [outcrop: 4, dry: 4, scree: 2], slope: "scree", steep: "cliff", size: 30},
    %{id: "desert", name: "Desert", flat: [sand: 9, scree: 1], slope: "sand", steep: "cliff", size: 60},
    %{id: "badlands", name: "Badlands", flat: [soil: 5, scree: 3, dry: 2], slope: "scree", steep: "cliff", size: 26},
    %{id: "tundra", name: "Tundra", flat: [snow: 5, dry: 3, scree: 2], slope: "scree", steep: "cliff", size: 28},
    %{id: "arctic", name: "Snowfield", flat: [snow: 1], slope: "snow", steep: "cliff", size: 60},
    %{id: "beach", name: "Beach", flat: [sand: 8, dry: 2], slope: "sand", steep: "outcrop", size: 35}
  ]

  # A dab: the numbers a client may send, and what the tool does without them.
  @min_r 2.0
  @max_r 150.0

  def groups, do: @groups
  @doc "Every tool, in the window's order."
  def tools, do: @tools
  @ids Enum.map(@tools, & &1.id)
  def tool?(id), do: id in @ids

  @doc "How tool `id` is used (`hold`, `press`, `line`), or nil."
  def use_of(id), do: Enum.find_value(@tools, &(&1.id == id && &1.use))

  @doc "The kinds of ground to paint with: `[%{id, name, paint}]`, `paint` the number the ground keeps."
  def kinds, do: for({k, i} <- Enum.with_index(@kinds), do: %{id: k, name: Enum.at(@kind_names, i), paint: i + 1})

  @numbers @kinds |> Enum.with_index(1) |> Map.new()
  @doc "The number a kind of ground is kept as."
  def paint(kind), do: Map.fetch!(@numbers, to_string(kind))

  @doc "The biomes, for a window: `[%{id, name, kinds}]` (`kinds`: what it lays, most first)."
  def biomes, do: for(b <- @biomes, do: %{id: b.id, name: b.name, kinds: Enum.map(b.flat, fn {k, _} -> to_string(k) end) ++ [b.slope, b.steep]} |> Map.update!(:kinds, &Enum.uniq/1))

  @laid (for b <- @biomes, into: %{} do
           all = b.flat |> Keyword.values() |> Enum.sum()
           {upto, _} = Enum.map_reduce(b.flat, 0, fn {k, share}, sum -> {{(sum + share) / all, Map.fetch!(@numbers, to_string(k))}, sum + share} end)
           {b.id, %{flat: upto, slope: Map.fetch!(@numbers, b.slope), steep: Map.fetch!(@numbers, b.steep), size: b.size}}
         end)
  @doc "How a biome is laid, or nil: `%{flat: [{share up to here, paint}], slope, steep, size}`."
  def laid(id), do: Map.get(@laid, id)

  @doc "The smallest and largest brush (m)."
  def sizes, do: {@min_r, @max_r}

  # The games that draw water at any height. In the others a river and a lake are the bed alone; what water belongs in it is kept all the
  # same (Landscape's third layer), for the day they do.
  @wet ~w(bacon_world)
  @dry %{
    "river" => %{name: "River bed", about: "A winding bed with banks, downhill all the way. Dry: this game has no water yet."},
    "basin" => %{name: "Lake bed", about: "A hollow with gentle shores. Dry: this game has no water yet."}
  }

  @doc "What a client of `game` needs to show them: every tool that does something there."
  def payload(game \\ "bacon_world") do
    tools = if game in @wet, do: tools(), else: for(t <- tools(), t.id not in ~w(fill drain), do: Map.merge(t, Map.get(@dry, t.id, %{})))
    %{groups: groups(), tools: tools, kinds: kinds(), biomes: biomes(), min_r: @min_r, max_r: @max_r}
  end
end
