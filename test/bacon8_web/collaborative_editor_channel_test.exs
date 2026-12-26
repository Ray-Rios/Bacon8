defmodule Bacon8Web.CollaborativeEditorChannelTest do
  # Who may join a document being edited together, and as whom: the socket says who it is, not the message.
  use Bacon8.DataCase, async: false

  import Phoenix.ChannelTest
  import Bacon8.LiveHelpers

  @endpoint Bacon8Web.Endpoint

  defp join_as(user, payload \\ %{}) do
    Bacon8Web.UserSocket
    |> socket("user_socket:#{user.id}", %{user_id: user.id})
    |> subscribe_and_join("collab:doc-#{System.unique_integer([:positive])}", payload)
  end

  test "a member may not join, whoever they say they are" do
    editor = person("editor")
    assert {:error, %{reason: "unauthorized"}} = join_as(person("member"))
    assert {:error, %{reason: "unauthorized"}} = join_as(person("member"), %{"user_id" => editor.id})
  end

  test "staff join as themselves, and no email address is sent" do
    editor = person("editor")
    other = person("admin")
    assert {:ok, _, socket} = join_as(editor, %{"user_id" => other.id})
    assert socket.assigns.user.id == editor.id
    assert_push "presence_state", state
    assert Map.keys(state) == [to_string(editor.id)]
    refute inspect(state) =~ editor.email
  end

  test "whoever joins later gets every editor's newest state" do
    {:ok, _, socket} = join_as(person("editor"))
    push(socket, "sync_step2", %{"update" => [1]})
    push(socket, "sync_step2", %{"update" => [2]})
    ref = push(socket, "sync_step1", %{"vector" => []})
    assert_reply ref, :ok, %{updates: [[2]]}
  end
end
