defmodule Bacon8Web.Plugs.RateLimitPlug do
  @moduledoc """
  Rate limiting plug using ETS for in-memory storage.
  Implements sliding window rate limiting with configurable limits per endpoint.

  Who is counted: the signed-in player, else the visitor's address. An address that names no one visitor (behind Docker
  Desktop everybody arrives from the same one, `Bacon8.Security.blockable_ip?/1`) is counted too, but as the crowd it is:
  20 times the limit, so five players can't use up everyone's sign-ins.
  """
  
  import Plug.Conn
  require Logger

  @default_limits %{
    # Authentication endpoints - strict limits
    "auth_login" => %{attempts: 5, window_ms: 300_000},      # 5 attempts per 5 minutes
    "auth_register" => %{attempts: 3, window_ms: 600_000},   # 3 attempts per 10 minutes
    "auth_verify" => %{attempts: 10, window_ms: 300_000},    # 10 verification attempts per 5 minutes
    
    # General API - lenient limits
    "api_general" => %{attempts: 200, window_ms: 60_000}     # 200 requests per minute
  }

  # how many visitors' worth of requests an address everyone shares may make
  @shared_times 20

  def init(opts) do
    endpoint = Keyword.get(opts, :endpoint, "api_general")
    custom_limits = Keyword.get(opts, :limits, %{})
    
    limits = Map.merge(@default_limits, custom_limits)
    
    %{
      endpoint: endpoint,
      limits: Map.get(limits, endpoint, @default_limits["api_general"])
    }
  end

  def call(conn, %{endpoint: endpoint, limits: %{attempts: max_attempts, window_ms: window_ms}}) do
    # ETS table created at application startup
    
    {who, max_attempts} = who(conn, max_attempts)
    key = "#{endpoint}:#{who}"
    now = System.system_time(:millisecond)
    
    case check_rate_limit(key, max_attempts, window_ms, now) do
      :ok ->
        conn
      {:error, :rate_limited, reset_time} ->
        Logger.warning("Rate limit exceeded for #{endpoint} from #{who}")
        
        conn
        |> put_resp_header("x-ratelimit-limit", to_string(max_attempts))
        |> put_resp_header("x-ratelimit-remaining", "0")
        |> put_resp_header("x-ratelimit-reset", to_string(reset_time))
        |> send_resp(429, Jason.encode!(%{
          error: "Rate limit exceeded",
          message: "Too many requests. Please try again later.",
          retry_after: div(reset_time - now, 1000)
        }))
        |> halt()
    end
  end

  # Private functions

  # the player, or the visitor's address (already worked out by Bacon8Web.ClientIP in the endpoint), and their limit
  defp who(conn, max_attempts) do
    ip = Bacon8Web.ClientIP.format(conn.remote_ip)

    case Guardian.Plug.current_resource(conn) do
      %{id: id} -> {"user:#{id}", max_attempts}
      _ -> {ip, if(Bacon8.Security.blockable_ip?(ip), do: max_attempts, else: max_attempts * @shared_times)}
    end
  end

  defp check_rate_limit(key, max_attempts, window_ms, now) do
    case :ets.lookup(:rate_limit_table, key) do
      [] ->
        # First request
        :ets.insert(:rate_limit_table, {key, [now]})
        :ok
      [{^key, timestamps}] ->
        # Filter out old timestamps outside the window
        cutoff = now - window_ms
        recent_timestamps = Enum.filter(timestamps, &(&1 > cutoff))
        
        if length(recent_timestamps) >= max_attempts do
          # Rate limited - calculate reset time
          oldest_in_window = Enum.min(recent_timestamps)
          reset_time = oldest_in_window + window_ms
          {:error, :rate_limited, reset_time}
        else
          # Within limits - add current timestamp
          new_timestamps = [now | recent_timestamps]
          :ets.insert(:rate_limit_table, {key, new_timestamps})
          :ok
        end
    end
  end

  @doc """
  Cleanup function to remove old entries from the rate limit table.
  Should be called periodically (e.g., via a GenServer or cron job).
  """
  def cleanup_old_entries do
    now = System.system_time(:millisecond)
    # Remove entries older than 1 hour
    cutoff = now - 3_600_000
    
    :ets.foldl(fn {key, timestamps}, acc ->
      recent_timestamps = Enum.filter(timestamps, &(&1 > cutoff))
      if Enum.empty?(recent_timestamps) do
        :ets.delete(:rate_limit_table, key)
      else
        :ets.insert(:rate_limit_table, {key, recent_timestamps})
      end
      acc
    end, [], :rate_limit_table)
  end
end