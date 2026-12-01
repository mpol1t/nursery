# Run from the repository root with dev dependencies installed.
#   export MIX_BUILD_PATH="$PWD/_build/child_spec_consumer"
#   mix compile
#   elixirc -pa "$MIX_BUILD_PATH/lib/nursery/ebin" -o "$MIX_BUILD_PATH/lib/nursery/ebin" \
#     test/fixtures/child_spec_consumer.ex
#   mix dialyzer --no-compile
defmodule Nursery.ChildSpecConsumer do
  @moduledoc false

  alias Nursery.Utils

  def filter do
    [{Agent, _init}, %{id: :worker, start: {Agent, :start_link, _args}}, Task.Supervisor] =
      Utils.filter_by_env(declarations(), :test)
  end

  def build do
    [{Agent, _init}, %{id: :worker, start: {Agent, :start_link, _args}}, Task.Supervisor] =
      Utils.build_children(declarations(), :test, nil)
  end

  defp declarations do
    [
      [module: Agent, config: fn -> :tuple end, envs: :all],
      [spec: %{id: :worker, start: {Agent, :start_link, [:erlang, :node, []]}}, envs: [:test]],
      [spec: Task.Supervisor, envs: :all]
    ]
  end
end
