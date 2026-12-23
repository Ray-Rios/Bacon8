defmodule ChatChannels.Plugin do
  @moduledoc """
  Chat Channels: text, voice, video and stream channels, messages, replies,
  reactions, pins, invites, custom emojis and per-channel membership. It was the
  hub's forum until 2026-10-25 (plugins/chat_channels/README.md).

  It is a *site* plugin: it mounts at `/chat`, and the hub reaches it only through
  plugin hooks. Games that build things per channel (RaysSpaceSim's Holo-sims)
  declare `requires/0 = ["chat_channels"]`, so the hub refuses to switch chat off
  under them. Bacon Store treats it as optional.

  The tables keep their names (`chat_channels`, `chat_messages`, `channel_members`,
  ...) and are still created by the core baseline migration; moving that DDL here is
  the plan's last phase.
  """
  use Bacon8.Plugin,
    slug: "chat_channels",
    name: "Chat Channels",
    version: "1.0.0",
    description: "Channels, messages, reactions, invites and custom emojis."

  import Ecto.Query, only: [from: 2]

  alias Bacon8.Repo
  alias ChatChannels.{Message, MessageAttachment, Reaction}

  @impl true
  def mount, do: "chat"

  @impl true
  def routes, do: ChatChannelsWeb.Routes

  # The nav link is the one place the pending-invite count shows (the notification
  # panel no longer lists invites); `badge` is omitted when there is nothing pending.
  @impl true
  def nav_links(nil), do: [%{label: "Chat", path: "/chat", icon: "💬"}]

  def nav_links(%{id: user_id}) do
    item = %{label: "Chat", path: "/chat", icon: "💬"}

    case ChatChannels.count_pending_invites(user_id) do
      n when is_integer(n) and n > 0 -> [Map.put(item, :badge, n)]
      _ -> [item]
    end
  end

  @impl true
  def admin_nav, do: [%{label: "Custom emojis", path: "/admin/chat_channels/custom-emojis", icon: "😀"}]

  # What was attached in a private channel is read by those who can read the channel (chat_live.ex keeps it under
  # <user>/forum/<channel>/messages/<message>/). A channel that is gone counts as private: nobody's.
  @impl true
  def private_upload?([_user, "forum", channel | _]), do: not match?(%{is_private: p} when p != true, channel(channel))
  def private_upload?(_), do: false

  @impl true
  def may_read_upload?([_user, "forum", channel | _], user), do: ChatChannels.can_access_channel?(channel(channel), user)

  defp channel(id) do
    case Ecto.UUID.cast(id) do
      {:ok, id} -> ChatChannels.get_channel(id)
      :error -> nil
    end
  end

  @impl true
  def upload_usage(user_id) do
    {bytes, files} = Repo.one(from(a in MessageAttachment, where: a.user_id == ^user_id, select: {type(coalesce(sum(a.file_size), 0), :integer), count()}))
    {bytes, files}
  end

  # A user was banned or deleted: what they wrote goes with them. Called by the hub
  # inside the account's transaction, so a failure rolls the whole removal back.
  @impl true
  def hub_event({:user_content_removed, user_id}) do
    Repo.delete_all(from(r in Reaction, where: r.user_id == ^user_id))
    Repo.delete_all(from(m in Message, where: m.user_id == ^user_id))
    :ok
  end

  def hub_event(_event), do: :ok

  # Trust & safety (2026-11-03, Bacon8.Moderation): a reported message, and removing one.
  @impl true
  def moderation_subject("chat_message", id) do
    case safe_message(id) do
      %Message{} = m ->
        m = Repo.preload(m, [:attachments, :channel])

        {:ok,
         %{
           title: "Message in ##{(m.channel && m.channel.name) || "a channel"}",
           owner_id: m.user_id,
           text: String.slice(m.content || "", 0, 4_000),
           files: m.attachments |> Enum.map(& &1.file) |> Enum.filter(&is_binary/1),
           url: "/chat/#{m.channel_id}",
           posted_at: m.inserted_at
         }}

      nil ->
        :unknown
    end
  end

  def moderation_subject(_type, _id), do: :unknown

  @impl true
  def moderation_remove("chat_message", id) do
    case safe_message(id) do
      %Message{} = m ->
        case ChatChannels.delete_message(m) do
          {:ok, _} -> :ok
          {:error, reason} -> {:error, reason}
        end

      nil ->
        {:error, :not_found}
    end
  end

  def moderation_remove(_type, _id), do: :unknown

  defp safe_message(id) do
    case Ecto.UUID.cast(id) do
      {:ok, uuid} -> Repo.get(Message, uuid)
      :error -> nil
    end
  end
end
