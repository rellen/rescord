defmodule Rescord.Ruby.Help do
  @moduledoc """
  The help texts of Rescord (ADR 0069, job 10): one short text for each
  topic, which the tool `rescord_help` of Ruby reads to answer "how do I
  record a count of stock?" and "who can correct an entry?".

  Each text is a file of `priv/help`, named by its topic, in this form:

      # Stock of the items
      page: inventory
      powers: stock

      The words of the help: how to reach the page, the steps, and the
      powers that the steps need, in the words of the page of the roles.

  `page` is the path of the page after `/o/<organisation>/`, with no id.
  `powers` are the keys of the powers that the steps need, or `none`.
  The texts are part of the code: they compile into this module, and a
  new file or a change to one compiles it again. `Rescord.Ruby.HelpTest`
  holds each page to a route and each power to a power of Rescord.

  A help text says what the pages do now. A change to a page changes its
  text in the same commit.
  """

  @typedoc "One help text."
  @type text :: %{
          topic: String.t(),
          title: String.t(),
          page: String.t(),
          powers: [atom],
          words: String.t()
        }

  @dir Path.expand("../../../priv/help", __DIR__)
  @files @dir |> Path.join("*.md") |> Path.wildcard() |> Enum.sort()

  for file <- @files, do: @external_resource(file)

  @texts (for file <- @files, into: %{} do
            topic = Path.basename(file, ".md")

            # The ends of the lines of any editor, and no mark of the byte order.
            content =
              file
              |> File.read!()
              |> String.replace_prefix("\uFEFF", "")
              |> String.replace("\r\n", "\n")

            case String.split(content, "\n", parts: 5) do
              ["# " <> title, "page: " <> page, "powers: " <> powers, "", words] ->
                powers =
                  case String.trim(powers) do
                    "none" ->
                      []

                    keys ->
                      keys |> String.split(",") |> Enum.map(&String.to_atom(String.trim(&1)))
                  end

                {topic,
                 %{
                   topic: topic,
                   title: String.trim(title),
                   page: String.trim(page),
                   powers: powers,
                   words: String.trim(words)
                 }}

              _other ->
                raise CompileError,
                  description:
                    "#{file}: a help text starts with \"# title\", \"page: \" and " <>
                      "\"powers: \" lines, then an empty line"
            end
          end)

  @topics @texts |> Map.keys() |> Enum.sort()

  # A file of help that comes or goes compiles this module again.
  @doc false
  def __mix_recompile__?,
    do: @dir |> Path.join("*.md") |> Path.wildcard() |> Enum.sort() != @files

  @doc "The topics, in the order of their names."
  @spec topics() :: [String.t()]
  def topics, do: @topics

  @doc "The help text of a topic, or `:error`. It makes no atom."
  @spec text(term) :: {:ok, text} | :error
  def text(topic) when is_binary(topic), do: Map.fetch(@texts, topic)
  def text(_other), do: :error

  @doc "Each help text, in the order of the topics."
  @spec texts() :: [text]
  def texts, do: Enum.map(@topics, &Map.fetch!(@texts, &1))

  @doc """
  The path of the page of a topic after `/o/<organisation>/`, or `nil`.
  The page of Ruby links the reference `page:<topic>` with it.
  """
  @spec page(term) :: String.t() | nil
  def page(topic) do
    case text(topic) do
      {:ok, %{page: page}} -> page
      :error -> nil
    end
  end
end
