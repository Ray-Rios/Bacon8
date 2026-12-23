defmodule ChatChannelsWeb.ChatLive.Shared do
  @moduledoc "What the chat page (`ChatChannelsWeb.ChatLive`) and the modules its events are kept in all use."
  import Phoenix.Component, only: [assign: 2]

  # The sidebar's channel lists, after membership changed (an invite was accepted).
  def reload_channel_lists(socket) do
    user = socket.assigns.current_user
    {public, private} = Enum.split_with(ChatChannels.list_channels(), fn ch -> !ch.is_private end)
    private = Enum.filter(private, &can_access_channel?(&1, user))
    {public, private} = sort_channels(public, private, user)
    assign(socket, public_channels: public, private_channels: private)
  end

  def can_access_channel?(channel, user), do: ChatChannels.can_access_channel?(channel, user)

  def get_root_message_id(%{reply_to_id: nil, id: id}), do: id
  def get_root_message_id(%{reply_to_id: parent_id}) do
    case ChatChannels.get_message(parent_id) do
      nil -> parent_id # Should not happen, but return parent_id as best guess
      parent -> get_root_message_id(parent)
    end
  end

  def sort_channels(public_channels, private_channels, user) do
    order = ChatChannels.channel_order(user.id)

    # Helper to get sort index
    get_sort_index = fn channel ->
      if String.downcase(channel.name) == "general" do
        -1 # Always first
      else
        Enum.find_index(order, &(&1 == channel.id)) || 9999 # Default to end if not in order
      end
    end

    sorted_public = Enum.sort_by(public_channels, get_sort_index)
    sorted_private = Enum.sort_by(private_channels, get_sort_index)

    {sorted_public, sorted_private}
  end
end
