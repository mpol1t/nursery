defmodule NurseryMacroTest do
  use ExUnit.Case, async: false

  defmodule ReadmeApp do
    use Nursery,
      app_name: :my_app,
      supervisor_name: __MODULE__.Sup,
      strategy: :one_for_one,
      children: [
        [spec: Supervisor.child_spec({Agent, fn -> 0 end}, id: :always), envs: :all],
        [spec: Supervisor.child_spec({Agent, fn -> 0 end}, id: :test_only), envs: [:test]],
        [spec: Supervisor.child_spec({Agent, fn -> 0 end}, id: :prod_only), envs: [:prod]]
      ]
  end

  defmodule ConfigChild do
    use Agent

    def start_link(config), do: Agent.start_link(fn -> config end)
  end

  defmodule DedicatedConfigChild do
    use Agent

    defdelegate start_link(config), to: ConfigChild
  end

  defmodule OmittedConfigApp do
    use Nursery,
      app_name: :nursery,
      supervisor_name: __MODULE__.Sup,
      strategy: :one_for_one,
      children: [
        [module: ConfigChild, envs: :all],
        [module: DedicatedConfigChild, config: &{:config, &1}, envs: :all],
        [spec: &Supervisor.child_spec({ConfigChild, {:spec, &1}}, id: :spec), envs: :all]
      ]
  end

  defmodule LiteralNilConfigApp do
    use Nursery,
      app_name: :nursery,
      supervisor_name: __MODULE__.Sup,
      strategy: :one_for_one,
      shared_config: nil,
      children: [[module: ConfigChild, envs: :all]]
  end

  defmodule CallbackNilConfigApp do
    use Nursery,
      app_name: :nursery,
      supervisor_name: __MODULE__.Sup,
      strategy: :one_for_one,
      shared_config: &__MODULE__.shared_config/0,
      children: [
        [module: ConfigChild, envs: :all],
        [module: DedicatedConfigChild, config: :dedicated, envs: :all],
        [spec: &Supervisor.child_spec({ConfigChild, {:spec, &1}}, id: :spec), envs: :all]
      ]

    def shared_config do
      SharedConfigCounter.increment()
      nil
    end
  end

  defmodule FalseConfigApp do
    use Nursery,
      app_name: :nursery,
      supervisor_name: __MODULE__.Sup,
      strategy: :one_for_one,
      shared_config: false,
      children: [[module: ConfigChild, envs: :all]]
  end

  defmodule FirstDefaultApp do
    use Nursery, app_name: :nursery_first_default_app, strategy: :one_for_one, children: []
  end

  defmodule SecondDefaultApp do
    use Nursery, app_name: :nursery_second_default_app, strategy: :one_for_one, children: []
  end

  setup do
    Application.delete_env(:agent_app, :environment)
    Application.delete_env(:shared_config_app, :environment)
    :ok
  end

  defp start_app!(mod) do
    start_supervised!(%{
      id:    {:app_under_test, mod},
      start: {mod, :start, [:normal, []]}
    })
  end

  test "two applications register live supervisors under their own default names" do
    for app <- [:nursery_first_default_app, :nursery_second_default_app] do
      previous_environment = Application.fetch_env(app, :environment)

      on_exit(fn ->
        case previous_environment do
          {:ok, value} -> Application.put_env(app, :environment, value)
          :error -> Application.delete_env(app, :environment)
        end
      end)

      Application.put_env(app, :environment, :test)
    end

    first = start_app!(FirstDefaultApp)
    second = start_app!(SecondDefaultApp)

    assert Process.whereis(FirstDefaultApp.Supervisor) == first
    assert Process.whereis(SecondDefaultApp.Supervisor) == second
    assert Process.alive?(first)
    assert Process.alive?(second)
  end

  test "the README configuration follows Mix and starts the expected children in :test" do
    readme = File.read!(Path.expand("../README.md", __DIR__))

    example =
      ~r/^```elixir\n(.*?)^```$/ms
      |> Regex.scan(readme, capture: :all_but_first)
      |> Enum.find_value(fn [block] ->
        if String.contains?(block, "config :my_app"), do: block
      end)

    assert example, "expected a README configuration example for :my_app"
    config = Config.Reader.eval!("config/config.exs", example, env: :test)
    assert config == [my_app: [environment: :test]]

    prod_config = Config.Reader.eval!("config/config.exs", example, env: :prod)
    assert prod_config == [my_app: [environment: :prod]]

    previous_environment = Application.fetch_env(:my_app, :environment)

    on_exit(fn ->
      case previous_environment do
        {:ok, value} -> Application.put_env(:my_app, :environment, value)
        :error -> Application.delete_env(:my_app, :environment)
      end
    end)

    Application.put_all_env(config)
    supervisor = start_app!(ReadmeApp)
    assert Process.whereis(ReadmeApp.Sup) == supervisor

    child_ids =
      Enum.map(Supervisor.which_children(supervisor), fn {id, pid, _type, _modules} ->
        assert is_pid(pid)
        id
      end)

    assert Enum.sort(child_ids) == [:always, :test_only]
  end

  test "in :test env only :all children run (2 agents)" do
    Application.put_env(:agent_app, :environment, :test)

    sup = start_app!(AgentApp)
    assert is_pid(sup)

    kids = Supervisor.which_children(AgentApp.Sup)
    assert length(kids) == 4

    counts = Supervisor.count_children(AgentApp.Sup)
    assert counts.active == 4
    assert counts.specs  == 4
  end

  test "in :prod env all envs [:prod | :all] run" do
    Application.put_env(:agent_app, :environment, :prod)

    _sup = start_app!(AgentApp)

    kids = Supervisor.which_children(AgentApp.Sup)
    assert length(kids) == 3
    assert Supervisor.count_children(AgentApp.Sup).active == 3
  end

  test "shared config is computed once and reused by child spec callbacks" do
    Application.put_env(:shared_config_app, :environment, :prod)
    start_supervised!(SharedConfigCounter)

    _sup = start_app!(SharedConfigApp)

    assert SharedConfigCounter.value() == 1
    assert Supervisor.count_children(SharedConfigApp.Sup).active == 3
  end

  describe "shared config received by children at startup" do
    setup do
      previous_environment = Application.fetch_env(:nursery, :environment)
      Application.put_env(:nursery, :environment, :test)

      on_exit(fn ->
        case previous_environment do
          {:ok, value} -> Application.put_env(:nursery, :environment, value)
          :error -> Application.delete_env(:nursery, :environment)
        end
      end)

      :ok
    end

    test "omission gives inheriting children [] and unary callbacks nil" do
      assert child_configs(start_app!(OmittedConfigApp)) == %{
               ConfigChild => [],
               DedicatedConfigChild => {:config, nil},
               :spec => {:spec, nil}
             }
    end

    test "children inherit literal nil" do
      assert child_configs(start_app!(LiteralNilConfigApp)) == %{ConfigChild => nil}
    end

    test "children inherit callback nil and dedicated config keeps precedence on each boot" do
      start_supervised!(SharedConfigCounter)

      expected_configs = %{
        ConfigChild => nil,
        DedicatedConfigChild => :dedicated,
        :spec => {:spec, nil}
      }

      assert child_configs(start_app!(CallbackNilConfigApp)) == expected_configs
      assert SharedConfigCounter.value() == 1

      stop_supervised!({:app_under_test, CallbackNilConfigApp})

      assert child_configs(start_app!(CallbackNilConfigApp)) == expected_configs
      assert SharedConfigCounter.value() == 2
    end

    test "children inherit false" do
      assert child_configs(start_app!(FalseConfigApp)) == %{ConfigChild => false}
    end
  end

  defp child_configs(supervisor) do
    Map.new(Supervisor.which_children(supervisor), fn {id, pid, _type, _modules} ->
      {id, Agent.get(pid, & &1)}
    end)
  end
end
