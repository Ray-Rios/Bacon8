defmodule ChatChannelsWeb.ChatLive.Messages do
  @moduledoc """
  The chat page's messages: writing, answering, editing, pinning and deleting them, reactions, and the files they carry.
  `ChatChannelsWeb.ChatLive` hands these events over.
  """
  import Phoenix.Component
  import Phoenix.LiveView
  import ChatChannelsWeb.ChatLive.Shared
  require Logger
  alias Phoenix.PubSub

  # Each viewer drops the notice 3 s after the last one (`{:user_typing, _}` in ChatLive), so one every 2 s keeps it up.
  @typing_every_ms 2_000

  # Enter sends the message; it isn't typing.
  def handle_event("typing", %{"key" => "Enter"}, socket), do: {:noreply, socket}

  def handle_event("typing", _params, socket) do
    %{current_user: user, current_channel: channel} = socket.assigns
    now = System.monotonic_time(:millisecond)
    last = socket.assigns[:typing_sent_at]

    if user.role != "banned" and (is_nil(last) or now - last >= @typing_every_ms) and can_access_channel?(channel, user) do
      PubSub.broadcast(Bacon8.PubSub, "channel:#{channel.id}", {:user_typing, user.id})
      {:noreply, assign(socket, typing_sent_at: now)}
    else
      {:noreply, socket}
    end
  end

  # A message needs text or at least one attachment. With only attachments the text is stored blank.
  def handle_event("send_message", params, socket) do
    content = Map.get(params, "message", "")
    has_files = socket.assigns.uploads.forum_attachment.entries != []

    cond do
      String.trim(content) != "" -> send_message(socket, content, false)
      has_files -> send_message(socket, "", true)
      true -> {:noreply, socket}
    end
  end

  def handle_event("send_reply", params, socket) do
    content = params["content"] || ""
    reply_to_id = params["reply_to_id"]

    # Check for pending uploads
    if Enum.any?(socket.assigns.uploads.reply_attachment.entries, fn entry -> !entry.done? end) do
      {:noreply, put_flash(socket, :error, "Please wait for files to finish uploading.")}
    else
      user = socket.assigns.current_user
      channel = socket.assigns.current_channel

      # Allow empty content if files are attached
      has_uploads = length(socket.assigns.uploads.reply_attachment.entries) > 0

      if content == "" && !has_uploads do
        {:noreply, socket}
      else
        content = if content == "" && has_uploads, do: " ", else: content

        if user && Map.get(user, :role) == "banned" do
          {:noreply, put_flash(socket, :error, "You are banned from posting messages.")}
        else
          if !can_access_channel?(channel, user) do
            {:noreply, put_flash(socket, :error, "You don't have permission to post in this channel.")}
          else
            # Check if user has already replied to this message
            # We need to fetch the parent message to check its replies
            case ChatChannels.get_message(reply_to_id) do
              nil ->
                {:noreply, put_flash(socket, :error, "Message you are replying to no longer exists.")}
              parent_message ->
                has_replied = Enum.any?(parent_message.replies || [], fn r -> r.user_id == user.id end)

                if has_replied do
                  {:noreply, put_flash(socket, :error, "You have already replied to this message.")}
                else
                  case ChatChannels.create_message(user, channel.id, %{content: content, parent_id: reply_to_id}) do
                    {:ok, message} ->
                      results = attach_files(socket, :reply_attachment, user, channel, message)


                      # Re-fetch message to get attachments
                      message = case ChatChannels.get_message(message.id) do
                        nil -> message
                        msg -> msg
                      end

                      # Refresh the root message to update the UI
                      root_id = get_root_message_id(message)
                      socket = refresh_message(socket, root_id)

                      {:noreply,
                       socket
                       |> assign(replying_to_message_id: nil, reply_message_content: "")
                       |> flash_files(results, "Reply sent")}
                    {:error, :rate_limited} ->
                      {:noreply, put_flash(socket, :error, "You're sending messages too quickly.")}
                    {:error, _} ->
                      {:noreply, put_flash(socket, :error, "Failed to send reply")}
                  end
                end
            end
          end
        end
      end
    end
  end

  def handle_event("update_message", %{"message" => message}, socket) do
    # Broadcast typing indicator
    if String.length(message) > 0 do
      PubSub.broadcast(Bacon8.PubSub, "channel:#{socket.assigns.current_channel.id}",
        {:user_typing, socket.assigns.current_user.id})
    end

    {:noreply, assign(socket, current_message: message)}
  end

  def handle_event("start_reply", %{"message_id" => message_id}, socket) do
    old_id = socket.assigns.replying_to_message_id

    socket =
      socket
      |> assign(replying_to_message_id: message_id)
      |> refresh_message(old_id)
      |> refresh_message(message_id)

    {:noreply, socket}
  end

  def handle_event("cancel_reply", _params, socket) do
    old_id = socket.assigns.replying_to_message_id

    socket =
      socket
      |> assign(replying_to_message_id: nil)
      |> refresh_message(old_id)

    {:noreply, socket}
  end



  # Open message inline edit
  def handle_event("start_edit_message", %{"message_id" => message_id}, socket) do
    old_id = socket.assigns.editing_message_id

    case ChatChannels.get_message(message_id) do
      nil ->
        {:noreply, put_flash(socket, :error, "Message not found")}
      message ->
        socket =
          socket
          |> assign(editing_message_id: message_id, editing_message_content: message.content)
          |> refresh_message(old_id)
          |> refresh_message(message_id)

        {:noreply, socket}
    end
  end

  # Apply edited content
  def handle_event("apply_edit_message", params, socket) do
    message_id = params["message_id"]
    content = params["content"] || ""

    # Check for pending uploads
    if Enum.any?(socket.assigns.uploads.edit_attachment.entries, fn entry -> !entry.done? end) do
      {:noreply, put_flash(socket, :error, "Please wait for files to finish uploading.")}
    else
      case ChatChannels.get_message(message_id) do
        nil ->
          {:noreply, put_flash(socket, :error, "Message not found")}
        message ->
          user = socket.assigns.current_user
          channel = socket.assigns.current_channel

          # Allow empty content if files are attached
          has_uploads = length(socket.assigns.uploads.edit_attachment.entries) > 0
          content = if content == "" && has_uploads, do: " ", else: content

          case ChatChannels.update_message_by_user(user, message, %{content: content}) do
            {:ok, updated_message} ->
              results = attach_files(socket, :edit_attachment, user, channel, updated_message)

              # Re-fetch message to get attachments
              updated_message = case ChatChannels.get_message(updated_message.id) do
                nil -> updated_message # Should not happen, but fallback to current struct
                msg -> msg
              end

              # Refresh the root message to update the UI
              root_id = get_root_message_id(updated_message)
              socket = refresh_message(socket, root_id)

              socket =
                socket
                |> assign(editing_message_id: nil, editing_message_content: "")
                |> flash_files(results, "Message updated")

              {:noreply, socket}

            {:error, :forbidden} ->
              {:noreply, put_flash(socket, :error, "You don't have permission to edit this message")}

            {:error, _changeset} ->
              {:noreply, put_flash(socket, :error, "Failed to update message")}
          end
      end
    end
  end

  def handle_event("cancel_edit", _params, socket) do
    old_id = socket.assigns.editing_message_id

    socket =
      socket
      |> assign(editing_message_id: nil, editing_message_content: "")
      |> refresh_message(old_id)

    {:noreply, socket}
  end

  def handle_event("toggle_pin", %{"message_id" => message_id}, socket) do
    case ChatChannels.get_message(message_id) do
      nil ->
        {:noreply, put_flash(socket, :error, "Message not found")}

      message ->
        # Don't allow pinning replies - only top-level messages can be pinned
        if message.reply_to_id != nil and not message.is_pinned do
          {:noreply, put_flash(socket, :error, "Replies cannot be pinned. Pin the original message instead.")}
        else
          user = socket.assigns.current_user

          case ChatChannels.toggle_message_pin(user, message) do
            {:ok, updated_message} ->
              status = if updated_message.is_pinned, do: "pinned", else: "unpinned"
              {:noreply, put_flash(socket, :info, "Message #{status}")}

            {:error, :forbidden} ->
              {:noreply, put_flash(socket, :error, "Permission denied")}

            {:error, _} ->
              {:noreply, put_flash(socket, :error, "Failed to update pin status")}
          end
        end
    end
  end

  def handle_event("delete_message", %{"message_id" => message_id}, socket) do
    case ChatChannels.get_message(message_id) do
      nil ->
        {:noreply, put_flash(socket, :error, "Message not found")}
      message ->
        user = socket.assigns.current_user

        # Delegate permission check and deletion to the context
        case ChatChannels.delete_message_by_user(user, message) do
          {:ok, _} ->
            {:noreply, put_flash(socket, :info, "Message deleted")}
          {:error, :forbidden} ->
            {:noreply, put_flash(socket, :error, "You don't have permission to delete this message")}
          {:error, _changeset} ->
            {:noreply, put_flash(socket, :error, "Failed to delete message")}
        end
    end
  end

  def handle_event("toggle_reaction", %{"message_id" => message_id, "emoji" => emoji}, socket) do
    case ChatChannels.get_message(message_id) do
      nil ->
        {:noreply, socket}
      message ->
        user = socket.assigns.current_user

        # Toggle reaction - allows up to 5 different emoji reactions per user per message
        case ChatChannels.toggle_reaction(message, user, emoji) do
          {:error, :limit_reached} ->
            {:noreply, put_flash(socket, :error, "You can only add up to 5 reactions per message. Remove one to add another.")}
          _ ->
            {:noreply, socket}
        end
    end
  end

  def handle_event("delete_attachment", %{"attachment_id" => attachment_id}, socket) do
    user = socket.assigns.current_user

    case ChatChannels.get_attachment(attachment_id) do
      nil ->
        {:noreply, put_flash(socket, :error, "Attachment not found")}

      attachment ->
        # attachment already preloaded by ChatChannels.get_attachment
        can_delete = attachment.user_id == user.id || (attachment.message && attachment.message.user_id == user.id) || user.role in ["admin", "gm", "editor"] || Map.get(user, :is_admin, false)

        if can_delete do
          case ChatChannels.delete_attachment(attachment) do
            {:ok, _} -> {:noreply, put_flash(socket, :info, "Attachment deleted")}
            {:error, _} -> {:noreply, put_flash(socket, :error, "Failed to delete attachment")}
          end
        else
          {:noreply, put_flash(socket, :error, "You don't have permission to delete this attachment")}
        end
    end
  end

  def handle_event("validate_message", %{"message" => content}, socket) do
    {:noreply, assign(socket, current_message: content)}
  end

  def handle_event("validate_reply", params, socket) do
    content = params["content"] || ""
    {:noreply, assign(socket, reply_message_content: content)}
  end

  def handle_event("validate_edit", params, socket) do
    content = params["content"] || ""
    {:noreply, assign(socket, editing_message_content: content)}
  end

  def handle_event("messages_read", %{"last_read_id" => last_read_id}, socket) do
    user = socket.assigns.current_user
    channel = socket.assigns.current_channel

    if user && channel && last_read_id do
      _ = ChatChannels.mark_channel_messages_read(user.id, channel.id, last_read_id)
      {:noreply, assign(socket, :last_read_message_id, last_read_id)}
    else
      {:noreply, socket}
    end
  end

  def handle_event("messages_read", _params, socket) do
    {:noreply, socket}
  end

  def handle_event("load_older", %{"before_id" => before_id}, socket) do
    channel = socket.assigns.current_channel

    if channel && before_id do
      older = ChatChannels.list_messages_cursor(channel.id, %{before: before_id, limit: 50})

      # Prepend older messages to the stream
      # stream_insert with at: 0 inserts at the beginning
      socket = Enum.reduce(older, socket, fn msg, sock ->
        stream_insert(sock, :messages, msg, at: 0)
      end)

      {:noreply, socket}
    else
      {:noreply, socket}
    end
  end

  # (Removed duplicate cancel_edit handler)


  def handle_event("toggle_uploads", _params, socket) do
    {:noreply, assign(socket, show_attachments: !socket.assigns.show_attachments)}
  end

  def handle_event("upload_files", _params, socket) do
    # Handle file uploads
    {:noreply, assign(socket, show_attachments: false)}
  end

  # The files of an upload onto a message, each `{:success, attachment}` or `{:error, reason}`. They count against their
  # user's storage, and are read by whoever can read the channel (ChatChannels.Plugin.private_upload?/1 knows the path).
  defp attach_files(socket, name, user, channel, message) do
    consume_uploaded_entries(socket, name, fn %{path: path}, entry ->
      size = File.stat!(path).size

      result =
        with true <- Bacon8.Drive.room_for?(user, size) || {:error, "Your storage is full"},
             {:ok, url} <- Bacon8.Uploads.upload_file(user, path, entry, context: "forum/#{channel.id}/messages/#{message.id}"),
             {:ok, attachment} <-
               ChatChannels.create_message_attachment(message, %{
                 "filename" => entry.client_name,
                 "content_type" => entry.client_type,
                 "file_size" => size,
                 "file" => url,
                 "user_id" => user.id
               }),
             do: {:success, attachment}

      {:ok, result}
    end)
  end

  defp flash_files(socket, results, said) do
    case for {:error, reason} <- results, do: reason do
      [] -> put_flash(socket, :info, said)
      [reason | _] -> put_flash(socket, :error, "A file wasn't attached: #{if is_binary(reason), do: reason, else: "it couldn't be saved"}")
    end
  end

  # (Removed unused update_message_replies function)


  defp refresh_message(socket, nil), do: socket
  defp refresh_message(socket, message_id) do
    case ChatChannels.get_message(message_id) do
      nil -> socket
      message ->
        # Always refresh the root message to ensure nested replies are updated
        root_id = get_root_message_id(message)
        case ChatChannels.get_message(root_id) do
          nil -> socket
          root -> stream_insert(socket, :messages, root)
        end
    end
  end

  # Sending: see handle_event("send_message", ...)
  defp send_message(socket, content, allow_empty?) do
    user = socket.assigns.current_user
    channel = socket.assigns.current_channel

    # Re-fetch user from database to check for ban status (socket user might be stale)
    fresh_user = Bacon8.Accounts.get_user(user.id)

    # Check if user has been banned or disabled since page load
    if fresh_user == nil or fresh_user.status != "active" or fresh_user.role == "banned" do
      Logger.info("Blocked message from banned/disabled user #{user.id}")
      {:noreply,
       socket
       |> put_flash(:error, "Your account has been suspended.")
       |> redirect(to: "/auth/logout")}
    else
      # Debug logging
      Logger.info("User attempting to send message - is_admin: #{inspect(Map.get(user, :is_admin))}, role: #{inspect(Map.get(user, :role))}, channel is_private: #{channel.is_private}")

      # Check if user has access to post in this channel
      if !can_access_channel?(channel, fresh_user) do
        Logger.warning("User #{user.id} denied access to channel #{channel.id}")
        {:noreply, put_flash(socket, :error, "You don't have permission to post in this channel.")}
      else
      # 1. Create the message record first so we have a message id to attach files under
      case ChatChannels.create_message(user, channel.id, %{content: content}, allow_empty: allow_empty?) do
        {:ok, message} ->
          # 2. The files go up and onto it
          results = attach_files(socket, :forum_attachment, user, channel, message)

          # Check for errors (wrapped in {:error, reason} inside the result)
          upload_errors = Enum.filter(results, fn
            {:error, _} -> true
            _ -> false
          end)

          # An attachment-only message whose every file failed would be an empty message: remove it.
          if allow_empty? and upload_errors != [] and Enum.all?(results, &match?({:error, _}, &1)) do
            ChatChannels.delete_message(message)
          end

          # Files that were refused stay in the composer with their error; clear them so they don't pile up.
          for entry <- socket.assigns.uploads.forum_attachment.entries, not entry.valid? do
            send(self(), {:cancel_errored_upload, entry.ref})
          end

          socket = if Enum.empty?(upload_errors) do
            socket
            |> assign(current_message: "")
            |> push_event("clear_input", %{id: "chat-input-textarea"})
          else
            # Extract first error message for display
            error_msg = case List.first(upload_errors) do
              {:error, reason} when is_binary(reason) -> reason
              {:error, reason} -> inspect(reason)
              _ -> "Unknown upload error"
            end
            put_flash(socket, :error, "Upload failed: #{error_msg}")
            |> assign(current_message: "")
            |> push_event("clear_input", %{id: "chat-input-textarea"})
          end

          {:noreply, socket}

        {:error, :rate_limited} ->
          {:noreply, put_flash(socket, :error, "You're sending messages too quickly — slow down a bit.")}

        {:error, _changeset} ->
          {:noreply, put_flash(socket, :error, "Failed to send message")}
      end
      end
    end
  end
end
