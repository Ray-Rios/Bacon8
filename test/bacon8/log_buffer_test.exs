defmodule Bacon8.LogBufferTest do
  # The log lines /admin/security shows come through a :logger handler (Bacon8.LogBufferHandler).
  use ExUnit.Case, async: false

  test "a logged line reaches the buffer with its level" do
    event = %{level: :error, msg: {:string, "the kettle is on fire"}, meta: %{time: System.system_time(:microsecond), pid: self(), request_id: "r-1"}}
    {:ok, config} = :logger.get_handler_config(:bacon8_log_buffer)
    Bacon8.LogBufferHandler.log(event, config)

    assert %{level: :error, message: message, metadata: %{request_id: "r-1"}} =
             Enum.find(Bacon8.LogBuffer.get_entries(500), &(&1.message =~ "the kettle is on fire"))

    assert message =~ "[error]"
  end
end
