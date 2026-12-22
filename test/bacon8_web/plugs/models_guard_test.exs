defmodule Bacon8Web.Plugs.ModelsGuardTest do
  use ExUnit.Case, async: true
  import Plug.Test
  import Plug.Conn

  alias Bacon8Web.Plugs.ModelsGuard

  setup do
    root = Path.join(System.tmp_dir!(), "models_guard_#{System.unique_integer([:positive])}")
    File.mkdir_p!(Path.join(root, "Humans"))
    on_exit(fn -> File.rm_rf!(root) end)
    %{root: root}
  end

  defp run(path, root) do
    conn(:get, path) |> put_req_header("accept-encoding", "gzip") |> ModelsGuard.call(ModelsGuard.init(root: root))
  end

  test "only runtime formats get through", %{root: root} do
    assert run("/models/Humans/Male.blend", root).status == 404
    assert run("/models/Humans/Male.glb.gz", root).status == 404
    refute run("/models/Humans/Male.glb", root).halted
    refute run("/models/Humans/b8_jiggle.json", root).halted
  end

  test "the KTX2 transcoder gets through, and no other script", %{root: root} do
    refute run("/models/vendor/basis/basis_transcoder.js", root).halted
    refute run("/models/vendor/basis/basis_transcoder.wasm", root).halted
    assert run("/models/vendor/basis/other.js", root).status == 404
    assert run("/models/Humans/basis_transcoder.js", root).status == 404
    assert run("/models/vendor/basis/basis_transcoder.wasm.gz", root).status == 404
  end

  # Bacon World's newer female body: her licence doesn't allow a plain download (c:Bacon8.Plugin.private_models/0).
  test "a plugin's private models are refused, however the address is written", %{root: root} do
    for private <- Bacon8.Plugins.private_models() do
      path = if String.ends_with?(private, "/"), do: private <> "any_piece.glb", else: private

      for written <- [path, String.replace(path, "_", "%5F"), String.replace(path, "e", "%65"), String.replace(path, "/", "//")] do
        assert run("/models/" <> written, root).status == 404, written
      end
    end

    refute run("/models/Humans/Female_v2_other.glb", root).halted
  end

  test "a .gz older than its file isn't used", %{root: root} do
    glb = Path.join(root, "Humans/Male.glb")
    File.write!(glb, "new")
    File.write!(glb <> ".gz", "old")
    File.touch!(glb <> ".gz", System.os_time(:second) - 60)
    assert get_req_header(run("/models/Humans/Male.glb", root), "accept-encoding") == []

    File.touch!(glb <> ".gz", System.os_time(:second) + 60)
    assert get_req_header(run("/models/Humans/Male.glb", root), "accept-encoding") == ["gzip"]
  end
end
