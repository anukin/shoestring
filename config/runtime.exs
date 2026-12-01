import Config

present_env = fn name ->
  case System.get_env(name) do
    value when is_binary(value) and value != "" -> value
    _ -> nil
  end
end

default_state_dir = fn
  :dev ->
    Path.expand(".shoestring/dev", File.cwd!())

  :test ->
    partition = System.get_env("MIX_TEST_PARTITION", "0")
    Path.join(System.tmp_dir!(), "shoestring-test-#{System.pid()}-#{partition}")

  :prod ->
    case :os.type() do
      {:unix, :darwin} ->
        Path.join(System.user_home!(), "Library/Application Support/Shoestring")

      {:unix, _name} ->
        case present_env.("XDG_STATE_HOME") do
          nil -> Path.join(System.user_home!(), ".local/state/shoestring")
          state_home -> Path.join(state_home, "shoestring")
        end

      _ ->
        Path.join(System.user_home!(), ".shoestring")
    end
end

state_override =
  if config_env() == :test do
    present_env.("SHOESTRING_TEST_STATE_DIR")
  else
    present_env.("SHOESTRING_STATE_DIR")
  end

state_dir = state_override || default_state_dir.(config_env())

config :shoestring,
  environment: config_env(),
  state_dir: state_dir

config :shoestring, Shoestring.Repo, database: Path.join(state_dir, "shoestring.db")

integer_env = fn name, default ->
  case present_env.(name) do
    nil ->
      default

    text ->
      case Integer.parse(text) do
        {value, ""} -> value
        _ -> raise "Invalid numeric configuration for #{name}"
      end
  end
end

if config_env() != :test and present_env.("SHOESTRING_API_ENABLED") == "1" do
  config :shoestring, :api_execution, %{
    enabled: true,
    monthly_cap_microusd: integer_env.("SHOESTRING_API_MONTHLY_CAP_MICROUSD", 0),
    accepted_price_version: present_env.("SHOESTRING_API_PRICE_VERSION"),
    model: "gpt-6-luna",
    max_output_tokens: integer_env.("SHOESTRING_API_MAX_OUTPUT_TOKENS", 4096)
  }
end

if config_env() != :test and present_env.("SHOESTRING_LOCAL_ENABLED") == "1" do
  config :shoestring, :local_execution, %{
    enabled: true,
    cloud_disabled_confirmed: present_env.("SHOESTRING_LOCAL_CLOUD_DISABLED_CONFIRMED") == "1",
    model: present_env.("SHOESTRING_LOCAL_MODEL"),
    model_digest: present_env.("SHOESTRING_LOCAL_MODEL_DIGEST"),
    server_version: present_env.("SHOESTRING_LOCAL_SERVER_VERSION"),
    context_tokens: integer_env.("SHOESTRING_LOCAL_CONTEXT_TOKENS", 8192),
    max_output_tokens: integer_env.("SHOESTRING_LOCAL_MAX_OUTPUT_TOKENS", 512)
  }
end

if present_env.("PHX_SERVER") do
  config :shoestring, ShoestringWeb.Endpoint, server: true
end

if config_env() in [:dev, :prod] do
  # Both supported UI environments deliver admitted runs through the durable
  # worker. Test keeps explicit effect injection and the unconfigured default.
  config :shoestring, :dispatch_effect, Shoestring.Harness.Dispatch.ElfEffect

  # Wakeup and handoff deliveries re-observe capacity through the Observatory.
  # Handoffs scope the observation to the receiving provider. Test workers keep
  # explicit observation injection and fail closed without it.
  observer = {Shoestring.Cobbler.WakeupObserve, :observe, []}
  config :shoestring, :wakeup_observe, observer
  config :shoestring, :handoff_observe, observer
end

if config_env() == :prod do
  if present_env.("SHOESTRING_AUTOMATION") == "off" do
    config :shoestring, :capacity_monitors, claude: [enabled: false], codex: [enabled: false]
    config :shoestring, Oban, queues: false, plugins: false

    for key <- [
          :dispatch_reconciler,
          :wakeup_reconciler,
          :handoff_reconciler,
          :elf_reconciler,
          :plan_execution_reconciler,
          :reservation_control_reconciler,
          :plan_child_inbox_reconciler,
          :terminal_recovery,
          :model_catalog_refresh_on_start
        ] do
      config :shoestring, key, false
    end
  end

  bind_address = present_env.("SHOESTRING_BIND") || "127.0.0.1"

  bind_ip =
    case :inet.parse_address(String.to_charlist(bind_address)) do
      {:ok, address} -> address
      {:error, reason} -> raise "invalid SHOESTRING_BIND #{inspect(bind_address)}: #{reason}"
    end

  port = String.to_integer(present_env.("PORT") || "4000")
  host = present_env.("PHX_HOST") || "localhost"

  config :shoestring, :dns_cluster_query, present_env.("DNS_CLUSTER_QUERY")

  config :shoestring, Shoestring.Repo,
    pool_size: String.to_integer(present_env.("POOL_SIZE") || "5")

  config :shoestring, ShoestringWeb.Endpoint,
    url: [host: host, port: port, scheme: "http"],
    http: [ip: bind_ip, port: port]
end
