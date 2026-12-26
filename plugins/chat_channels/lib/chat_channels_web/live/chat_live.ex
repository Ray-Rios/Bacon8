defmodule ChatChannelsWeb.ChatLive do
  use Bacon8Web, :live_view
  require Logger
  alias Phoenix.PubSub
  import ChatChannelsWeb.ChatComponents
  import ChatChannelsWeb.ChatLive.Shared
  alias ChatChannelsWeb.ChatLive.{Channels, Members, Messages}

  # What a message may carry. An allowlist of file types that cannot run script in a browser: pictures,
  # audio, video, documents, text and data files, source code, archives. Never HTML, SVG, XML, JS or other
  # active content (`Bacon8.SafePath.active_content?/1`), and no programs or installers (.exe .msi .bat
  # .cmd .ps1 .sh .jar .apk .dmg). Served with nosniff, so a text file is shown or downloaded, never run.
  #
  # EVERY extension here must be one the MIME library knows (`MIME.type/1` is not "application/octet-stream"):
  # LiveView raises in `allow_upload` otherwise, and the whole chat page fails to mount with a 500. The test
  # in test/chat_channels_web/attachment_types_test.exs guards it. Rejected for that reason: .mkv .log .yaml
  # .toml .ini .py .ex .cs and the like; ask people to rename a text file to .txt.
  @attachment_types ~w(
    .jpg .jpeg .png .gif .webp .avif .bmp .tif .tiff .heic
    .mp4 .webm .mov .avi .ogv
    .mp3 .wav .ogg .opus .m4a .aac .flac
    .pdf .rtf .doc .docx .xls .xlsx .ppt .pptx .odt .ods .odp .epub
    .txt .md .markdown .csv .json
    .ts
    .zip .tar .gz .7z .rar .bz2
  )

  @doc false
  def attachment_types, do: @attachment_types

  @impl true
  def mount(_params, _session, socket) do
    user = socket.assigns.current_user

    if user do
      # Get all channels - needed for both static and live render
      all_channels = ChatChannels.list_channels()

      # Split channels strictly by is_private flag
      {public_channels, all_private_channels_unfiltered} = Enum.split_with(all_channels, fn ch ->
        !ch.is_private
      end)

      # For private channels, filter to only those the user can access
      visible_private_channels = Enum.filter(all_private_channels_unfiltered, fn ch ->
        can_access_channel?(ch, user)
      end)

      # Sort channels based on user preference
      {public_channels, all_private_channels} = sort_channels(public_channels, visible_private_channels, user)

      # Default channel should be first public or first private accessible
      default_channel = List.first(public_channels) || List.first(all_private_channels) || ChatChannels.get_or_create_default_channel()

      # Only subscribe to PubSub when connected (not in static render)
      # Note: user_sessions disconnect is handled by UserAuth.on_mount hook
      if connected?(socket) do
        Phoenix.PubSub.subscribe(Bacon8.PubSub, "chat:channels")
      end

      socket = assign(socket,
        public_channels: public_channels,
        private_channels: all_private_channels,
        current_channel: default_channel,
        pinned_messages: [],
        current_message: "",
        online_users: [],
        pending_invites: ChatChannels.list_pending_invites_for_user(user.id),
        allow_invites: ChatChannels.allow_invites?(user.id),
        last_read_message_id: nil,
        last_seen_at: nil,
        typing_users: %{},
        show_create_channel_form: false,
        creating_user_channel: false,
        channel_form: to_form(ChatChannels.change_channel(%ChatChannels.Channel{})),
        page_title: "Chat - #{default_channel.name}",
        can_moderate: ChatChannels.can_moderate_channel?(user, default_channel),
        show_channel_modal: false,
        editing_channel: nil,
        message_attachments: [],
        show_attachments: false,
        active_stream: nil,
        show_delete_channel_confirm: false,
        editing_message_id: nil,
        editing_message_content: "",
        replying_to_message_id: nil,
        reply_message_content: "",
        can_create_more_channels: length(visible_private_channels) < 5,
        show_image_viewer: false,
        viewer_image_url: nil,
        viewer_image_filename: nil,
        show_invite_modal: false,
        tracked_channel_id: nil,
        auto_scroll_enabled: true,
        sidebar_open: true,
        loading: not connected?(socket)
      )
      |> stream(:messages, [], dom_id: fn m -> "messages-#{m.id}" end)
      |> allow_upload(:forum_attachment,
        accept: @attachment_types,
        max_entries: 5,
        max_file_size: 100_000_000,
        auto_upload: true
      )
      |> allow_upload(:reply_attachment,
        accept: @attachment_types,
        max_entries: 5,
        max_file_size: 100_000_000,
        auto_upload: true
      )
      |> allow_upload(:edit_attachment,
        accept: @attachment_types,
        max_entries: 5,
        max_file_size: 100_000_000,
        auto_upload: true
      )
      |> allow_upload(:channel_icon,
        accept: ~w(.jpg .jpeg .png .gif .webp),
        max_entries: 1,
        max_file_size: 5_000_000,
        auto_upload: true,
        progress: &Channels.handle_channel_icon_progress/3
      )

      {:ok, socket}
    else
      {:ok, redirect(socket, to: "/login")}
    end
  end

  @impl true
  def handle_params(%{"channel_id" => channel_id}, _uri, socket) do
    # Skip heavy work in disconnected state - mount will re-run when connected
    if not connected?(socket) do
      {:noreply, assign(socket, loading: true)}
    else
      channel = ChatChannels.get_channel!(channel_id)
      user = socket.assigns.current_user

      # Check if user has access to this channel
      has_access = can_access_channel?(channel, user)

      if has_access do
        messages = ChatChannels.list_messages(channel_id)
        # populate last_read_message_id if we have a channel membership record
        last_read = case ChatChannels.get_channel_member(channel_id, user && user.id) do
          %_{} = m -> m.last_read_message_id
          _ -> nil
        end
        active_stream = ChatChannels.get_active_stream(channel_id)

        # Handle channel switching and presence tracking
        # Only unsubscribe if we are tracking a DIFFERENT channel
        if socket.assigns[:tracked_channel_id] && socket.assigns.tracked_channel_id != channel.id do
          PubSub.unsubscribe(Bacon8.PubSub, "channel:#{socket.assigns.tracked_channel_id}")
          PubSub.unsubscribe(Bacon8.PubSub, "presence:channel:#{socket.assigns.tracked_channel_id}")
          Bacon8Web.Presence.untrack(self(), "presence:channel:#{socket.assigns.tracked_channel_id}", to_string(user.id))
        end

        # Subscribe to new channel if not already tracked
        if socket.assigns[:tracked_channel_id] != channel.id do
          PubSub.subscribe(Bacon8.PubSub, "channel:#{channel_id}")
          PubSub.subscribe(Bacon8.PubSub, "presence:channel:#{channel_id}")

          if user do
            Logger.info("handle_params tracking presence for user #{user.id} in channel #{channel_id}")
            case Bacon8Web.Presence.track(self(), "presence:channel:#{channel_id}", to_string(user.id), %{
              name: user.name || user.email,
              email: user.email,
              avatar_url: user.avatar_url,
              avatar_color: user.avatar_color,
              avatar_shape: user.avatar_shape,
              avatar_opacity: user.avatar_opacity,
              role: user.role,
              bio: Map.get(user, :bio),
              inserted_at: user.inserted_at,
              online_at: DateTime.utc_now()
            }) do
              {:ok, _} -> Logger.info("Successfully tracked user #{user.id}")
              {:error, reason} -> Logger.error("Failed to track user #{user.id}: #{inspect(reason)}")
            end
          end
        end

        # Refresh presence list for new channel
        presences = Bacon8Web.Presence.list("presence:channel:#{channel_id}")
        Logger.info("handle_params presences for channel #{channel_id}: #{inspect(Map.keys(presences))}")
        online_users = Enum.map(presences, fn {uid, meta} ->
          metas = Map.get(meta, :metas, [])
          latest = List.last(metas) || %{}
          Map.put(latest, :id, uid)
        end)

        can_moderate = ChatChannels.can_moderate_channel?(user, channel)
        pinned_messages = ChatChannels.list_pinned_messages(channel.id)

        {:noreply,
         socket
         |> assign(
          current_channel: channel,
          tracked_channel_id: channel.id,
          pinned_messages: pinned_messages,
          last_read_message_id: last_read,
          active_stream: active_stream,
          page_title: "Chat - #{channel.name}",
          online_users: online_users,
          typing_users: %{},
          can_moderate: can_moderate,
          loading: false
        )
        |> stream(:messages, messages, reset: true, dom_id: fn m -> "messages-#{m.id}" end)}
      else
        # User doesn't have access - redirect to general channel
        general_channel = ChatChannels.get_or_create_default_channel()

        socket = socket
          |> put_flash(:error, "You don't have access to that channel")
          |> push_navigate(to: "/chat/#{general_channel.id}")

        {:noreply, socket}
      end
    end
  end

  def handle_params(_params, _uri, socket) do
    # Skip heavy work in disconnected state
    if not connected?(socket) do
      {:noreply, assign(socket, loading: true)}
    else
      if socket.assigns[:current_channel] do
        channel = socket.assigns.current_channel
        messages = ChatChannels.list_messages(channel.id)
        pinned_messages = ChatChannels.list_pinned_messages(channel.id)

        # Subscribe to channel updates and presence updates if not already tracked
        if socket.assigns[:tracked_channel_id] != channel.id do
          PubSub.subscribe(Bacon8.PubSub, "channel:#{channel.id}")
          PubSub.subscribe(Bacon8.PubSub, "presence:channel:#{channel.id}")

          if socket.assigns.current_user do
            user = socket.assigns.current_user
            case Bacon8Web.Presence.track(self(), "presence:channel:#{channel.id}", to_string(user.id), %{
              name: user.name || user.email,
              email: user.email,
              avatar_url: user.avatar_url,
              avatar_color: user.avatar_color,
              avatar_shape: user.avatar_shape,
              avatar_opacity: user.avatar_opacity,
              role: user.role,
              bio: Map.get(user, :bio),
              inserted_at: user.inserted_at,
              online_at: DateTime.utc_now()
            }) do
              {:ok, _} -> Logger.info("Successfully tracked user #{user.id}")
              {:error, reason} -> Logger.error("Failed to track user #{user.id}: #{inspect(reason)}")
            end
          end
        end

        last_read = case ChatChannels.get_channel_member(channel.id, socket.assigns.current_user && socket.assigns.current_user.id) do
          %_{} = m -> m.last_read_message_id
          _ -> nil
        end

        # Fetch online users with full avatar info
        presences = Bacon8Web.Presence.list("presence:channel:#{channel.id}")
        online_users = Enum.map(presences, fn {user_id, meta} ->
          metas = Map.get(meta, :metas, [])
          latest = List.last(metas) || %{}
          Map.merge(latest, %{id: user_id})
        end)

        {:noreply,
         socket
         |> assign(
          pinned_messages: pinned_messages,
          last_read_message_id: last_read,
          online_users: online_users,
          tracked_channel_id: channel.id,
          can_moderate: ChatChannels.can_moderate_channel?(socket.assigns.current_user, channel),
          loading: false
        )
        |> stream(:messages, messages, reset: true, dom_id: fn m -> "messages-#{m.id}" end)}
      else
        {:noreply, assign(socket, loading: false)}
      end
    end
  end


  # Most events are kept by what they are about: channels, their people, the messages.
  @channels ~w(
    toggle_create_channel save_channel reorder_channels show_create_channel hide_create_channel validate_channel
    create_channel show_delete_channel_confirm cancel_delete_channel confirm_delete_channel delete_channel
    validate_channel_icon remove_channel_icon trigger_channel_icon_upload show_create_user_channel create_user_channel
  )
  @members ~w(
    open_members_modal hide_members_modal change_member_role ban_member unban_member kick_member transfer_ownership
    create_personal_invite create_channel_invite revoke_invite show_invite_modal hide_invite_modal accept_invite
    decline_invite join_channel_with_invite toggle_invites
  )
  @messages ~w(
    typing send_message send_reply update_message start_reply cancel_reply start_edit_message apply_edit_message
    cancel_edit toggle_pin delete_message toggle_reaction delete_attachment validate_message validate_reply
    validate_edit messages_read load_older toggle_uploads upload_files
  )

  @impl true
  def handle_event(event, params, socket) when event in @channels, do: Channels.handle_event(event, params, socket)
  def handle_event(event, params, socket) when event in @members, do: Members.handle_event(event, params, socket)
  def handle_event(event, params, socket) when event in @messages, do: Messages.handle_event(event, params, socket)

  @impl true
  def handle_event("toggle_sidebar", _params, socket) do
    # Push event to client-side hook to toggle sidebar
    {:noreply, push_event(socket, "toggle_sidebar", %{})}
  end

  def handle_event("toggle_auto_scroll", %{"enabled" => enabled}, socket) do
    new_state = enabled == "true"
    {:noreply, assign(socket, auto_scroll_enabled: new_state)}
  end

  def handle_event("toggle_auto_scroll", _params, socket) do
    new_state = !socket.assigns.auto_scroll_enabled
    {:noreply, assign(socket, auto_scroll_enabled: new_state)}
  end

  def handle_event("switch_channel", %{"channel_id" => channel_id}, socket) do
    # Just navigate, let handle_params take care of subscription/unsubscription
    {:noreply, push_patch(socket, to: "/chat/#{channel_id}")}
  end

  def handle_event("noop", _params, socket) do
    {:noreply, socket}
  end

  # Image Viewer
  def handle_event("open_image_viewer", %{"url" => url, "filename" => filename}, socket) do
    {:noreply, assign(socket, show_image_viewer: true, viewer_image_url: url, viewer_image_filename: filename)}
  end

  def handle_event("close_image_viewer", _params, socket) do
    {:noreply, assign(socket, show_image_viewer: false, viewer_image_url: nil, viewer_image_filename: nil)}
  end

  # Streaming Events
  def handle_event("start_stream", %{"type" => stream_type}, socket) do
    user = socket.assigns.current_user
    channel = socket.assigns.current_channel

    case ChatChannels.start_stream(%{
      channel_id: channel.id,
      streamer_id: user.id,
      stream_type: stream_type,
      title: "#{user.name || user.email}'s Stream"
    }) do
      {:ok, session} ->
        {:noreply, assign(socket, active_stream: session)}

      {:error, _} ->
        {:noreply, put_flash(socket, :error, "Failed to start stream")}
    end
  end

  def handle_event("end_stream", %{"session_id" => session_id}, socket) do
    case ChatChannels.end_stream(session_id) do
      {:ok, _} ->
        {:noreply, assign(socket, active_stream: nil)}

      {:error, _} ->
        {:noreply, put_flash(socket, :error, "Failed to end stream")}
    end
  end

  def handle_event("cancel-upload", %{"ref" => ref, "upload_config" => config_name}, socket) do
    config = String.to_existing_atom(config_name)
    {:noreply, cancel_upload(socket, config, ref)}
  end

  def handle_event("cancel-upload", %{"ref" => ref}, socket) do
    {:noreply, cancel_upload(socket, :forum_attachment, ref)}
  end

  def handle_event("stop_propagation", _params, socket) do
    {:noreply, socket}
  end

  # Ignore desktop window manager events in ChatLive
  def handle_event("update_window_position", _params, socket) do
    {:noreply, socket}
  end

  @impl true
  def handle_info({:cancel_errored_upload, ref}, socket) do
    {:noreply, cancel_upload(socket, :forum_attachment, ref)}
  end

  def handle_info({:new_message, message}, socket) do
    # Who has just sent something isn't typing any more
    socket = assign(socket, typing_users: Map.delete(socket.assigns.typing_users, message.user_id))

    if message.reply_to_id do
      # It's a reply, update the root parent message recursively
      root_id = get_root_message_id(message)
      case ChatChannels.get_message(root_id) do
        nil -> {:noreply, socket} # Root message deleted, ignore
        root ->
          # Update pinned messages if root (or any ancestor) is pinned
          socket = update_pinned_message_if_needed(socket, root)
          {:noreply, stream_insert(socket, :messages, root)}
      end
    else
      # Messages are stored oldest -> newest. When a new message arrives we should
      # append it to the end so the conversation remains chronological in real-time
      {:noreply, stream_insert(socket, :messages, message)}
    end
  end

  def handle_info({:message_updated, updated_message}, socket) do
    # Update pinned messages list if needed
    pinned_messages = if updated_message.is_pinned do
      # Add or update in pinned list
      existing = Enum.find(socket.assigns.pinned_messages, &(&1.id == updated_message.id))
      if existing do
        Enum.map(socket.assigns.pinned_messages, fn m -> if m.id == updated_message.id, do: updated_message, else: m end)
      else
        [updated_message | socket.assigns.pinned_messages] |> Enum.sort_by(& &1.inserted_at, :desc)
      end
    else
      # Remove from pinned list if it was unpinned
      Enum.filter(socket.assigns.pinned_messages, &(&1.id != updated_message.id))
    end

    socket = assign(socket, pinned_messages: pinned_messages)

    if updated_message.reply_to_id do
      root_id = get_root_message_id(updated_message)
      case ChatChannels.get_message(root_id) do
        nil -> {:noreply, socket}
        root -> {:noreply, stream_insert(socket, :messages, root)}
      end
    else
      {:noreply, stream_insert(socket, :messages, updated_message)}
    end
  end

  def handle_info({:reaction_added, reaction}, socket) do
    case ChatChannels.get_message(reaction.message_id) do
      nil -> {:noreply, socket}
      message ->
        # Update pinned messages if this message (or its parent) is pinned
        socket = update_pinned_message_if_needed(socket, message)

        if message.reply_to_id do
          root_id = get_root_message_id(message)
          case ChatChannels.get_message(root_id) do
            nil -> {:noreply, socket}
            root ->
              # Also update pinned if root is pinned
              socket = update_pinned_message_if_needed(socket, root)
              {:noreply, stream_insert(socket, :messages, root)}
          end
        else
          {:noreply, stream_insert(socket, :messages, message)}
        end
    end
  end

  def handle_info({:reaction_removed, reaction}, socket) do
    case ChatChannels.get_message(reaction.message_id) do
      nil -> {:noreply, socket}
      message ->
        # Update pinned messages if this message (or its parent) is pinned
        socket = update_pinned_message_if_needed(socket, message)

        if message.reply_to_id do
          root_id = get_root_message_id(message)
          case ChatChannels.get_message(root_id) do
            nil -> {:noreply, socket}
            root ->
              # Also update pinned if root is pinned
              socket = update_pinned_message_if_needed(socket, root)
              {:noreply, stream_insert(socket, :messages, root)}
          end
        else
          {:noreply, stream_insert(socket, :messages, message)}
        end
    end
  end

  def handle_info({:user_banned, user_id, channel_id}, socket) do
    if socket.assigns.current_user.id == user_id and socket.assigns.current_channel.id == channel_id do
      default_channel = ChatChannels.get_or_create_default_channel()

      socket = socket
      |> put_flash(:error, "You have been banned from this channel.")
      |> push_navigate(to: "/chat/#{default_channel.id}")

      {:noreply, socket}
    else
      {:noreply, socket}
    end
  end

  def handle_info({:message_deleted, %ChatChannels.Message{} = message}, socket) do
    # Remove the deleted message from pinned list if it was pinned
    pinned_messages = Enum.filter(socket.assigns.pinned_messages, &(&1.id != message.id))

    # Also update pinned messages if the deleted message was a reply to a pinned message
    pinned_messages = update_pinned_messages_for_deleted_reply(pinned_messages, message)

    socket = assign(socket, pinned_messages: pinned_messages)

    if message.reply_to_id do
      # It was a reply, we need to update the root parent message in the stream
      root_id = get_root_message_id(message)
      case ChatChannels.get_message(root_id) do
        nil -> {:noreply, socket}
        root -> {:noreply, stream_insert(socket, :messages, root)}
      end
    else
      {:noreply, stream_delete(socket, :messages, message)}
    end
  end

  def handle_info({:message_deleted, message_id}, socket) do
    # Fallback for legacy calls or if message struct wasn't passed
    # Remove from pinned if the message itself was pinned
    pinned_messages = Enum.filter(socket.assigns.pinned_messages, &(&1.id != message_id))

    # Also refresh any pinned message that contained this as a reply
    pinned_messages = Enum.map(pinned_messages, fn pinned_msg ->
      if message_contains_reply?(pinned_msg, message_id) do
        ChatChannels.get_message(pinned_msg.id) || pinned_msg
      else
        pinned_msg
      end
    end)

    {:noreply,
     socket
     |> assign(pinned_messages: pinned_messages)
     |> stream_delete(:messages, %{id: message_id})}
  end

  def handle_info({:channels_reordered, _ids}, socket) do
    user = socket.assigns.current_user

    # Recompute channels to reflect new order
    all_channels = ChatChannels.list_channels()
    {public_channels, all_private_channels_unfiltered} = Enum.split_with(all_channels, fn ch -> !ch.is_private end)
    visible_private_channels = Enum.filter(all_private_channels_unfiltered, fn ch -> can_access_channel?(ch, user) end)

    # Sort channels based on user preference
    {public_channels, visible_private_channels} = sort_channels(public_channels, visible_private_channels, user)

    {:noreply, assign(socket, public_channels: public_channels, private_channels: visible_private_channels)}
  end

  def handle_info({:channel_created, _channel}, socket) do
    user = socket.assigns.current_user

    # Recompute channels the same way we do on mount — keep ordering & access rules consistent
    all_channels = ChatChannels.list_channels()
    {public_channels, all_private_channels_unfiltered} = Enum.split_with(all_channels, fn ch -> !ch.is_private end)
    visible_private_channels = Enum.filter(all_private_channels_unfiltered, fn ch -> can_access_channel?(ch, user) end)

    # Sort channels based on user preference
    {public_channels, visible_private_channels} = sort_channels(public_channels, visible_private_channels, user)

    {:noreply, assign(socket, public_channels: public_channels, private_channels: visible_private_channels)}
  end

  def handle_info({:channel_updated, updated_channel}, socket) do
    # Update channel in all relevant lists
    update_channel_in_list = fn list ->
      Enum.map(list, fn channel ->
        if channel.id == updated_channel.id, do: updated_channel, else: channel
      end)
    end

    public_channels = update_channel_in_list.(socket.assigns.public_channels)
    private_channels = update_channel_in_list.(socket.assigns.private_channels)

    # Re-sort
    {public_channels, private_channels} = sort_channels(public_channels, private_channels, socket.assigns.current_user)

    socket = socket
    |> assign(public_channels: public_channels)
    |> assign(private_channels: private_channels)

    # Update current channel if it's the one being edited
    socket = if socket.assigns.current_channel.id == updated_channel.id do
      can_moderate = ChatChannels.can_moderate_channel?(socket.assigns.current_user, updated_channel)
      assign(socket, current_channel: updated_channel, page_title: "Chat - #{updated_channel.name}", can_moderate: can_moderate)
    else
      socket
    end

    {:noreply, socket}
  end

  def handle_info({:channel_deleted, channel_id}, socket) do
    # Remove channel from all lists
    remove_channel_from_list = fn list ->
      Enum.filter(list, &(&1.id != channel_id))
    end

    socket = socket
    |> assign(public_channels: remove_channel_from_list.(socket.assigns.public_channels))
    |> assign(private_channels: remove_channel_from_list.(socket.assigns.private_channels))

    # If the deleted channel is the current one, switch to default
    if socket.assigns.current_channel.id == channel_id do
      default_channel = ChatChannels.get_or_create_default_channel()

      # Unsubscribe from the deleted channel presence/topic and subscribe to the new default channel + presence
      try do
        PubSub.unsubscribe(Bacon8.PubSub, "presence:channel:#{channel_id}")
        if connected?(socket) and socket.assigns.current_user do
          Bacon8Web.Presence.untrack(self(), "presence:channel:#{channel_id}", to_string(socket.assigns.current_user.id))
        end
      rescue
        _ -> :ok
      end
      try do
        PubSub.unsubscribe(Bacon8.PubSub, "channel:#{channel_id}")
      rescue
        _ -> :ok
      end

      # Subscribe to default channel topic
      PubSub.subscribe(Bacon8.PubSub, "channel:#{default_channel.id}")
      # also subscribe to presence topic and track our presence in it
      PubSub.subscribe(Bacon8.PubSub, "presence:channel:#{default_channel.id}")
      if connected?(socket) and socket.assigns.current_user do
        user = socket.assigns.current_user
        Bacon8Web.Presence.track(self(), "presence:channel:#{default_channel.id}", to_string(user.id), %{
          name: user.name || user.email,
          email: user.email,
          avatar_url: user.avatar_url,
          avatar_color: user.avatar_color,
          avatar_shape: user.avatar_shape,
          avatar_opacity: user.avatar_opacity,
          role: user.role,
          bio: Map.get(user, :bio),
          inserted_at: user.inserted_at,
          online_at: DateTime.utc_now()
        })
      end

      socket = assign(socket,
        current_channel: default_channel,
        page_title: "Chat - #{default_channel.name}",
        can_moderate: ChatChannels.can_moderate_channel?(socket.assigns.current_user, default_channel)
      )
      |> stream(:messages, ChatChannels.list_messages(default_channel.id), reset: true, dom_id: fn m -> "messages-#{m.id}" end)

      # Refresh online users list for the new channel with full avatar info
      online_users = Bacon8Web.Presence.list("presence:channel:#{default_channel.id}") |> Enum.map(fn {uid, meta} ->
        metas = Map.get(meta, :metas, [])
        latest = List.last(metas) || %{}
        Map.merge(latest, %{id: uid})
      end)

      {:noreply, assign(socket, online_users: online_users) |> push_navigate(to: "/chat/#{default_channel.id}")}
    else
      {:noreply, socket}
    end
  end

  def handle_info({:user_typing, user_id}, socket) do
    if user_id != socket.assigns.current_user.id do
      # Gone 3 seconds after their last key: a later notice's ref replaces this one's, whose timer then does nothing
      ref = make_ref()
      Process.send_after(self(), {:stop_typing, user_id, ref}, 3000)

      {:noreply, assign(socket, typing_users: Map.put(socket.assigns.typing_users, user_id, ref))}
    else
      {:noreply, socket}
    end
  end

  def handle_info(%{event: "presence_diff", payload: _diff} = _msg, socket) do
    # When presence changes, refresh the presence list for current channel
    channel = socket.assigns.current_channel
    topic = "presence:channel:#{channel.id}"
    presences = Bacon8Web.Presence.list(topic)
    Logger.info("handle_info presence_diff for channel #{channel.id}. Presences: #{inspect(Map.keys(presences))}")

    # Transform presences into a list of users with metadata
    online_users =
      presences
      |> Enum.map(fn {user_id, meta} ->
        # meta may have :metas list, take the most recent
        metas = Map.get(meta, :metas, [])
        latest = List.last(metas) || %{}
        Map.put(latest, :id, user_id)
      end)

    {:noreply, assign(socket, online_users: online_users)}
  end

  def handle_info({:stop_typing, user_id, ref}, socket) do
    case socket.assigns.typing_users do
      %{^user_id => ^ref} = typing -> {:noreply, assign(socket, typing_users: Map.delete(typing, user_id))}
      _ -> {:noreply, socket}
    end
  end

  def handle_info({:stream_started, session}, socket) do
    {:noreply, assign(socket, active_stream: session)}
  end

  def handle_info(:stream_ended, socket) do
    {:noreply, assign(socket, active_stream: nil)}
  end

  # Handle emoji picker events
  def handle_info({:add_reaction, message_id, emoji}, socket) do
    case ChatChannels.get_message(message_id) do
      nil -> {:noreply, socket}
      message ->
        user = socket.assigns.current_user
        ChatChannels.toggle_reaction(message, user, emoji)
        {:noreply, socket}
    end
  end

  def handle_info({:insert_emoji, emoji}, socket) do
    # Append emoji to the current message content
    new_content = (socket.assigns.message_content || "") <> emoji
    {:noreply, assign(socket, message_content: new_content)}
  end

  # Names come from the channel's presence list, so somebody who has left isn't shown.
  defp typing_names(typing, online), do: for(u <- online, is_map_key(typing, u.id), do: Map.get(u, :name) || "Somebody")

  @impl true
  def render(assigns) do
    ~H"""
    <Bacon8Web.Components.PageContainer.fullscreen_container>
      <%= if @loading do %>
        <%!-- Loading state while WebSocket connects --%>
        <div class="flex-1 flex items-center justify-center">
          <div class="text-center">
            <div class="animate-spin rounded-full h-12 w-12 border-b-2 border-cyan-500 mx-auto mb-4"></div>
            <p class="text-gray-400">Connecting to chat...</p>
          </div>
        </div>
      <% else %>
      <div class="flex-1 flex flex-row overflow-hidden relative">
        <%!-- Sidebar with glass theme --%>
    <.chat_sidebar allow_invites={@allow_invites} current_channel={@current_channel} current_user={@current_user} pending_invites={@pending_invites} private_channels={@private_channels} public_channels={@public_channels} sidebar_open={@sidebar_open} />

        <%!-- Collapsed sidebar indicator/handle --%>
        <div
          id="sidebar-collapsed-handle"
          phx-update="ignore"
          class="hidden w-1 h-full bg-gray-600/30 hover:bg-blue-500/50 cursor-pointer flex-shrink-0 transition-colors"
          title="Click to expand sidebar"
        ></div>

        <%!-- Main chat area with glass theme. min-w-0: a long word or link wraps instead of
             widening the column past the screen (phones, 2026-10-29) --%>
        <div id="chat-main" class="flex-1 min-w-0 flex flex-col">
          <%!-- Channel header with glass theme --%>
    <.channel_header can_moderate={@can_moderate} current_channel={@current_channel} current_user={@current_user} online_users={@online_users} uploads={@uploads} />

        <div class="flex-1 relative flex flex-col min-h-0">
          <div id="messages" class="flex-1 px-4 pt-4 pb-2 overflow-y-auto dark-glass" phx-hook="MessageList" data-auto-scroll={if @auto_scroll_enabled, do: "true", else: "false"}>

            <%!-- Pinned Messages Section (Scrollable) --%>
    <.pinned_messages_panel can_moderate={@can_moderate} current_user={@current_user} editing_message_content={@editing_message_content} editing_message_id={@editing_message_id} last_read_message_id={@last_read_message_id} pinned_messages={@pinned_messages} reply_message_content={@reply_message_content} replying_to_message_id={@replying_to_message_id} uploads={@uploads} />

            <div id="messages-list" phx-update="stream">
              <%
                # Combine pinned messages (at top) with regular messages (excluding pinned ones to avoid duplicates)
                # Note: With streams, we handle pinned messages separately in the UI,
                # but the stream contains all messages.
                # We should render pinned messages in a separate container above the stream if we want them fixed at top.
                # Or we can just render the stream.
                # The original code filtered @messages. With streams, we iterate @streams.messages.
              %>

              <%= for {dom_id, message} <- @streams.messages do %>
                <%!-- Don't render pinned messages in the main stream to avoid duplication if they are shown above --%>
                <%= unless message.is_pinned do %>
                  <.message_item
                    id={dom_id}
                    message={message}
                    current_user={@current_user}
                    can_moderate={@can_moderate}
                    replying_to_message_id={@replying_to_message_id}
                    editing_message_id={@editing_message_id}
                    editing_message_content={@editing_message_content}
                    reply_message_content={@reply_message_content}
                    last_read_message_id={@last_read_message_id}
                    uploads={@uploads}
                  />
                <% end %>
              <% end %>
            </div>
          </div>

          <%!-- The one reaction picker every message's "+" opens (ChatComponents.reaction_emoji_picker/1) --%>
          <.reaction_emoji_picker />

          <!-- Auto-scroll Toggle Button -->
          <button
            id="auto-scroll-toggle"
            phx-click="toggle_auto_scroll"
            class={"absolute bottom-4 right-4 z-50 w-[30px] h-[30px] rounded-full shadow-lg transition-all duration-300 flex items-center justify-center border border-gray-600 " <> if(@auto_scroll_enabled, do: "bg-blue-600 text-white hover:bg-blue-700", else: "bg-gray-800 text-gray-400 hover:bg-gray-700")}
            title={if @auto_scroll_enabled, do: "Disable Auto-scroll", else: "Enable Auto-scroll"}
          >
            <svg xmlns="http://www.w3.org/2000/svg" class="h-4 w-4" fill="none" viewBox="0 0 24 24" stroke="currentColor">
              <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M19 14l-7 7m0 0l-7-7m7 7V3" />
            </svg>
          </button>

          <!-- New Messages Notifier -->
          <div
            id="new-messages-notifier"
            class="absolute bottom-14 right-4 w-max bg-blue-600 text-white px-3 py-1.5 rounded shadow cursor-pointer z-50 text-xs animate-bounce hidden"
          >
            New messages ⬇
          </div>
        </div>

        <%!-- Edit Form - Rendered outside the stream for proper upload handling --%>
    <.edit_form :if={@editing_message_id} editing_message_content={@editing_message_content} editing_message_id={@editing_message_id} uploads={@uploads} />

        <%!-- Reply Form - Rendered outside the stream for proper upload handling --%>
    <.reply_form :if={@replying_to_message_id} reply_message_content={@reply_message_content} replying_to_message_id={@replying_to_message_id} uploads={@uploads} />

    <.typing_notice names={typing_names(@typing_users, @online_users)} />
    <.composer current_message={@current_message} uploads={@uploads} />
        </div>
      </div>

    <%!-- Delete Channel Confirmation Modal --%>
    <%!-- Channel Member Management Modal --%>
    <.members_modal :if={@show_channel_modal} channel_members={@channel_members} current_user={@current_user} editing_channel={@editing_channel} show_channel_modal={@show_channel_modal} />

    <%!-- Create Channel Modal (used for both admin/system channel creation and user-created private channels) --%>
    <.create_channel_modal :if={@show_create_channel_form} channel_form={@channel_form} creating_user_channel={@creating_user_channel} current_channel={@current_channel} show_create_channel_form={@show_create_channel_form} show_delete_channel_confirm={@show_delete_channel_confirm} />

    <!-- Image Viewer Modal -->
    <.image_viewer :if={@show_image_viewer} show_image_viewer={@show_image_viewer} viewer_image_filename={@viewer_image_filename} viewer_image_url={@viewer_image_url} />

    <!-- Invite Modal -->
    <.invite_modal :if={@show_invite_modal} current_channel={@current_channel} show_invite_modal={@show_invite_modal} />
    <% end %>
    </Bacon8Web.Components.PageContainer.fullscreen_container>
    """
  end

  # Helper to update a message in the pinned_messages list if it exists there
  defp update_pinned_message_if_needed(socket, message) do
    pinned_messages = socket.assigns.pinned_messages

    # Check if this message is in the pinned list
    if Enum.any?(pinned_messages, &(&1.id == message.id)) do
      updated_pinned = Enum.map(pinned_messages, fn m ->
        if m.id == message.id, do: message, else: m
      end)
      assign(socket, pinned_messages: updated_pinned)
    else
      # Check if any pinned message contains this as a reply (nested)
      # We need to refresh the whole pinned message to get updated replies
      updated_pinned = Enum.map(pinned_messages, fn pinned_msg ->
        if message_contains_reply?(pinned_msg, message.id) do
          # Refresh the pinned message from DB to get updated reply data
          ChatChannels.get_message(pinned_msg.id) || pinned_msg
        else
          pinned_msg
        end
      end)
      assign(socket, pinned_messages: updated_pinned)
    end
  end

  # Check if a message contains a specific reply (recursively)
  defp message_contains_reply?(message, reply_id) do
    replies = if Ecto.assoc_loaded?(message.replies), do: message.replies, else: []
    Enum.any?(replies, fn r ->
      r.id == reply_id || message_contains_reply?(r, reply_id)
    end)
  end

  # Update pinned messages when a reply is deleted (refresh parent if needed)
  defp update_pinned_messages_for_deleted_reply(pinned_messages, deleted_message) do
    # If the deleted message was a reply, check if its parent is pinned
    if deleted_message.reply_to_id do
      Enum.map(pinned_messages, fn pinned_msg ->
        # Check if this pinned message contains the deleted reply
        if message_contains_reply?(pinned_msg, deleted_message.id) or
           pinned_msg.id == deleted_message.reply_to_id or
           get_root_message_id(deleted_message) == pinned_msg.id do
          # Refresh the pinned message from DB to get updated reply data
          ChatChannels.get_message(pinned_msg.id) || pinned_msg
        else
          pinned_msg
        end
      end)
    else
      pinned_messages
    end
  end
end
