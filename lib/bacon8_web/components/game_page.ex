defmodule Bacon8Web.Components.GamePage do
  @moduledoc """
  A download game's page (2026-12-12, the owner: "each of the downloadable games needs a well thought out and
  captivating page to go with its download link"; BACON8.md §9, "Download pages"). Each game's plugin renders it from its
  own `HomeLive` at `/games/<slug>`, with its own words and pictures; this component is the shared shape, so the three
  pages read as one family:

    1. the hero: the name, the line, the download button with what it is (build, size, Windows), the key art;
    2. the pitch: what the game is, in a few sentences;
    3. the features, the pictures (a click opens one full size), how to start, what it needs, questions;
    4. the download again at the foot.

  The download is the hub's `/games/<game slug>/launcher` (`LauncherDownloadController`: signed-in players only; it
  asks the others to sign in). `release_info/1` says whether a live release has one and how big it is. The pictures are
  the plugin's own (`priv/static/page/`, served at `/plugins/<slug>/page/...`) or card pictures.

  Tailwind only sees class names written out in source (assets/tailwind.config.js scans plugins/*/lib), so a page's
  colours come in `theme` as whole class strings, e.g. `%{button: "bg-orange-600 hover:bg-orange-500", ...}`.
  """
  use Phoenix.Component

  @doc """
  The live release of a game (the `games` row's slug: `rays-space-sim`, `tears_of_babylon`, `city_builder`) with a
  downloadable launcher, as `%{ready?: true, build_id:, bytes: (the whole install), download_bytes: (what the
  website hands over), released_at:}`; `%{ready?: false}` when there is none or the games database can't be reached
  (the page must still render).
  """
  def release_info(game_slug) do
    with %{} = game <- Bacon8.Games.get_game_by_slug(game_slug),
         %{} = release <- Bacon8.Games.Releases.live_release(game.id),
         %{"sha256" => _} = launcher <- release.manifest["launcher"] do
      %{
        ready?: true,
        build_id: release.build_id,
        bytes: release.total_bytes,
        download_bytes: launcher["size"],
        released_at: release.published_at
      }
    else
      _ -> %{ready?: false}
    end
  rescue
    _ -> %{ready?: false}
  end

  @doc "Bytes as people read them: 3.4 GB, 112 MB."
  def size_text(nil), do: nil
  def size_text(b) when is_integer(b) and b >= 1_073_741_824, do: "#{:erlang.float_to_binary(b / 1_073_741_824, decimals: 1)} GB"
  def size_text(b) when is_integer(b) and b >= 1_048_576, do: "#{div(b, 1_048_576)} MB"
  def size_text(b) when is_integer(b), do: "#{max(div(b, 1024), 1)} KB"
  def size_text(_), do: nil

  attr :title, :string, required: true
  attr :tagline, :string, required: true
  attr :kicker, :string, default: nil, doc: "a short line over the title (the genre)"
  attr :hero, :string, required: true, doc: "the key art (portrait or landscape)"
  attr :hero_alt, :string, default: ""
  attr :backdrop, :string, default: nil, doc: "a landscape picture behind the hero (default: the key art, blurred)"
  attr :theme, :map, required: true, doc: "class strings: button, accent (text), ring, glow (a from- gradient colour), chip"
  attr :download_href, :string, required: true
  attr :download_label, :string, default: "Download for Windows"
  attr :release, :map, required: true, doc: "release_info/1"
  attr :release_note, :string, default: nil, doc: "under the button when there is a release"
  attr :coming_soon, :string, default: "The download is coming soon.", doc: "in place of the button when there is none"
  attr :facts, :list, default: [], doc: "short chips under the hero"
  attr :signed_in?, :boolean, default: false

  slot :pitch, doc: "what the game is: a heading line in `title`, paragraphs inside" do
    attr :title, :string
  end

  slot :feature do
    attr :title, :string, required: true
    attr :kicker, :string
  end

  slot :shot do
    attr :src, :string, required: true
    attr :alt, :string
    attr :caption, :string
    attr :wide, :boolean
  end

  slot :step do
    attr :title, :string, required: true
  end

  slot :need do
    attr :label, :string, required: true
  end

  slot :faq do
    attr :q, :string, required: true
  end

  slot :extra, doc: "anything of the game's own (a leaderboard, a player's drawings), after the pictures"

  def game_page(assigns) do
    ~H"""
    <div class="gp text-gray-200">
      <%!-- 1. the hero --%>
      <section class="relative isolate overflow-hidden border-b border-white/10">
        <img src={@backdrop || @hero} alt="" aria-hidden="true" class={["absolute inset-0 -z-20 h-full w-full object-cover", is_nil(@backdrop) && "scale-110 blur-2xl opacity-60", @backdrop && "opacity-70"]} />
        <div class="absolute inset-0 -z-10 bg-gradient-to-r from-black via-black/80 to-black/30"></div>
        <div class="absolute inset-x-0 bottom-0 -z-10 h-40 bg-gradient-to-t from-black to-transparent"></div>
        <div class="mx-auto grid max-w-6xl items-center gap-10 px-6 pb-16 pt-10 md:grid-cols-[1.15fr_0.85fr] md:pt-14">
          <div>
            <.link navigate="/games" class="text-sm text-gray-400 hover:text-white">← All games</.link>
            <p :if={@kicker} class={["mt-8 text-xs font-semibold uppercase tracking-[0.25em]", @theme.accent]}>{@kicker}</p>
            <h1 class="mt-3 text-5xl font-black leading-[0.95] tracking-tight text-white md:text-7xl">{@title}</h1>
            <p class="mt-5 max-w-xl text-lg leading-relaxed text-gray-200 md:text-xl">{@tagline}</p>
            <div class="mt-8">
              <.download_button theme={@theme} href={@download_href} label={@download_label} release={@release} coming_soon={@coming_soon} note={@release_note} signed_in?={@signed_in?} />
            </div>
            <ul :if={@facts != []} class="mt-8 flex flex-wrap gap-2">
              <li :for={f <- @facts} class={["rounded-full border px-3 py-1 text-xs", @theme.chip]}>{f}</li>
            </ul>
          </div>
          <div class="relative mx-auto w-full max-w-sm md:max-w-none">
            <div class={["absolute -inset-6 -z-10 rounded-[2rem] bg-gradient-to-br to-transparent opacity-50 blur-3xl", @theme.glow]}></div>
            <img src={@hero} alt={@hero_alt} class={["w-full rounded-2xl object-cover shadow-2xl ring-1", @theme.ring]} />
          </div>
        </div>
      </section>

      <%!-- 2. the pitch --%>
      <section :for={p <- @pitch} class="mx-auto max-w-6xl px-6 py-16">
        <div class="grid gap-8 md:grid-cols-[0.9fr_1.1fr]">
          <h2 :if={p[:title]} class="text-3xl font-bold leading-tight text-white md:text-4xl">{p.title}</h2>
          <div class="space-y-4 text-base leading-relaxed text-gray-300 md:text-lg">{render_slot(p)}</div>
        </div>
      </section>

      <%!-- 3. the features --%>
      <section :if={@feature != []} class="mx-auto max-w-6xl px-6 pb-16">
        <div class="grid gap-5 sm:grid-cols-2 lg:grid-cols-3">
          <div :for={f <- @feature} class="rounded-2xl border border-white/10 bg-white/[0.03] p-6">
            <p :if={f[:kicker]} class={["text-xs font-semibold uppercase tracking-widest", @theme.accent]}>{f.kicker}</p>
            <h3 class="mt-2 text-xl font-semibold text-white">{f.title}</h3>
            <div class="mt-2 text-sm leading-relaxed text-gray-400">{render_slot(f)}</div>
          </div>
        </div>
      </section>

      <%!-- the pictures --%>
      <section :if={@shot != []} class="mx-auto max-w-6xl px-6 pb-16">
        <div class="grid gap-4 md:grid-cols-2">
          <figure :for={s <- @shot} class={["group overflow-hidden rounded-2xl border border-white/10 bg-black", s[:wide] && "md:col-span-2"]}>
            <a href={s.src} target="_blank" rel="noopener" class="block">
              <img src={s.src} alt={s[:alt] || ""} loading="lazy" class="w-full object-cover transition duration-500 group-hover:scale-[1.02]" />
            </a>
            <figcaption :if={s[:caption]} class="px-4 py-3 text-sm text-gray-400">{s.caption}</figcaption>
          </figure>
        </div>
      </section>

      {render_slot(@extra)}

      <%!-- how to start, and what it needs --%>
      <section :if={@step != [] or @need != []} class="border-y border-white/10 bg-white/[0.02]">
        <div class="mx-auto grid max-w-6xl gap-12 px-6 py-16 md:grid-cols-2">
          <div :if={@step != []}>
            <h2 class="text-2xl font-bold text-white">Start playing</h2>
            <ol class="mt-6 space-y-5">
              <li :for={{s, i} <- Enum.with_index(@step, 1)} class="flex gap-4">
                <span class={["flex h-8 w-8 flex-none items-center justify-center rounded-full text-sm font-bold text-white", @theme.button]}>{i}</span>
                <div>
                  <p class="font-semibold text-white">{s.title}</p>
                  <div class="mt-1 text-sm text-gray-400">{render_slot(s)}</div>
                </div>
              </li>
            </ol>
          </div>
          <div :if={@need != []}>
            <h2 class="text-2xl font-bold text-white">What you need</h2>
            <dl class="mt-6 divide-y divide-white/10 rounded-2xl border border-white/10">
              <div :for={n <- @need} class="grid grid-cols-[9rem_1fr] gap-4 px-5 py-3 text-sm">
                <dt class="text-gray-400">{n.label}</dt>
                <dd class="text-gray-200">{render_slot(n)}</dd>
              </div>
            </dl>
          </div>
        </div>
      </section>

      <section :if={@faq != []} class="mx-auto max-w-3xl px-6 py-16">
        <h2 class="text-2xl font-bold text-white">Questions</h2>
        <div class="mt-6 space-y-3">
          <details :for={q <- @faq} class="group rounded-xl border border-white/10 bg-white/[0.03] px-5 py-4">
            <summary class="cursor-pointer list-none font-medium text-white">
              <span class={["mr-2 inline-block transition group-open:rotate-90", @theme.accent]}>›</span>{q.q}
            </summary>
            <div class="mt-3 text-sm leading-relaxed text-gray-400">{render_slot(q)}</div>
          </details>
        </div>
      </section>

      <%!-- 4. the download again --%>
      <section class="relative isolate overflow-hidden">
        <img src={@backdrop || @hero} alt="" aria-hidden="true" class="absolute inset-0 -z-20 h-full w-full scale-110 object-cover opacity-30 blur-xl" />
        <div class="absolute inset-0 -z-10 bg-black/70"></div>
        <div class="mx-auto max-w-3xl px-6 py-20 text-center">
          <h2 class="text-3xl font-black text-white md:text-4xl">{@title}</h2>
          <p class="mx-auto mt-3 max-w-xl text-gray-300">{@tagline}</p>
          <div class="mt-8 flex justify-center">
            <.download_button theme={@theme} href={@download_href} label={@download_label} release={@release} coming_soon={@coming_soon} note={@release_note} signed_in?={@signed_in?} center />
          </div>
        </div>
      </section>
    </div>
    """
  end

  attr :theme, :map, required: true
  attr :href, :string, required: true
  attr :label, :string, required: true
  attr :release, :map, required: true
  attr :coming_soon, :string, required: true
  attr :note, :string, default: nil
  attr :signed_in?, :boolean, default: false
  attr :center, :boolean, default: false

  defp download_button(assigns) do
    ~H"""
    <div class={[@center && "text-center"]}>
      <%= if @release[:ready?] do %>
        <%!-- a plain link, not navigate: a file download, outside LiveView --%>
        <a href={@href} class={["inline-flex items-center gap-3 rounded-xl px-7 py-4 text-lg font-semibold text-white shadow-lg transition", @theme.button]}>
          <svg viewBox="0 0 24 24" class="h-5 w-5" fill="none" stroke="currentColor" stroke-width="2" aria-hidden="true"><path d="M12 3v12m0 0l-5-5m5 5l5-5M4 21h16" stroke-linecap="round" stroke-linejoin="round" /></svg>
          {@label}
        </a>
        <p class="mt-3 text-xs text-gray-400">
          Windows 10/11 · build {@release.build_id}<span :if={size_text(@release[:download_bytes])}> · {size_text(@release[:download_bytes])} download</span><span :if={size_text(@release[:bytes]) && @release[:bytes] != @release[:download_bytes]}> · {size_text(@release[:bytes])} installed</span>
        </p>
        <p :if={@note} class="mt-1 text-xs text-gray-500">{@note}</p>
        <p :if={!@signed_in?} class="mt-1 text-xs text-gray-500">You'll be asked to sign in with your Bacon8 account first.</p>
      <% else %>
        <span class="inline-flex items-center gap-3 rounded-xl border border-white/20 px-7 py-4 text-lg font-semibold text-gray-300">{@coming_soon}</span>
      <% end %>
    </div>
    """
  end
end
