defmodule Rescord.LogRulesTest do
  @moduledoc """
  Reads the code of `lib/`, and fails for a call of `Logger` whose arguments
  use `inspect` or a function of `Exception` (ADR 0077). `inspect` of an
  error and the message of an Ash error hold the values of a record. A
  value goes into a line through `Rescord.Log.reason/1` or
  `Shoddy.Terms.shape/2`.
  """

  use ExUnit.Case, async: true

  @levels [:debug, :info, :notice, :warning, :error, :critical, :alert, :emergency, :log]

  defp logger_calls(ast) do
    {_ast, calls} =
      Macro.prewalk(ast, [], fn
        {{:., _, [{:__aliases__, _, [:Logger]}, level]}, meta, arguments} = node, calls
        when level in @levels ->
          {node, [{meta[:line], arguments} | calls]}

        node, calls ->
          {node, calls}
      end)

    calls
  end

  defp unsafe?(arguments) do
    {_ast, found?} =
      Macro.prewalk(arguments, false, fn
        {:inspect, _, list} = node, _found? when is_list(list) -> {node, true}
        {{:., _, [{:__aliases__, _, [:Exception]}, _]}, _, _} = node, _found? -> {node, true}
        {{:., _, [{:__aliases__, _, [:Kernel]}, :inspect]}, _, _} = node, _found? -> {node, true}
        node, found? -> {node, found?}
      end)

    found?
  end

  defp faults(source) do
    for {line, arguments} <- source |> Code.string_to_quoted!() |> logger_calls(),
        unsafe?(arguments),
        do: line
  end

  test "the rule finds inspect and Exception in a call of Logger" do
    source = ~S"""
    defmodule Sample do
      require Logger

      def a(error), do: Logger.error("failed: #{inspect(error)}")
      def b(error), do: Logger.warning("failed: " <> Exception.message(error))
      def c(error), do: Logger.info(fn -> Exception.format(:error, error) end)
      def d(error), do: Logger.error("failed: #{Rescord.Log.reason(error)}")
      def e(error), do: inspect(error)
    end
    """

    assert Enum.sort(faults(source)) == [4, 5, 6]
  end

  test "no call of Logger in lib/ uses inspect or Exception" do
    files = Path.wildcard("lib/**/*.ex")
    assert length(files) > 100

    found = for file <- files, line <- faults(File.read!(file)), do: "#{file}:#{line}"

    assert found == [],
           "A line of the log holds no message of an error and no inspected value. " <>
             "Use Rescord.Log.reason/1 or Shoddy.Terms.shape/2 in:\n" <> Enum.join(found, "\n")
  end

  # The levels that a fault has: only `Rescord.Log.failure/4` writes them
  # (ADR 0125).
  @fault_levels [:warning, :error, :critical, :alert, :emergency, :log]

  defp direct_faults(source) do
    {_ast, lines} =
      source
      |> Code.string_to_quoted!()
      |> Macro.prewalk([], fn
        {{:., _, [{:__aliases__, _, [:Logger]}, level]}, meta, _arguments} = node, lines
        when level in @fault_levels ->
          {node, [meta[:line] | lines]}

        node, lines ->
          {node, lines}
      end)

    lines
  end

  defp raises_with_inspect(source) do
    {_ast, lines} =
      source
      |> Code.string_to_quoted!()
      |> Macro.prewalk([], fn
        # An ArgumentError names a bad argument of the code itself, such as a
        # key of the store or the name of a table, never a value of a person.
        # A CompileError stops the build, and no server writes it.
        {raise, _meta, [{:__aliases__, _, [error]} | _]} = node, lines
        when raise in [:raise, :reraise] and error in [:ArgumentError, :CompileError] ->
          {node, lines}

        {raise, _meta, [{:__aliases__, _, [:ArgumentError]} | _]} = node, lines
        when raise in [:raise, :reraise] ->
          {node, lines}

        {raise, meta, arguments} = node, lines
        when raise in [:raise, :reraise] and is_list(arguments) ->
          if unsafe?(arguments), do: {node, [meta[:line] | lines]}, else: {node, lines}

        node, lines ->
          {node, lines}
      end)

    lines
  end

  test "the rule finds a warning or an error that is not a failure, and a raise with inspect" do
    source = ~S"""
    defmodule Sample do
      require Logger

      def a(error), do: Logger.warning("failed: #{Rescord.Log.reason(error)}")
      def b(error), do: Rescord.Log.failure(:warning, "failed", error)
      def c, do: Logger.info("done")
      def d(error), do: raise("failed: #{inspect(error)}")
      def e(error), do: raise("failed: #{Rescord.Log.reason(error)}")
    end
    """

    assert direct_faults(source) == [4]
    assert raises_with_inspect(source) == [7]
  end

  test "each warning and error of lib/ goes through Rescord.Log.failure/4" do
    files = Path.wildcard("lib/**/*.ex") -- ["lib/rescord/log.ex"]
    found = for file <- files, line <- direct_faults(File.read!(file)), do: "#{file}:#{line}"

    assert found == [],
           "A warning or an error of Rescord is a fault: write it with " <>
             "Rescord.Log.failure/4, so each reporter of faults gets it, in:\n" <>
             Enum.join(found, "\n")
  end

  test "no raise in lib/ puts an inspected value in its message" do
    found =
      for file <- Path.wildcard("lib/**/*.ex"),
          line <- raises_with_inspect(File.read!(file)),
          do: "#{file}:#{line}"

    assert found == [],
           "A crash report holds the message of the exception. Use " <>
             "Rescord.Log.reason/1 for the value in:\n" <> Enum.join(found, "\n")
  end
end
