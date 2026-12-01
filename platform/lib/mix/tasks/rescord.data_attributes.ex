defmodule Mix.Tasks.Rescord.DataAttributes do
  @shortdoc "Finds a data- attribute that only names a part for the stylesheet"

  @moduledoc """
  Finds a `data-` attribute with no value that only the stylesheet reads
  (ADR 0145). Such an attribute names a part, as a class does, and the
  stylesheet is classless (ADR 0004).

      mix rescord.data_attributes

  It reads the markup of `lib/rescord_web` and finds each attribute with no
  value: `<ul data-photos>`, or `data-photos` on a line of its own in a
  tag. It names one when a rule of `assets/css` selects it and no script of
  `assets/js` reads it, and then exits with the status 1. `mix check.push`
  runs it, so the hook pre-push does too (ADR 0144).

  Select such a part by its elements and its structure, or by ARIA and the
  state of HTML. Where no structure is safe, give it a `data-` attribute
  with a value, such as `data-layout="cards"`. An attribute with a value,
  one that a script reads, and one that a dependency writes are not its
  business.
  """

  use Mix.Task

  use Boundary, top_level?: true

  @markup ["lib/rescord_web/**/*.ex", "lib/rescord_web/**/*.heex"]
  @styles ["assets/css/**/*.css"]
  @scripts ["assets/js/**/*.ts", "assets/js/**/*.js"]

  @impl Mix.Task
  def run(_args) do
    case markers(File.cwd!()) do
      [] ->
        :ok

      found ->
        Mix.shell().error(message(found))
        exit({:shutdown, 1})
    end
  end

  @doc """
  The attributes with no value that only the stylesheet reads, in the
  project at `root`, as `{path, line, name}`.
  """
  def markers(root) do
    styles = read(root, @styles)
    scripts = read(root, @scripts)

    for {path, line, name} <- bare(root),
        styled?(styles, name),
        not scripted?(scripts, name),
        do: {path, line, name}
  end

  # The start of each tag: `<` and a name, as `<ul` or `<.link`.
  @tag ~r/<[a-zA-Z.][\w.:-]*/

  # An attribute with no value: what follows its name is a space, the end of
  # the tag or the end of the text, never `=`.
  @bare ~r/\sdata-([a-z][a-z0-9-]*)(?=[\s>\/]|$)/

  defp bare(root) do
    for path <- files(root, @markup),
        text = File.read!(path),
        {start, tag} <- tags(text),
        [{at, _}, {name_at, length}] <- Regex.scan(@bare, tag, return: :index) do
      line = text |> binary_part(0, start + at) |> String.split("\n") |> length()
      {Path.relative_to(path, root), line, binary_part(tag, name_at, length)}
    end
  end

  # Each tag of the text, from its `<` to its `>`, with where it starts. A
  # `>` inside an expression (`{@count > 0}`) or a quoted value does not end
  # the tag.
  defp tags(text) do
    for [{start, _}] <- Regex.scan(@tag, text, return: :index),
        tag = tag_at(text, start),
        tag != nil,
        do: {start, tag}
  end

  defp tag_at(text, start) do
    rest = binary_part(text, start, byte_size(text) - start)

    case close(rest, 0, 0, false) do
      nil -> nil
      stop -> binary_part(rest, 0, stop + 1)
    end
  end

  defp close(<<>>, _at, _depth, _quoted), do: nil

  defp close(<<"\"", rest::binary>>, at, depth, quoted),
    do: close(rest, at + 1, depth, not quoted)

  defp close(<<_, rest::binary>>, at, depth, true), do: close(rest, at + 1, depth, true)
  defp close(<<">", _::binary>>, at, 0, false), do: at
  defp close(<<"{", rest::binary>>, at, depth, false), do: close(rest, at + 1, depth + 1, false)

  defp close(<<"}", rest::binary>>, at, depth, false) when depth > 0,
    do: close(rest, at + 1, depth - 1, false)

  defp close(<<_, rest::binary>>, at, depth, false), do: close(rest, at + 1, depth, false)

  defp styled?(styles, name),
    do: Regex.match?(~r/\[data-#{name}(?=[\]=~|^$*\s])/, styles)

  defp scripted?(scripts, name) do
    camel =
      name
      |> String.split("-")
      |> then(fn [h | t] -> h <> Enum.map_join(t, &String.capitalize/1) end)

    Regex.match?(~r/data-#{name}(?![a-z0-9-])/, scripts) or
      Regex.match?(~r/dataset\.#{camel}\b/, scripts)
  end

  defp read(root, globs), do: root |> files(globs) |> Enum.map_join("\n", &File.read!/1)

  defp files(root, globs), do: Enum.flat_map(globs, &Path.wildcard(Path.join(root, &1)))

  defp message(found) do
    lines =
      Enum.map_join(found, "\n", fn {path, line, name} -> "  #{path}:#{line}  data-#{name}" end)

    """
    These data- attributes have no value and only the stylesheet reads them,
    so they name a part as a class does (ADR 0145):

    #{lines}

    Select the part by its elements and structure, or by ARIA and the state
    of HTML. Where no structure is safe, give it a value, such as
    data-layout="cards".
    """
  end
end
