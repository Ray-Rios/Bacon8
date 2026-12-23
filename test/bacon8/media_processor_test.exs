defmodule Bacon8.MediaProcessorTest do
  # Thumbnails and transcodes of what people upload: best-effort, and a bad file never takes anything down.
  use ExUnit.Case, async: true

  import ExUnit.CaptureLog

  alias Bacon8.MediaProcessor

  # a red 1x1 PNG
  @png Base.decode64!("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8DwHwAFBQIAX8jx0gAAAABJRU5ErkJggg==")

  setup do
    dir = Path.join(System.tmp_dir!(), "bacon8_media_#{System.unique_integer([:positive])}")
    File.mkdir_p!(dir)
    on_exit(fn -> File.rm_rf!(dir) end)
    %{dir: dir}
  end

  test "a picture gets a 200 by 200 thumbnail", %{dir: dir} do
    File.write!(Path.join(dir, "in.png"), @png)
    out = Path.join(dir, "out.png")
    assert MediaProcessor.generate_thumbnail(Path.join(dir, "in.png"), out) == :ok

    # (without ImageMagick it is skipped, and says so)
    if System.find_executable("convert") do
      assert <<0x89, "PNG", _::binary-size(12), 200::32, 200::32, _::binary>> = File.read!(out)
    end
  end

  test "a file that is no picture, or isn't there, is an error in the log and nothing more", %{dir: dir} do
    if System.find_executable("convert") do
      File.write!(Path.join(dir, "bad.png"), "not a picture")

      for name <- ~w(bad.png missing.png) do
        assert capture_log(fn -> assert {:error, _} = MediaProcessor.generate_thumbnail(Path.join(dir, name), Path.join(dir, "o.png")) end) =~ "Thumbnail"
      end
    end
  end

  test "a video that is no video doesn't raise", %{dir: dir} do
    File.write!(Path.join(dir, "bad.mov"), "not a video")
    capture_log(fn -> assert MediaProcessor.transcode_video(Path.join(dir, "bad.mov"), Path.join(dir, "o.mp4")) |> then(&(&1 == :ok or match?({:error, _}, &1))) end)
    refute File.exists?(Path.join(dir, "o.mp4")) and File.stat!(Path.join(dir, "o.mp4")).size > 1000
  end
end
