defmodule Bacon8Web.ProfileSettingsTest do
  # /profile saves a person's colours, background and glass as they change them. What the browser sends lands in pages'
  # styles - an avatar's colour in everybody else's pages - so only colours, shapes and settings there are may be kept.
  use Bacon8.DataCase, async: false

  import Phoenix.ConnTest
  import Phoenix.LiveViewTest
  import Bacon8.LiveHelpers

  alias Bacon8.Accounts.User
  alias Bacon8Web.AvatarHelpers

  @endpoint Bacon8Web.Endpoint

  setup do
    me = person("member")
    {:ok, view, _html} = live(signed_in(me), "/profile")
    %{me: me, view: view}
  end

  defp now(user), do: Repo.get!(User, user.id)
  defp look(user), do: now(user).background_custom_data

  describe "the profile form" do
    test "saves the name and bio, and says so", %{me: me, view: view} do
      html = render_submit(form(view, "form[phx-submit=save]", user: %{name: "Ada", bio: "Builds bridges"}))
      assert html =~ "Profile updated successfully!"
      assert %{name: "Ada", bio: "Builds bridges"} = now(me)
    end

    test "refuses an email address somebody else has", %{me: me, view: view} do
      other = person("member")
      render_submit(form(view, "form[phx-submit=save]", user: %{email: other.email}))
      assert now(me).email == me.email
    end

    test "takes nothing but its own fields", %{me: me, view: view} do
      render_hook(view, "save", %{
        "user" => %{"name" => "Ada", "avatar_url" => "https://example.com/tracker.png", "avatar_color" => "red", "role" => "admin", "is_admin" => "true"}
      })

      assert %{name: "Ada", avatar_url: nil, role: "member", is_admin: false, avatar_color: colour} = now(me)
      assert colour == me.avatar_color
    end
  end

  describe "the avatar's look" do
    test "colour, opacity and shape are saved", %{me: me, view: view} do
      render_hook(view, "select_avatar_color", %{"color" => "#12ab9F"})
      render_hook(view, "update_avatar_opacity", %{"opacity" => "40"})
      render_change(element(view, "#avatar-shape-form"), %{"avatar_shape" => "square"})
      assert %{avatar_color: "#12ab9F", avatar_opacity: 40, avatar_shape: "square"} = now(me)
    end

    test "nothing else is", %{me: me, view: view} do
      for c <- ["red;position:fixed;inset:0", "#12345", "url(https://example.com/x.png)", "#zzzzzz", ""] do
        render_hook(view, "select_avatar_color", %{"color" => c})
      end

      for o <- ["101", "-1", "half", ""], do: render_hook(view, "update_avatar_opacity", %{"opacity" => o})
      render_hook(view, "select_avatar_shape", %{"avatar_shape" => "star"})
      kept = now(me)
      assert {kept.avatar_color, kept.avatar_opacity, kept.avatar_shape} == {me.avatar_color, me.avatar_opacity, me.avatar_shape}
    end

    test "an odd colour already saved is drawn as the default, not as a fault on every page that shows its owner" do
      html = Phoenix.LiveViewTest.rendered_to_string(AvatarHelpers.avatar_tag(%{name: "Ada", avatar_color: "red;inset:0", avatar_shape: "circle"}))
      assert html =~ "background-color: #3B82F6"
      refute html =~ "inset"
      assert AvatarHelpers.hex_to_rgba("#zzzzzz", 0.5) == "rgba(59, 130, 246, 0.5)"
      assert AvatarHelpers.hex_to_rgba("#0f8", 1) == "rgba(0, 255, 136, 1)"
      assert AvatarHelpers.hex_to_rgba("#102030", 1) == "rgba(16, 32, 48, 1)"
    end
  end

  describe "the background" do
    test "each kind is saved and shown at once", %{me: me, view: view} do
      for kind <- ~w(nebula gradient solid galaxy) do
        render_hook(view, "select_background", %{"background" => kind})
        assert_push_event(view, "background_update", %{background: ^kind, global: true})
        assert now(me).background_preference == kind
      end

      render_hook(view, "select_background", %{"background" => "disco"})
      assert now(me).background_preference == "galaxy"
    end

    test "its colours are saved, one leaving the others alone", %{me: me, view: view} do
      render_hook(view, "update_gradient_start", %{"color" => "#111111"})
      render_hook(view, "update_gradient_end", %{"color" => "#222222"})
      render_hook(view, "update_solid_color", %{"color" => "#333333"})
      assert_push_event(view, "background_update", %{custom_data: %{"solid_color" => "#333333"}})
      assert look(me) == %{"gradient_start" => "#111111", "gradient_end" => "#222222", "solid_color" => "#333333"}

      render_hook(view, "update_custom_setting", %{"_target" => ["solid_color"], "solid_color" => "#444444"})
      assert look(me)["solid_color"] == "#444444"
      render_hook(view, "update_solid_color", %{"color" => "blue; } body { display: none"})
      refute Map.has_key?(look(me), "solid_color")
    end
  end

  describe "the glass" do
    test "theme, tint, opacity and blur are saved and shown at once", %{me: me, view: view} do
      render_hook(view, "update_glass_theme", %{"theme" => "teal"})
      assert_push_event(view, "glass_theme_update", %{theme: "teal", custom_color: nil})
      render_hook(view, "update_glass_setting", %{"_target" => ["glass_opacity"], "glass_opacity" => "0.55", "glass_blur" => "20"})
      assert_push_event(view, "glass_theme_update", %{opacity: "0.55", blur: "15"})
      render_hook(view, "update_glass_setting", %{"glass_blur" => "20"})
      render_hook(view, "update_glass_custom_color", %{"color" => "#abcdef"})
      assert look(me) == %{"glass_theme" => "teal", "glass_opacity" => "0.55", "glass_blur" => "20", "glass_custom_color" => "#abcdef"}

      # a preset takes the place of the tint, which would hide it
      render_hook(view, "update_glass_theme", %{"theme" => "red"})
      assert look(me) == %{"glass_theme" => "red", "glass_opacity" => "0.55", "glass_blur" => "20"}
    end

    test "a setting there isn't, or a value it can't have, isn't kept", %{me: me, view: view} do
      render_hook(view, "update_glass_theme", %{"theme" => "</script><script>alert(1)</script>"})
      render_hook(view, "update_glass_setting", %{"_target" => ["glass_opacity"], "glass_opacity" => "1); x"})
      render_hook(view, "update_glass_setting", %{"_target" => ["anything"], "anything" => String.duplicate("a", 10_000)})
      render_hook(view, "update_custom_setting", %{"_target" => ["glass_blur"], "glass_blur" => "900"})
      assert look(me) == %{}
    end

    test "nor can one saved before get out of the page's script", %{me: me} do
      Repo.update_all(Ecto.Query.where(User, id: ^me.id), set: [background_custom_data: %{"glass_theme" => "</script><script>alert(1)</script>"}])
      refute html_response(get(signed_in(me), "/profile"), 200) =~ "<script>alert(1)"
    end
  end

  test "the tabs open, by their button and by their link", %{me: me, view: view} do
    for tab <- ~w(appearance glass_theme security email privacy notifications profile) do
      render_click(element(view, "button[phx-click=switch_tab][phx-value-tab=#{tab}]"))
      assert assigns(view).active_tab == tab
      {:ok, linked, _html} = live(signed_in(me), "/profile?tab=#{tab}")
      assert assigns(linked).active_tab == tab
    end
  end
end
