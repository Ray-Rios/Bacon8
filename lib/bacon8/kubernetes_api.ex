defmodule Bacon8.KubernetesApi do
  @moduledoc """
  One HTTPS request to this cluster's API server, signed with the pod's own service account. The games' `Kubernetes` modules
  (RaysSpaceSim, Tears of Babylon) say what to ask for; this is how it is asked, once, for both.

  Erlang's own HTTP client carries it (until 2026-12-22 HTTPoison did, and held an old `hackney` with published holes for the
  sake of these few calls). The server's certificate is checked against the cluster's CA: the token can create workloads, and
  handing it to an unverified endpoint is how a cluster stops being yours.
  """

  require Logger

  @sa_dir "/var/run/secrets/kubernetes.io/serviceaccount"
  @timeout 15_000

  @doc """
  `{:ok, status, body}` (decoded JSON; `raw: true` leaves the text as it is, for a pod's log) or `{:error, reason}`.

  Options: `content_type:` (Kubernetes reads from it which kind of PATCH it was sent), `raw:`, `timeout:` in ms; and for the
  tests `url:` and `sa_dir:`.
  """
  def request(method, path, body \\ nil, opts \\ []) do
    sa_dir = Keyword.get(opts, :sa_dir, @sa_dir)
    timeout = Keyword.get(opts, :timeout, @timeout)

    with {:ok, token} <- File.read(Path.join(sa_dir, "token")) do
      url = String.to_charlist(Keyword.get_lazy(opts, :url, &api_url/0) <> path)
      headers = [{~c"authorization", String.to_charlist("Bearer " <> String.trim(token))}, {~c"accept", ~c"application/json"}]
      type = String.to_charlist(Keyword.get(opts, :content_type, "application/json"))
      # (a GET can't carry a body here; nothing asks it to)
      req = if method in [:get, :head], do: {url, headers}, else: {url, headers, type, if(is_nil(body), do: "", else: Jason.encode!(body))}

      http = [
        timeout: timeout,
        connect_timeout: timeout,
        autoredirect: false,
        ssl: [
          verify: :verify_peer,
          depth: 5,
          cacertfile: String.to_charlist(Path.join(sa_dir, "ca.crt")),
          customize_hostname_check: [match_fun: :public_key.pkix_verify_hostname_match_fun(:https)]
        ]
      ]

      {:ok, _} = Application.ensure_all_started([:inets, :ssl])

      case :httpc.request(method, req, http, body_format: :binary) do
        {:ok, {{_, status, _}, _, raw}} ->
          {:ok, status, if(Keyword.get(opts, :raw, false), do: raw, else: decode(raw))}

        {:error, reason} ->
          Logger.error("Kubernetes API #{method} #{path} failed: #{inspect(reason)}")
          {:error, reason}
      end
    else
      {:error, reason} -> {:error, {:no_service_account, reason}}
    end
  end

  # By DNS name, not by KUBERNETES_SERVICE_HOST: that is the API server's address, and its certificate is made out to the
  # names (`kubernetes.default.svc` and its shorter forms). Connecting by address fails the name check.
  defp api_url, do: "https://kubernetes.default.svc:" <> System.get_env("KUBERNETES_SERVICE_PORT", "443")

  defp decode(""), do: %{}

  defp decode(raw) do
    case Jason.decode(raw) do
      {:ok, map} -> map
      _ -> %{"raw" => raw}
    end
  end
end
