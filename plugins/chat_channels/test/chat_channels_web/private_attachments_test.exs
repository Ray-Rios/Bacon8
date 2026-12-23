defmodule ChatChannelsWeb.PrivateAttachmentsTest do
  # A file attached in a private channel goes only to those who can read the channel, whoever knows its address.
  use Bacon8.DataCase, async: false

  import ChatChannels.Fixtures
  import Phoenix.ConnTest
  import Plug.Conn, only: [get_resp_header: 2]

  alias Bacon8.Uploads

  @endpoint Bacon8Web.Endpoint

  setup do
    settle_on_exit()
    :ok
  end

  defp as(nil), do: build_conn()
  defp as(user), do: build_conn() |> Plug.Test.init_test_session(%{"user_id" => user.id})

  # a file where chat_live.ex puts one, its attachment row and its address
  defp attached!(channel, author, name \\ "plan.png") do
    context = "forum/#{channel.id}/messages/#{Ecto.UUID.generate()}"
    dir = Uploads.user_dir(author.id, context: context)
    File.mkdir_p!(dir)
    on_exit(fn -> File.rm_rf(Uploads.user_dir(author.id)) end)
    File.write!(Path.join(dir, name), <<0x89, "PNG", 0, 0, 0, 0>>)
    url = Uploads.url_path(author.id, context, name)
    {:ok, _} = ChatChannels.create_message_attachment(message_fixture(channel, author), %{"filename" => name, "content_type" => "image/png", "file_size" => 8, "file" => url, "user_id" => author.id})
    url
  end

  test "in a private channel: its members and staff, nobody else" do
    [author, member, banned, stranger] = for _ <- 1..4, do: user()
    channel = channel_fixture(%{is_private: true})
    member_fixture(channel, author)
    member_fixture(channel, member)
    member_fixture(channel, banned, "member", %{is_banned: true})
    url = attached!(channel, author)

    for who <- [author, member, admin()] do
      conn = get(as(who), url)
      assert conn.status == 200
      # never kept by a cache that others share
      assert get_resp_header(conn, "cache-control") == ["private, max-age=300"]
    end

    for who <- [nil, stranger, banned], do: assert(get(as(who), url).status == 404)
  end

  test "in a public channel: anyone, as before; once it is private, no longer" do
    author = user()
    channel = channel_fixture()
    url = attached!(channel, author)
    assert get(as(nil), url).status == 200

    {:ok, _} = ChatChannels.update_channel(channel, %{is_private: true})
    assert get(as(nil), url).status == 404
    assert get(as(user()), url).status == 404
  end

  test "a channel that is gone, or never was, shows its files to nobody" do
    author = user()
    channel = channel_fixture()
    url = attached!(channel, author)
    assert get(as(nil), String.replace(url, channel.id, Ecto.UUID.generate())).status == 404
    assert get(as(nil), String.replace(url, channel.id, "not-a-channel")).status == 404
  end

  test "what was attached counts against its author's storage" do
    author = user()
    before = Bacon8.Drive.allowance(author)
    attached!(channel_fixture(), author)
    now = Bacon8.Drive.allowance(author)
    assert now.bytes_used == before.bytes_used + 8
    assert now.file_count == before.file_count + 1
    assert Bacon8.Drive.room_for?(author, 1)
    refute Bacon8.Drive.room_for?(author, now.quota_bytes)
  end
end
