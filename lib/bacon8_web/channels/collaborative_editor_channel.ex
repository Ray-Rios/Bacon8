defmodule Bacon8Web.CollaborativeEditorChannel do
  @moduledoc """
  Phoenix Channel for real-time collaborative editing using Y.js CRDT.
  
  This channel handles:
  - Document synchronization via Y.js updates
  - Presence tracking (who's editing)
  - Cursor positions and selections
  - User awareness (names, colors)

  Who is editing is who signed in to the socket (`Bacon8Web.UserSocket`), never an id the browser sends. Only the roles
  that write content may join, and nobody's email address is sent out.

  The updates are kept in memory on one node while it runs. The document itself is saved by the page's own form
  (`editor-autosave`), so nothing here is written to the database.
  """
  
  use Bacon8Web, :channel
  alias Bacon8.Accounts
  alias Bacon8.Content.Moderation

  @impl true
  def join("collab:" <> document_id, _payload, socket) do
    user = Accounts.get_user!(socket.assigns.user_id)

    if Moderation.staff?(user) do
      send(self(), {:after_join, document_id})
      {:ok, %{document_id: document_id}, socket |> assign(:document_id, document_id) |> assign(:user, user)}
    else
      {:error, %{reason: "unauthorized"}}
    end
  end

  @impl true
  def handle_info({:after_join, _document_id}, socket) do
    # Track user presence
    {:ok, _} = Bacon8Web.Presence.track(
      socket,
      socket.assigns.user_id,
      %{
        user_id: socket.assigns.user_id,
        name: display_name(socket.assigns.user),
        avatar_url: socket.assigns.user.avatar_url,
        avatar_color: socket.assigns.user.avatar_color || "#3B82F6",
        online_at: System.system_time(:second)
      }
    )
    
    # Send current presence list to the user
    push(socket, "presence_state", Bacon8Web.Presence.list(socket))
    
    {:noreply, socket}
  end
  
  @impl true
  def handle_info(%{event: "presence_diff", payload: diff}, socket) do
    # Notify client of presence changes (users joining/leaving)
    push(socket, "presence_diff", diff)
    {:noreply, socket}
  end

  @impl true
  def handle_in("sync_step1", %{"vector" => vector}, socket) do
    # Y.js sync step 1: Client sends state vector, server responds with missing updates
    document_id = socket.assigns.document_id
    
    missing_updates = get_missing_updates(document_id, vector)
    
    {:reply, {:ok, %{updates: missing_updates}}, socket}
  end

  @impl true
  def handle_in("sync_step2", %{"update" => update}, socket) do
    # Y.js sync step 2: Client sends an update, server broadcasts to other clients
    document_id = socket.assigns.document_id
    user_id = socket.assigns.user_id
    
    # Kept for whoever joins later
    store_update(document_id, user_id, update)
    
    # Broadcast to all other users editing this document (except sender)
    broadcast_from(socket, "sync_update", %{
      update: update,
      user_id: user_id
    })
    
    {:noreply, socket}
  end

  @impl true
  def handle_in("awareness", %{"state" => awareness_state}, socket) do
    # Y.js awareness: Track cursor position, selection, and user state
    user_id = socket.assigns.user_id
    
    # Broadcast awareness to all users
    broadcast(socket, "awareness_update", %{
      user_id: user_id,
      state: awareness_state
    })
    
    {:noreply, socket}
  end

  @impl true
  def handle_in("cursor", %{"position" => position, "selection" => selection}, socket) do
    # Track cursor position and text selection for live cursor indicators
    user_id = socket.assigns.user_id
    user = socket.assigns.user
    
    broadcast_from(socket, "cursor_update", %{
      user_id: user_id,
      name: display_name(user),
      color: user.avatar_color || "#3B82F6",
      position: position,
      selection: selection
    })
    
    {:noreply, socket}
  end

  @impl true
  def handle_in("typing", _payload, socket) do
    # Broadcast typing indicator
    user_id = socket.assigns.user_id
    user = socket.assigns.user
    
    broadcast_from(socket, "user_typing", %{
      user_id: user_id,
      name: display_name(user)
    })
    
    {:noreply, socket}
  end

  # Private helper functions

  defp display_name(user), do: user.name || "Editor"

  # What the browser sends is its whole state (Y.encodeStateAsUpdate), so the newest from each editor is all there is to
  # keep; Yjs merges them, and ignores what it already has.
  defp get_missing_updates(document_id, _vector) do
    case :ets.lookup(:yjs_documents, document_id) do
      [{^document_id, updates}] -> Map.values(updates)
      [] -> []
    end
  end

  defp store_update(document_id, user_id, update) do
    known =
      case :ets.lookup(:yjs_documents, document_id) do
        [{^document_id, updates}] -> updates
        [] -> %{}
      end

    :ets.insert(:yjs_documents, {document_id, Map.put(known, user_id, update)})
  end
end
