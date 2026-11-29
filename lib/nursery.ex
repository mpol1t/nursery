defmodule Nursery do
  @moduledoc """
  The `Nursery` module provides functionality for setting up a supervisor
  with child processes filtered by environment.

  This module defines a macro `__using__/1` that can be used in an Elixir
  application to configure a supervisor for child processes. The supervisor's
  child processes are dynamically filtered based on the application's environment.
  An optional shared config can be resolved once during boot and passed to each child.

  ## Example

      defmodule MyApp do
        use Nursery,
          app_name: :my_app,
          strategy: :one_for_one,
          shared_config: &__MODULE__.shared_config/0,
          children: [
            [module: Foo, envs: :all],
            [module: Bar, config: [b: 2], envs: [:prod, :dev]],
            [module: Baz, config: &baz_config/1, envs: [:test]]
          ]

        def shared_config, do: [token: "abc123"]
        def baz_config(shared), do: Keyword.put(shared, :mode, :test)
      end

  Set the required `:environment` key in `config/config.exs` under the
  application name passed as `app_name`.

      import Config

      config :my_app,
        environment: config_env()
  """

  @doc """
  Macro used to configure the application and supervisor.

  It accepts options that define the child processes and the supervision strategy.
  The children are filtered based on the application's environment.

  ## Options

    - `:app_name` (atom) - The name of the application, used to fetch configuration.
    - `:children` ([keyword()]) - A list of child process specifications.
    - `:strategy` (atom) - The supervision strategy (e.g., `:one_for_one`, `:rest_for_one`).
    - `:supervisor_name` (atom) - The supervisor's registered name (optional, defaults to `__MODULE__.Supervisor` in the module that calls `use Nursery`).
    - `:shared_config` (term | (() -> term)) - Optional config resolved once and available to child config/spec callbacks.
  """
  defmacro __using__(opts) do
    app_name        = opts[:app_name]
    children        = opts[:children]
    strategy        = opts[:strategy]
    shared_config   = Keyword.fetch(opts, :shared_config)
    supervisor_name = Keyword.get(opts, :supervisor_name, Module.concat(__CALLER__.module, "Supervisor"))

    quote do
      use Application

      def start(_type, _args) do
        Supervisor.start_link(children(), strategy: unquote(strategy), name: unquote(supervisor_name))
      end

      defp children do
        env = Application.fetch_env!(unquote(app_name), :environment)

        Nursery.Utils.build_children_from_option(
          unquote(children),
          env,
          unquote(shared_config)
        )
      end
    end
  end
end
