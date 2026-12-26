defmodule Bacon8Web.Api.ApiController do
  use Bacon8Web, :controller

  @doc """
  GET /api/status
  Returns service status information matching the Rust API format.
  """
  def status(conn, _params) do
    response = %{
      success: true,
      data: %{
        service: "world_builder_service",
        version: "0.1.0",
        status: "running",
        timestamp: DateTime.utc_now() |> DateTime.to_iso8601()
      },
      message: "Service status retrieved"
    }

    conn
    |> put_status(:ok)
    |> put_resp_header("content-type", "application/json")
    |> json(response)
  end
end
