defmodule ChatChannelsWeb.ChatLive.Channels do
  @moduledoc """
  The chat page's channels: making, naming, ordering and deleting them, and their icons.
  `ChatChannelsWeb.ChatLive` hands these events over.
  """
  use Bacon8Web, :verified_routes
  import Phoenix.Component
  import Phoenix.LiveView
  import ChatChannelsWeb.ChatLive.Shared
  require Logger
  alias Phoenix.PubSub

  def handle_event("toggle_create_channel", _params, socket) do
    {:noreply, assign(socket, show_create_channel_form: !socket.assigns.show_create_channel_form)}
  end

  def handle_event("save_channel", %{"channel" => channel_params}, socket) do
    user = socket.assigns.current_user

    case ChatChannels.create_user_channel(user, channel_params) do
      {:ok, channel} ->
        # Subscribe to the new channel
        PubSub.subscribe(Bacon8.PubSub, "channel:#{channel.id}")

        socket = assign(socket,
          show_create_channel_form: false,
          current_channel: channel,
          page_title: "Chat - #{channel.name}"
        )
        |> stream(:messages, [], reset: true, dom_id: fn m -> "messages-#{m.id}" end)

        {:noreply, push_patch(socket, to: "/chat/#{channel.id}")}

      {:error, changeset} ->
        {:noreply, assign(socket, channel_form: to_form(changeset))}
    end
  end

  def handle_event("reorder_channels", %{"group" => _group, "ids" => ids}, socket) do
    user = socket.assigns.current_user

    try do
      # Update user preference instead of global order
      {:ok, _settings} = ChatChannels.reorder_channels(user, ids)

      # Re-sort channels based on new user preference
      {public_channels, private_channels} = sort_channels(socket.assigns.public_channels, socket.assigns.private_channels, user)

      {:noreply, assign(socket, public_channels: public_channels, private_channels: private_channels)}
    rescue
      e ->
        Logger.error("Failed to reorder channels: #{inspect(e)}")
        {:noreply, put_flash(socket, :error, "Failed to reorder channels")}
    end
  end

  # Channel CRUD Events
  def handle_event("show_create_channel", _params, socket) do
    user = socket.assigns.current_user

    if user && (user.is_admin || user.role in ["admin", "gm"]) do
      {:noreply, assign(socket, show_create_channel_form: true)}
    else
      {:noreply, put_flash(socket, :error, "You don't have permission to create channels.")}
    end
  end

  def handle_event("hide_create_channel", _params, socket) do
    {:noreply, assign(socket, show_create_channel_form: false, channel_form: to_form(ChatChannels.change_channel(%ChatChannels.Channel{})))}
  end

  def handle_event("validate_channel", %{"channel" => channel_params}, socket) do
    changeset =
      %ChatChannels.Channel{}
      |> ChatChannels.change_channel(channel_params)
      |> Map.put(:action, :validate)

    {:noreply, assign(socket, channel_form: to_form(changeset, action: :validate))}
  end

  def handle_event("create_channel", %{"channel" => channel_params}, socket) do
    user = socket.assigns.current_user

    # Check if user has permission to create channels
    if user && (user.is_admin || user.role in ["admin", "gm"]) do
      case ChatChannels.create_channel(channel_params) do
        {:ok, channel} ->
          # Refresh channel lists after creation
          all_channels = ChatChannels.list_channels()
          user_owned = ChatChannels.list_user_owned_channels(user.id)
          user_member = ChatChannels.list_user_member_channels(user.id)

          {public_system_channels, private_system_channels} = Enum.split_with(all_channels, fn ch ->
            !ch.is_private
          end)

          visible_private_system = Enum.filter(private_system_channels, fn ch ->
            ChatChannels.is_channel_member?(ch.id, user.id) || ch.owner_id == user.id || user.is_admin
          end)

          all_private_channels = (user_owned ++ user_member ++ visible_private_system) |> Enum.uniq_by(& &1.id)

          {:noreply,
           socket
           |> assign(show_create_channel_form: false, channel_form: to_form(ChatChannels.change_channel(%ChatChannels.Channel{})))
           |> assign(public_channels: public_system_channels, private_channels: all_private_channels)
           |> put_flash(:info, "Channel '#{channel.name}' created successfully!")}

        {:error, changeset} ->
          {:noreply, assign(socket, channel_form: to_form(changeset))}
      end
    else
      {:noreply,
       socket
       |> assign(show_create_channel_form: false)
       |> put_flash(:error, "You don't have permission to create channels. Contact an admin.")}
    end
  end

  def handle_event("show_delete_channel_confirm", _params, socket) do
    if can_delete_channel?(socket.assigns.current_user, socket.assigns.current_channel) do
      {:noreply, assign(socket, show_delete_channel_confirm: true)}
    else
      {:noreply, put_flash(socket, :error, "You do not have permission to delete this channel.")}
    end
  end

  def handle_event("cancel_delete_channel", _params, socket) do
    {:noreply, assign(socket, show_delete_channel_confirm: false)}
  end

  def handle_event("confirm_delete_channel", _params, socket) do
    user = socket.assigns.current_user
    channel = socket.assigns.current_channel

    if can_delete_channel?(user, channel) do
      case ChatChannels.delete_channel_by_user(user, channel) do
        {:ok, _} ->
          # Refresh channel lists
          all_channels = ChatChannels.list_channels()
          user_owned = ChatChannels.list_user_owned_channels(user.id)
          user_member = ChatChannels.list_user_member_channels(user.id)

          {public_system_channels, private_system_channels} = Enum.split_with(all_channels, fn ch ->
            !ch.is_private
          end)

          visible_private_system = Enum.filter(private_system_channels, fn ch ->
            ChatChannels.is_channel_member?(ch.id, user.id) || ch.owner_id == user.id || user.is_admin
          end)

          all_private_channels = (user_owned ++ user_member ++ visible_private_system) |> Enum.uniq_by(& &1.id)

          # Navigate to default channel
          default = List.first(public_system_channels) || List.first(all_private_channels) || ChatChannels.get_or_create_default_channel()

          {:noreply,
           socket
           |> assign(
             public_channels: public_system_channels,
             private_channels: all_private_channels,
             current_channel: default,
             show_delete_channel_confirm: false
           )
           |> stream(:messages, ChatChannels.list_messages(default.id), reset: true, dom_id: fn m -> "messages-#{m.id}" end)
           |> put_flash(:info, "Channel '#{channel.name}' deleted successfully. All messages and files have been removed.")
           |> push_navigate(to: ~p"/chat/#{default.id}")}

        {:error, :protected_channel} ->
          {:noreply,
           socket
           |> assign(show_delete_channel_confirm: false)
           |> put_flash(:error, "The General channel cannot be deleted")}

        {:error, _} ->
          {:noreply,
           socket
           |> assign(show_delete_channel_confirm: false)
           |> put_flash(:error, "Failed to delete channel")}
      end
    else
        {:noreply,
         socket
         |> assign(show_delete_channel_confirm: false)
         |> put_flash(:error, "You don't have permission to delete this channel")}
    end
  end

  def handle_event("delete_channel", %{"channel_id" => channel_id}, socket) do
    user = socket.assigns.current_user

    # Ensure channel exists
    channel = ChatChannels.get_channel!(channel_id)

    # Protect General channel
    if String.downcase(channel.name) == "general" do
      {:noreply, put_flash(socket, :error, "The General channel cannot be deleted")}
    else
      # Only owner, admin, gm, or editor can delete a channel
      can_delete = (Map.has_key?(channel, :owner_id) && channel.owner_id == user.id) or
           (Map.has_key?(channel, :created_by_id) && channel.created_by_id == user.id) or
           Map.get(user, :is_admin, false) or
           user.role in ["admin", "gm", "editor"]

      if can_delete do
        case ChatChannels.delete_channel_by_user(user, channel) do
        {:ok, _} ->
          # Refresh channel lists
          all_channels = ChatChannels.list_channels()
          {public_channels, all_private_unfiltered} = Enum.split_with(all_channels, fn ch -> !ch.is_private end)
          private_channels = Enum.filter(all_private_unfiltered, fn ch -> can_access_channel?(ch, user) end)

          socket = assign(socket,
            public_channels: public_channels,
            private_channels: private_channels
          )

      # If deleted channel was current, navigate to default
      if socket.assigns.current_channel.id == channel.id do
        default = ChatChannels.get_or_create_default_channel()
        {:noreply, socket |> assign(current_channel: default) |> stream(:messages, ChatChannels.list_messages(default.id), reset: true, dom_id: fn m -> "messages-#{m.id}" end) |> push_navigate(to: ~p"/chat/#{default.id}")}
      else
        {:noreply, put_flash(socket, :info, "Channel deleted")}
      end

        {:error, :protected_channel} ->
          {:noreply, put_flash(socket, :error, "The General channel cannot be deleted")}

        {:error, :forbidden} ->
          {:noreply, put_flash(socket, :error, "You don't have permission to delete this channel")}

        {:error, _} ->
          {:noreply, put_flash(socket, :error, "Failed to delete channel")}
        end
      else
        {:noreply, put_flash(socket, :error, "You don't have permission to delete this channel")}
      end
    end
  end

  # Reply handlers
  # (Removed duplicate start_reply and cancel_reply handlers)


  def handle_event("validate_channel_icon", _params, socket) do
    {:noreply, socket}
  end

  def handle_event("remove_channel_icon", _params, socket) do
    user = socket.assigns.current_user
    channel = socket.assigns.current_channel

    if ChatChannels.can_manage_channel?(user, channel) do
      case ChatChannels.update_channel(channel, %{icon_path: nil}) do
        {:ok, updated_channel} ->
          {:noreply, assign(socket, current_channel: updated_channel) |> put_flash(:info, "Channel icon removed")}
        {:error, _} ->
          {:noreply, put_flash(socket, :error, "Failed to remove channel icon")}
      end
    else
      {:noreply, put_flash(socket, :error, "Permission denied")}
    end
  end

  def handle_event("trigger_channel_icon_upload", _params, socket) do
    {:noreply, socket}
  end

  # User-Created Channel Events
  def handle_event("show_create_user_channel", _params, socket) do
    if socket.assigns.can_create_more_channels do
      # When opening the user-created channel form, default to a private channel checked
      {:noreply, assign(socket, show_create_channel_form: true, creating_user_channel: true, channel_form: to_form(ChatChannels.change_channel(%ChatChannels.Channel{is_private: true})))}
    else
      {:noreply, put_flash(socket, :error, "You've reached the maximum of 5 channels")}
    end
  end

  def handle_event("create_user_channel", %{"channel" => channel_params}, socket) do
    user = socket.assigns.current_user

    # Add owner_id and user_created flag
    # parse checkbox values robustly (checkbox may be "on", "true" or boolean)
    is_private = case channel_params["is_private"] do
      "true" -> true
      "on" -> true
      true -> true
      _ -> false
    end

    # Permission check: Only Admins/GMs can create public channels
    if !is_private && !(user.is_admin || user.role in ["admin", "gm"]) do
      {:noreply, put_flash(socket, :error, "Only Admins and GMs can create public channels.")}
    else
      channel_params = Map.merge(channel_params, %{
        "owner_id" => user.id,
        "is_user_created" => true,
        "is_private" => is_private,
        "is_public" => !is_private
      })

      case ChatChannels.create_user_channel(user, channel_params) do
        {:ok, channel} ->
          # Refresh channel lists
          all_channels = ChatChannels.list_channels()
          {public_channels, all_private_unfiltered} = Enum.split_with(all_channels, fn ch -> !ch.is_private end)
          private_channels = Enum.filter(all_private_unfiltered, fn ch -> can_access_channel?(ch, user) end)

          # Sort channels based on user preference
          {public_channels, private_channels} = sort_channels(public_channels, private_channels, user)

          {:noreply,
           socket
           |> assign(
             show_create_channel_form: false,
             creating_user_channel: false,
             channel_form: to_form(ChatChannels.change_channel(%ChatChannels.Channel{})),
             public_channels: public_channels,
             private_channels: private_channels,
             can_create_more_channels: length(private_channels) < 5
           )
           |> put_flash(:info, "Channel '#{channel.name}' created!")
           |> push_navigate(to: ~p"/chat/#{channel.id}")}

        {:error, %Ecto.Changeset{} = changeset} ->
          error_msg = if changeset.errors[:owner_id] do
            "You can only create up to 5 channels"
          else
            "Failed to create channel"
          end
          {:noreply, assign(socket, channel_form: to_form(changeset)) |> put_flash(:error, error_msg)}
      end
    end
  end

  def handle_channel_icon_progress(:channel_icon, entry, socket) do
    if entry.done? do
      # Note: consume_uploaded_entries requires {:ok, value} return
      results = consume_uploaded_entries(socket, :channel_icon, fn %{path: path}, _entry ->
        user = socket.assigns.current_user
        channel = socket.assigns.current_channel

        # Check permissions (owner or admin)
        if ChatChannels.can_manage_channel?(user, channel) do
           context = "channel_icons/#{channel.id}"
           case Bacon8.Uploads.upload_file(user, path, entry, context: context) do
             {:ok, url_path} ->
               # Update channel
               case ChatChannels.update_channel(channel, %{icon_path: url_path}) do
                 {:ok, _updated_channel} ->
                   {:ok, {:success, url_path}}
                 {:error, _} ->
                   {:ok, {:error, "Failed to update channel"}}
               end
             {:error, reason} -> {:ok, {:error, reason}}
           end
        else
           {:ok, {:error, "Permission denied"}}
        end
      end)

      # Check for errors
      has_error = Enum.any?(results, fn
        {:error, _} -> true
        _ -> false
      end)

      # Refresh channel to show new icon
      channel = ChatChannels.get_channel!(socket.assigns.current_channel.id)
      socket = assign(socket, current_channel: channel)

      if has_error do
        {:noreply, put_flash(socket, :error, "Failed to upload channel icon")}
      else
        {:noreply, put_flash(socket, :info, "Channel icon updated")}
      end
    else
      {:noreply, socket}
    end
  end

  defp can_delete_channel?(user, channel) do
    # Protect General channel
    if String.downcase(channel.name) == "general" do
      false
    else
      # Only owner, creator, admin, gm, or editor can delete a channel
      (Map.has_key?(channel, :owner_id) && channel.owner_id == user.id) or
      (Map.has_key?(channel, :created_by_id) && channel.created_by_id == user.id) or
      Map.get(user, :is_admin, false) or
      user.role in ["admin", "gm", "editor"]
    end
  end
end
