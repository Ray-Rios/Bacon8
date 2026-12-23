defmodule Bacon8.KubernetesApiTest do
  # The one request both games' Kubernetes modules make, against a real HTTPS server with a certificate authority of its own.
  use ExUnit.Case, async: false

  import ExUnit.CaptureLog

  alias Bacon8.KubernetesApi

  defmodule Server do
    import Plug.Conn
    def init(o), do: o

    def call(conn, _) do
      {:ok, body, conn} = read_body(conn)
      seen = %{method: conn.method, path: conn.request_path, query: conn.query_string, body: body, auth: get_req_header(conn, "authorization"), type: get_req_header(conn, "content-type")}

      case conn.request_path do
        "/log" -> send_resp(conn, 200, "line one\nline two")
        "/gone" -> send_resp(conn, 404, ~s({"message":"not found"}))
        "/moved" -> conn |> put_resp_header("location", "/echo") |> send_resp(302, "")
        _ -> send_resp(conn, 201, Jason.encode!(seen))
      end
    end
  end

  # an authority, and a server's certificate signed by it, in this machine's name
  defp certificates do
    c = [digest: :sha256, key: {:rsa, 2048, 65537}]
    :public_key.pkix_test_data(%{server_chain: %{root: c, intermediates: [], peer: c}, client_chain: %{root: c, intermediates: [], peer: c}})
  end

  setup do
    %{server_config: server, client_config: client} = certificates()

    dir = Path.join(System.tmp_dir!(), "k8s-#{System.unique_integer([:positive])}")
    File.mkdir_p!(dir)
    pem = for der <- client[:cacerts], do: {:Certificate, der, :not_encrypted}
    File.write!(Path.join(dir, "ca.crt"), :public_key.pem_encode(pem))
    File.write!(Path.join(dir, "token"), "secret-token\n")

    ref = :"k8s_#{System.unique_integer([:positive])}"
    {:ok, _} = Plug.Cowboy.https(Server, [], [ref: ref, port: 0] ++ Keyword.take(server, [:cert, :key, :cacerts]))
    on_exit(fn -> Plug.Cowboy.shutdown(ref); File.rm_rf(dir) end)
    %{dir: dir, opts: [sa_dir: dir, url: "https://#{:net_adm.localhost()}:#{:ranch.get_port(ref)}"]}
  end

  test "each kind of request as Kubernetes reads it", %{opts: opts} do
    assert {:ok, 201, got} = KubernetesApi.request(:get, "/apis/batch/v1/jobs?limit=2", nil, opts)
    assert %{"method" => "GET", "path" => "/apis/batch/v1/jobs", "query" => "limit=2", "auth" => ["Bearer secret-token"]} = got

    assert {:ok, 201, %{"method" => "POST", "body" => body, "type" => ["application/json"]}} = KubernetesApi.request(:post, "/jobs", %{a: 1}, opts)
    assert Jason.decode!(body) == %{"a" => 1}

    patch = [content_type: "application/merge-patch+json"] ++ opts
    assert {:ok, 201, %{"method" => "PATCH", "type" => ["application/merge-patch+json"]}} = KubernetesApi.request(:patch, "/jobs/x", %{b: 2}, patch)
    assert {:ok, 201, %{"method" => "DELETE", "body" => ""}} = KubernetesApi.request(:delete, "/jobs/x", nil, opts)
  end

  test "answers that aren't a yes, text, and no following of redirects", %{opts: opts} do
    assert {:ok, 404, %{"message" => "not found"}} = KubernetesApi.request(:get, "/gone", nil, opts)
    assert {:ok, 200, "line one\nline two"} = KubernetesApi.request(:get, "/log", nil, [raw: true] ++ opts)
    assert {:ok, 302, %{}} = KubernetesApi.request(:get, "/moved", nil, opts)
  end

  test "the token never goes to a server the cluster's authority didn't sign for", %{dir: dir, opts: opts} do
    %{client_config: other} = certificates()
    File.write!(Path.join(dir, "ca.crt"), :public_key.pem_encode(for(der <- other[:cacerts], do: {:Certificate, der, :not_encrypted})))
    assert capture_log(fn -> assert {:error, _} = KubernetesApi.request(:get, "/echo", nil, opts) end) =~ "failed"
  end

  test "nor to one with another name", %{opts: opts} do
    port = opts[:url] |> URI.parse() |> Map.get(:port)
    assert capture_log(fn -> assert {:error, _} = KubernetesApi.request(:get, "/echo", nil, Keyword.put(opts, :url, "https://127.0.0.1:#{port}")) end) =~ "failed"
  end

  test "outside a cluster" do
    assert {:error, {:no_service_account, :enoent}} = KubernetesApi.request(:get, "/x", nil, sa_dir: "/nowhere")
  end
end
