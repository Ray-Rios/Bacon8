defmodule Bacon8.LogBufferHandler do
  @moduledoc """
  A `:logger` handler that keeps the latest log lines in `Bacon8.LogBuffer`, which `/admin/security` shows.
  """

  @doc "Starts keeping log lines, `:info` and up."
  def attach do
    :logger.add_handler(:bacon8_log_buffer, __MODULE__, %{
      level: :info,
      formatter: Logger.Formatter.new(format: "$date $time [$level] $message", colors: [enabled: false])
    })
  end

  @doc false
  def log(%{level: level, meta: meta} = event, %{formatter: {formatter, config}}) do
    line = event |> formatter.format(config) |> IO.chardata_to_string() |> String.trim_trailing()
    Bacon8.LogBuffer.add_entry(level, line, Map.take(meta, [:mfa, :file, :line, :request_id, :pid]))
  end
end
