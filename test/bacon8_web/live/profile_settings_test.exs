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
  @password "a-Long-password-1"

  setup do
    me = verified(password_hash: Pbkdf2.hash_pwd_salt(@password))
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

    test "refuses a name somebody else has, or one too long, and says why", %{me: me, view: view} do
      other = person("member")
      html = render_submit(form(view, "form[phx-submit=save]", user: %{name: other.name, bio: "Builds bridges"}))
      assert html =~ "This username is already taken."
      assert render_submit(form(view, "form[phx-submit=save]", user: %{name: String.duplicate("a", 300)})) =~ "at most 100"
      assert %{name: name, bio: bio} = now(me)
      assert {name, bio} == {me.name, me.bio}

      # the page is still there, and one's own name is no one else's
      assert render_submit(form(view, "form[phx-submit=save]", user: %{name: me.name, bio: "Builds bridges"})) =~ "Profile updated successfully!"
    end

    test "refuses an email address somebody else has, and says why", %{me: me, view: view} do
      other = person("member")
      html = render_submit(form(view, "form[phx-submit=save]", user: %{name: "Ada", email: other.email}))
      assert html =~ "An account with this email address already exists."
      assert html =~ "Your address is still #{me.email}"
      refute has_element?(view, "#new-email")
      assert %{name: "Ada", email: email, new_email: nil} = now(me)
      assert email == me.email
    end

    test "says at once what can't be an address", %{me: me, view: view} do
      assert render_change(form(view, "form[phx-submit=save]", user: %{email: "nobody"})) =~ "Please enter a valid email address"
      render_submit(form(view, "form[phx-submit=save]", user: %{email: ""}))
      assert %{new_email: nil} = kept = now(me)
      assert kept.email == me.email
    end

    test "takes nothing but its own fields", %{me: me, view: view} do
      render_hook(view, "save", %{
        "user" => %{"name" => "Ada", "avatar_url" => "https://example.com/tracker.png", "avatar_color" => "red", "role" => "admin", "is_admin" => "true"}
      })

      assert %{name: "Ada", avatar_url: nil, role: "member", is_admin: false, avatar_color: colour} = now(me)
      assert colour == me.avatar_color
    end
  end

  describe "a new email address" do
    setup %{me: me, view: view} do
      letters_here()
      new = "new#{System.unique_integer([:positive])}@example.com"
      html = render_submit(form(view, "form[phx-submit=save]", user: %{name: "Ada", email: new}))
      %{new: new, html: html, code: code_from_letter(new), old: me.email}
    end

    test "waits for its code, the old one shown and kept meanwhile", %{me: me, view: view, new: new, old: old, html: html} do
      assert html =~ "To change your address, type in the code we mailed to #{new}."
      assert view |> element("input[name='user[email]']") |> render() =~ old
      assert view |> element("#new-email") |> render() =~ new
      assert %{name: "Ada", email: ^old, new_email: ^new} = now(me)

      # still there on a page opened later, on both tabs, and saving the rest of the profile leaves it waiting
      {:ok, later, _html} = live(signed_in(me), "/profile?tab=email")
      assert later |> element("#new-email") |> render() =~ new
      render_submit(form(view, "form[phx-submit=save]", user: %{bio: "Builds bridges"}))
      assert %{bio: "Builds bridges", email: ^old, new_email: ^new} = now(me)
      refute_receive {:email, _}, 100
    end

    test "counts once the code is typed in", %{me: me, view: view, new: new, old: old, code: code} do
      wrong = if code == "000000", do: "111111", else: "000000"
      assert render_submit(form(view, "#new-email-code", code: wrong, password: @password)) =~ "Tries left: 4."
      assert render_submit(form(view, "#new-email-code", code: code, password: "not it")) =~ "That isn&#39;t your password. Tries left: 3."
      assert now(me).email == old
      assert render_submit(form(view, "#new-email-code", code: code, password: @password)) =~ "Your address is #{new} now."
      refute has_element?(view, "#new-email")
      assert view |> element("input[name='user[email]']") |> render() =~ new
      assert %{email: ^new, confirmed_email: ^new} = now(me)
      # the old address is told, and of the new one no more than its owner knows it by
      assert_receive {:email, %{to: [{_, ^old}], subject: "Your Bacon8 address was changed", text_body: text}}, 2_000
      assert text =~ "n***@example.com"
      refute text =~ new
    end

    test "without the password nothing happens", %{me: me, view: view, old: old, new: new} do
      refute render(view) =~ "never chose a password"
      assert view |> element("#new-email-code input[name=password]") |> render() =~ "current-password"
      assert %{email: ^old, new_email: ^new, new_email_tries: 0} = now(me)
    end

    test "another code can be asked for, and the change called off", %{me: me, view: view, new: new, old: old} do
      assert render_click(element(view, "button[phx-click=resend_new_email]")) =~ "We mailed a new code to #{new}"
      code = code_from_letter(new)
      render_click(element(view, "button[phx-click=cancel_new_email]"))
      refute has_element?(view, "#new-email")
      render_hook(view, "confirm_new_email", %{"code" => code, "password" => @password})
      assert %{email: ^old, new_email: nil} = now(me)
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
