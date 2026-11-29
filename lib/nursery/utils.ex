defmodule Nursery.Utils do
  @moduledoc """
  The `Nursery.Utils` module provides utility functions for filtering
  child process specifications based on the environment.
  """

  @doc """
  Filters the list of child process specifications based on the provided environment.

  The `envs` field accepts `:all` or a proper list of atoms. A child is included if
  the selector is `:all` or the list contains the current environment or `:all` at
  any position. An empty list excludes the child. Missing config defaults to `[]`.

  ## Parameters:
    - `specs`: A list of child process specifications. Each specification is a keyword list
      where `:envs` specifies the environments in which the child process should be included.
    - `env`: The current environment (atom), which is used to filter the child processes.

  ## Returns:
    - A filtered list of child process specifications, with the module and configuration.

  ## Raises:
    - `ArgumentError`: If a child selector is an unsupported standalone value, an improper
      list, or contains a non-atom member. The entire list must be valid even if an earlier
      member matches.
  """
  @spec filter_by_env([[module: module(), config: any(), envs: :all | [atom()]]], atom()) :: [{module(), any()}]
  def filter_by_env(specs, env) do
    materialize_specs(specs, env, nil, [])
  end

  @doc """
  Builds child specs for the given environment.

  Shared config is resolved once and then provided to child `config` and `spec`
  callbacks when they are declared as unary functions.
  A resolved value of `nil` gives inheriting children `[]`.

  Child `envs` selectors follow the same rules as `filter_by_env/2`. Malformed
  selectors raise `ArgumentError` even if an earlier list member matches.
  """
  @spec build_children(list(keyword()), atom(), any()) :: [Supervisor.child_spec() | {module(), any()}]
  def build_children(specs, env, shared_config) do
    shared = resolve_shared_config(shared_config)
    materialize_specs(specs, env, shared, default_child_config(shared))
  end

  @doc false
  @spec build_children_from_option(list(keyword()), atom(), {:ok, any()} | :error) ::
          [Supervisor.child_spec() | {module(), any()}]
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
