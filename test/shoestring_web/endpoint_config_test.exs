defmodule ShoestringWeb.EndpointConfigTest do
  use ExUnit.Case, async: false

  import ExUnit.CaptureLog
  import Plug.Conn
  import Plug.Test

  alias Phoenix.Socket.Transport
  alias ShoestringWeb.Endpoint

  @loopback {127, 0, 0, 1}

  test "source and release servers use the Observatory for both delivery queues" do
    observer = {Shoestring.Cobbler.WakeupObserve, :observe, []}

    for env <- [:dev, :prod, :test] do
      config = Config.Reader.read!("config/runtime.exs", env: env)[:shoestring]
      expected = if env == :test, do: nil, else: observer

      assert config[:wakeup_observe] == expected, "unexpected wakeup observer for #{env}"
      assert config[:handoff_observe] == expected, "unexpected handoff observer for #{env}"
    end
  end

  test "the source endpoint defers its secret to application startup" do
    config = Config.Reader.read!("config/config.exs", env: :dev)[:shoestring]
    assert is_nil(config[ShoestringWeb.Endpoint][:secret_key_base])
  end

  test "the source endpoint checks for exact same-origin browser sockets" do
    config = Config.Reader.read!("config/config.exs", env: :dev)[:shoestring]

    assert config[ShoestringWeb.Endpoint][:check_origin] == :conn
  end

  test "source browser requests and LiveView origins honor the loopback policy" do
    original = Application.fetch_env!(:shoestring, Endpoint)
    source = Config.Reader.read!("config/dev.exs")[:shoestring][Endpoint]
    source_policy = Keyword.take(source, [:allowed_hosts, :check_origin])
    Endpoint.config_change([{Endpoint, Keyword.merge(original, source_policy)}], [])
    on_exit(fn -> Endpoint.config_change([{Endpoint, original}], []) end)

    for host <- ["localhost", "127.0.0.1", "[::1]"] do
      origin = "http://#{host}:4000"
      assert origin |> asset_request() |> Endpoint.call([]) |> Map.fetch!(:status) == 200
      refute liveview_origin(origin, origin).halted
    end

    assert asset_request("http://example.invalid:4000")
           |> Endpoint.call([])
           |> Map.fetch!(:status) == 403

    assert %{status: 403} =
             Endpoint.call(conn(:get, "http://example.invalid:4000/live/longpoll"), [])

    capture_log(fn ->
      for origin <- ["https://example.invalid", "http://localhost:4001", "http://127.0.0.1:4000"] do
        assert %{halted: true, status: 403} = liveview_origin("http://localhost:4000", origin)
      end
    end)
  end

  test "development, test, and production defaults bind to loopback" do
    assert endpoint_ip(Config.Reader.read!("config/dev.exs")) == @loopback
    assert endpoint_ip(Config.Reader.read!("config/test.exs")) == @loopback

    with_env("SECRET_KEY_BASE", String.duplicate("x", 64), fn ->
      assert endpoint_ip(Config.Reader.read!("config/runtime.exs", env: :prod)) == @loopback
    end)
  end

  test "production binding changes only with the explicit SHOESTRING_BIND override" do
    with_env("SECRET_KEY_BASE", String.duplicate("x", 64), fn ->
      with_env("SHOESTRING_BIND", "127.0.0.2", fn ->
        assert endpoint_ip(Config.Reader.read!("config/runtime.exs", env: :prod)) ==
                 {127, 0, 0, 2}
      end)
    end)
  end

  defp endpoint_ip(config) do
    config
    |> Keyword.fetch!(:shoestring)
    |> Enum.find_value(fn
      {ShoestringWeb.Endpoint, endpoint_config} -> get_in(endpoint_config, [:http, :ip])
      _other -> nil
    end)
  end

  defp asset_request(origin), do: conn(:get, origin <> "/assets/vendor/phoenix/phoenix.js")

  defp liveview_origin(request_origin, origin) do
    conn(:get, request_origin <> "/live/websocket")
    |> put_req_header("origin", origin)
    |> Transport.check_origin(Phoenix.LiveView.Socket, Endpoint, [])
  end

  defp with_env(name, value, fun) do
    previous = System.get_env(name)
    System.put_env(name, value)

    try do
      fun.()
    after
      restore_env(name, previous)
    end
  end

  defp restore_env(name, nil), do: System.delete_env(name)
  defp restore_env(name, value), do: System.put_env(name, value)
end
