defmodule ChatChannelsWeb.ChatLive.Members do
  @moduledoc """
  The chat page's people: a channel's members and what may be done to them, its owner, and invites in and out.
  `ChatChannelsWeb.ChatLive` hands these events over.
  """
  import Phoenix.Component
  import Phoenix.LiveView
  import ChatChannelsWeb.ChatLive.Shared
  require Logger

  def handle_event("toggle_invites", _params, socket) do
    {:ok, allow?} = ChatChannels.set_allow_invites(socket.assigns.current_user.id, !socket.assigns.allow_invites)
    {:noreply, assign(socket, allow_invites: allow?)}
  end

  # Member management events
  def handle_event("open_members_modal", %{"channel_id" => channel_id}, socket) do
    channel = ChatChannels.get_channel!(channel_id)
    members = ChatChannels.list_channel_members(channel_id)
    Logger.info("open_members_modal: channel=#{channel.name} (#{channel_id}) members_count=#{length(members)}")

    {:noreply, assign(socket, show_channel_modal: true, editing_channel: channel, channel_members: members)}
  end

  def handle_event("change_member_role", %{"member_id" => member_id, "new_role" => new_role}, socket) do
    user = socket.assigns.current_user
    channel = socket.assigns.current_channel

    # Permission: must be able to manage channel (owner/admins) to change roles
    if ChatChannels.can_manage_channel?(user, channel) do
      case ChatChannels.get_channel_member_by_id(member_id) do
        nil -> {:noreply, put_flash(socket, :error, "Member not found")}
        member ->
          case ChatChannels.update_channel_member(member, %{role: new_role}) do
            {:ok, _} ->
              members = ChatChannels.list_channel_members(channel.id)
              {:noreply, assign(socket, channel_members: members) |> put_flash(:info, "Role updated")}
            {:error, _} -> {:noreply, put_flash(socket, :error, "Failed to change role")}
          end
      end
    else
      {:noreply, put_flash(socket, :error, "Permission denied")}
    end
  end

  def handle_event("ban_member", %{"member_id" => member_id}, socket) do
    user = socket.assigns.current_user
    channel = socket.assigns.current_channel

    if ChatChannels.can_moderate_channel?(user, channel) do
      case ChatChannels.get_channel_member_by_id(member_id) do
        nil -> {:noreply, put_flash(socket, :error, "Member not found")}
        member ->
          if member.user_id == user.id do
            {:noreply, put_flash(socket, :error, "You cannot ban yourself")}
          else
            case ChatChannels.update_channel_member(member, %{is_banned: true}) do
              {:ok, _} ->
                members = ChatChannels.list_channel_members(channel.id)
                {:noreply, assign(socket, channel_members: members) |> put_flash(:info, "Member banned")}
              {:error, _} -> {:noreply, put_flash(socket, :error, "Failed to ban member")}
            end
          end
      end
    else
      {:noreply, put_flash(socket, :error, "Permission denied")}
    end
  end

  def handle_event("unban_member", %{"member_id" => member_id}, socket) do
    user = socket.assigns.current_user
    channel = socket.assigns.current_channel

    if ChatChannels.can_moderate_channel?(user, channel) do
      case ChatChannels.get_channel_member_by_id(member_id) do
        nil -> {:noreply, put_flash(socket, :error, "Member not found")}
        member ->
          case ChatChannels.update_channel_member(member, %{is_banned: false}) do
            {:ok, _} ->
              members = ChatChannels.list_channel_members(channel.id)
              {:noreply, assign(socket, channel_members: members) |> put_flash(:info, "Member unbanned")}
            {:error, _} -> {:noreply, put_flash(socket, :error, "Failed to unban member")}
          end
      end
    else
      {:noreply, put_flash(socket, :error, "Permission denied")}
    end
  end

  def handle_event("kick_member", %{"member_id" => member_id}, socket) do
    user = socket.assigns.current_user
    channel = socket.assigns.current_channel

    if ChatChannels.can_manage_channel?(user, channel) do
      case ChatChannels.get_channel_member_by_id(member_id) do
        nil -> {:noreply, put_flash(socket, :error, "Member not found")}
        member ->
          if member.user_id == user.id do
            {:noreply, put_flash(socket, :error, "You cannot kick yourself")}
          else
            case ChatChannels.remove_channel_member(member.channel_id, member.user_id) do
              {:ok, _} ->
                members = ChatChannels.list_channel_members(channel.id)
                {:noreply, assign(socket, channel_members: members) |> put_flash(:info, "Member removed")}
              {:error, _} -> {:noreply, put_flash(socket, :error, "Failed to remove member")}
            end
          end
      end
    else
      {:noreply, put_flash(socket, :error, "Permission denied")}
    end
  end





  def handle_event("create_personal_invite", %{"invitee_id" => invitee_id}, socket) do
    user = socket.assigns.current_user
    channel = socket.assigns.current_channel

    # Check rate limiting first
    if !ChatChannels.can_send_invite?(user.id) do
      {:noreply, put_flash(socket, :error, "You're sending invites too quickly. Please wait before sending more.")}
    else
      if ChatChannels.can_invite_to_channel?(user, channel) do
        case ChatChannels.create_personal_invite(user.id, invitee_id, channel.id) do
          {:ok, invite} ->
            # Tell the invitee through the hub's notifications (the bell, and its sound)
            ChatChannels.Notices.invite(invite)

            # Show friendly invite info: username/email if available
            name = (invite.invitee && (invite.invitee.name || invite.invitee.email)) || invite.invitee_id || invite.code
            {:noreply, put_flash(socket, :info, "Invite created for #{name}")}
          {:error, :invitee_not_found} -> {:noreply, put_flash(socket, :error, "No user found with that username/email")}
          {:error, :already_member} -> {:noreply, put_flash(socket, :error, "User is already a member of this channel")}
          {:error, :invite_already_pending} -> {:noreply, put_flash(socket, :error, "You already have a pending invite for this user")}
          {:error, :invitee_blocked_invites} -> {:noreply, put_flash(socket, :error, "This user has blocked channel invites or has blocked you")}
          {:error, _} -> {:noreply, put_flash(socket, :error, "Failed to create invite")}
        end
      else
        {:noreply, put_flash(socket, :error, "You don't have permission to invite")}
      end
    end
  end

  def handle_event("create_channel_invite", %{"max_uses" => max_uses, "expires_at" => expires_at}, socket) do
    user = socket.assigns.current_user
    channel = socket.assigns.current_channel

    if ChatChannels.can_invite_to_channel?(user, channel) do
      max_uses_int = case Integer.parse(max_uses || "0") do
        {int, _} -> int
        :error -> 0
      end

      attrs = %{
        inviter_id: user.id,
        channel_id: channel.id,
        max_uses: if(max_uses_int > 0, do: max_uses_int, else: nil),
        expires_at: (if expires_at in [nil, "", "null"], do: nil, else: DateTime.from_iso8601(expires_at) |> elem(1))
      }

      case ChatChannels.create_channel_invite(attrs) do
        {:ok, invite} -> {:noreply, put_flash(socket, :info, "Invite code: #{invite.code}")}
        {:error, _} -> {:noreply, put_flash(socket, :error, "Failed to create invite code")}
      end
    else
      {:noreply, put_flash(socket, :error, "You don't have permission to create invites")}
    end
  end

  def handle_event("transfer_ownership", %{"new_owner_id" => new_owner_id}, socket) do
    user = socket.assigns.current_user
    channel = socket.assigns.current_channel

    if ChatChannels.can_manage_channel?(user, channel) do
      case ChatChannels.transfer_channel_ownership(user, channel, new_owner_id) do
        {:ok, updated_channel} ->
          members = ChatChannels.list_channel_members(channel.id)
          {:noreply, socket |> assign(current_channel: updated_channel, channel_members: members) |> put_flash(:info, "Ownership transferred")}
        {:error, :forbidden} -> {:noreply, put_flash(socket, :error, "Permission denied")}
        {:error, _} -> {:noreply, put_flash(socket, :error, "Failed to transfer ownership")}
      end
    else
      {:noreply, put_flash(socket, :error, "Permission denied")}
    end
  end

  def handle_event("revoke_invite", %{"invite_id" => invite_id}, socket) do
    user = socket.assigns.current_user

    case ChatChannels.revoke_channel_invite(user, invite_id) do
      {:ok, _invite} ->
        members = ChatChannels.list_channel_members(socket.assigns.current_channel.id)
        {:noreply, assign(socket, channel_members: members) |> put_flash(:info, "Invite revoked")}
      {:error, :forbidden} -> {:noreply, put_flash(socket, :error, "Permission denied")}
      {:error, _} -> {:noreply, put_flash(socket, :error, "Failed to revoke invite")}
    end
  end

  def handle_event("hide_members_modal", _params, socket) do
    {:noreply, assign(socket, show_channel_modal: false, editing_channel: nil, channel_members: nil)}
  end

  # Invite Modal
  def handle_event("show_invite_modal", _params, socket) do
    {:noreply, assign(socket, show_invite_modal: true)}
  end

  def handle_event("hide_invite_modal", _params, socket) do
    {:noreply, assign(socket, show_invite_modal: false)}
  end

  def handle_event("accept_invite", %{"invite_id" => invite_id}, socket) do
    user = socket.assigns.current_user

    case ChatChannels.accept_channel_invite(invite_id, user.id) do
      {:ok, _member} ->
        {:noreply,
         socket
         |> reload_channel_lists()
         |> assign(pending_invites: ChatChannels.list_pending_invites_for_user(user.id))
         |> put_flash(:info, "Joined channel!")}

      {:error, :already_member} ->
        {:noreply,
         socket
         |> assign(pending_invites: ChatChannels.list_pending_invites_for_user(user.id))
         |> put_flash(:info, "You're already in that channel")}

      {:error, _reason} ->
        {:noreply,
         socket
         |> assign(pending_invites: ChatChannels.list_pending_invites_for_user(user.id))
         |> put_flash(:error, "That invite can't be accepted any more")}
    end
  end

  def handle_event("decline_invite", %{"invite_id" => invite_id}, socket) do
    user = socket.assigns.current_user

    case ChatChannels.decline_invite(invite_id, user.id) do
      {:ok, _invite} -> :ok
      {:error, _reason} -> :ok
    end

    {:noreply, assign(socket, pending_invites: ChatChannels.list_pending_invites_for_user(user.id))}
  end

  def handle_event("join_channel_with_invite", %{"code" => code}, socket) do
    user = socket.assigns.current_user

    case ChatChannels.use_channel_invite(code, user.id) do
      {:ok, _member} ->
        # Reload channels to include newly joined channel
        all_channels = ChatChannels.list_channels()
        {public_channels, all_private_channels_unfiltered} = Enum.split_with(all_channels, fn ch -> !ch.is_private end)
        visible_private_channels = Enum.filter(all_private_channels_unfiltered, fn ch ->
          can_access_channel?(ch, user)
        end)

        {:noreply,
         socket
         |> assign(
           public_channels: Enum.sort_by(public_channels, & &1.name),
           private_channels: Enum.sort_by(visible_private_channels, & &1.name)
         )
         |> put_flash(:info, "Successfully joined channel!")}

      {:error, reason} ->
        message = case reason do
          :invalid_invite -> "Invalid invite code"
          :invite_expired -> "This invite has expired"
          :already_member -> "You're already a member"
          _ -> "Failed to join channel"
        end
        {:noreply, put_flash(socket, :error, message)}
    end
  end
end
