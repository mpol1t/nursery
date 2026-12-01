defmodule Nursery.Utils do
  @moduledoc """
  The `Nursery.Utils` module provides utility functions for filtering
  child process specifications based on the environment.
  """

  @typedoc "A module, `{module, arg}` tuple, or child spec map accepted by `Supervisor.start_link/2`."
  @type child_spec() :: Supervisor.module_spec() | Supervisor.child_spec()

  @typedoc "`:all` or a list of environment atoms. An empty list selects no environments."
  @type env_selector() :: :all | [atom()]

  @typedoc """
  A keyword list with `:envs` and either `:module` or `:spec`.

  A module declaration can include `:config` as a value or a unary callback that
  returns the config. A custom spec declaration supplies a `t:child_spec/0` or a
  unary callback that returns one.
  If `:spec` is present, it takes precedence over `:module` and `:config`.
  """
  @type child_declaration() :: [
          envs: env_selector(),
          module: module(),
          config: (term() -> term()) | term(),
          spec: child_spec() | (term() -> child_spec())
        ]

  @typedoc "A shared config value or a zero-arity callback that returns it."
  @type shared_config() :: (() -> term()) | term()

  @doc """
  Filters child declarations by environment and returns their child specs in declaration order.

  The `:envs` field accepts `:all` or a proper list of atoms. A child is included if
  the selector is `:all` or the list contains the current environment or `:all`.
  An empty list excludes the child.

  A selected module declaration produces a `{module, config}` tuple. Omitted config
  defaults to `[]`. A selected custom spec is returned as supplied, whether it is a
  module, a `{module, arg}` tuple, or a child spec map. Unary `:config` and `:spec`
  callbacks run only for selected declarations and receive `nil`.

  Raises `ArgumentError` when a declaration omits required keys or a selector is an
  unsupported standalone value, an improper list, or a list containing a non-atom.
  The entire selector list must be valid even if an earlier member matches.

  ## Example

      iex> spec = %{id: :worker, start: {Agent, :start_link, [:erlang, :node, []]}}
      iex> Nursery.Utils.filter_by_env([[spec: spec, envs: :all]], :test)
      [%{id: :worker, start: {Agent, :start_link, [:erlang, :node, []]}}]
  """
  @spec filter_by_env([child_declaration()], atom()) :: [child_spec()]
  def filter_by_env(specs, env) do
    materialize_specs(specs, env, nil, [])
  end

  @doc """
  Builds child specs for the given environment using the declarations, selector
  rules, and result order described in `filter_by_env/2`.

  Shared config can be a value or a zero-arity callback, which runs once per call.
  Unary `:config` and `:spec` callbacks for selected declarations receive the
  resolved value. A selected module declaration with omitted `:config` inherits
  that value, defaulting to `[]` when it is `nil`.
  """
  @spec build_children([child_declaration()], atom(), shared_config()) :: [child_spec()]
  def build_children(specs, env, shared_config) do
    shared = resolve_shared_config(shared_config)
    materialize_specs(specs, env, shared, default_child_config(shared))
  end

  @doc false
  @spec build_children_from_option([child_declaration()], atom(), {:ok, shared_config()} | :error) ::
          [child_spec()]
  def build_children_from_option(specs, env, :error) do
    build_children(specs, env, nil)
  end

  def build_children_from_option(specs, env, {:ok, shared_config}) do
    shared = resolve_shared_config(shared_config)
    materialize_specs(specs, env, shared, shared)
  end

  defp materialize_specs(specs, env, shared, inherited_config) do
    specs
    |> filter_specs_by_env(env)
    |> Enum.map(&materialize_spec(&1, shared, inherited_config))
  end

  defp env_filter(:all, _env), do: true

  defp env_filter(envs, env) do
    unless atom_list?(envs) do
      raise ArgumentError,
            "Invalid value for :envs in spec #{inspect(envs)}. It must be either :all or a proper list of atoms."
    end

    :all in envs or env in envs
  end

  defp atom_list?([]), do: true
  defp atom_list?([head | tail]) when is_atom(head), do: atom_list?(tail)
  defp atom_list?(_), do: false

  defp filter_specs_by_env(specs, env) do
    check_format(specs)
    |> Enum.filter(&env_filter(&1[:envs], env))
  end

  defp materialize_spec(spec, shared, inherited_config) do
    cond do
      Keyword.has_key?(spec, :spec) ->
        spec
        |> Keyword.fetch!(:spec)
        |> resolve_child_spec(shared)

      Keyword.has_key?(spec, :config) ->
        {Keyword.fetch!(spec, :module), resolve_child_config(Keyword.fetch!(spec, :config), shared)}

      true ->
        {Keyword.fetch!(spec, :module), inherited_config}
    end
  end

  defp resolve_shared_config(fun) when is_function(fun, 0),        do: fun.()
  defp resolve_shared_config(shared_config),                       do: shared_config

  defp resolve_child_spec(fun, shared) when is_function(fun, 1),   do: fun.(shared)
  defp resolve_child_spec(spec, _shared),                          do: spec

  defp resolve_child_config(fun, shared) when is_function(fun, 1), do: fun.(shared)
  defp resolve_child_config(config, _shared),                      do: config

  defp default_child_config(nil), do: []
  defp default_child_config(shared), do: shared

  defp check_format(specs) do
    Enum.each(specs, fn spec ->
      unless (Keyword.has_key?(spec, :module) or Keyword.has_key?(spec, :spec)) and Keyword.has_key?(spec, :envs) do
        raise ArgumentError, "Invalid child spec format for #{inspect(spec)}. Spec must include keys :module and :envs."
      end
    end)
    specs
  end
end
