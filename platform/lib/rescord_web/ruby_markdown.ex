defmodule RescordWeb.RubyMarkdown do
  @moduledoc """
  The words of Ruby as safe HTML, in blocks (ADR 0069).

  A reply is Markdown that a model wrote, and a record that the model read
  can hold text that tries to steer it. So the HTML that this module gives
  holds what the words say, and nothing that makes the browser act:

    * **no image**: an image makes the browser fetch its address, and an
      address can carry data out. An image becomes its words;
    * **no link**: a link becomes its words. Only a reference to a
      record that a tool returned in the conversation is to become a link
      to its page (ADR 0069), or a reference `page:<topic>` of the help
      that a tool returned, to the fixed page of that topic;
    * **no raw HTML**: a tag is text that the page shows, escaped.
    * **no class**: a block of code names its language in `lang`, as the
      markup of Rescord has no class (ADR 0004).

  A heading of Ruby is below the `h2` of its message: the first is an
  `h3`, and none is more than one level deeper than the heading before it,
  so the headings of a page keep their order and skip no level. A table has a
  `data-label` on each cell with the words of its column, so it is a list
  of cards on a phone, as each table of Rescord is (ADR 0061).

  Each block of the text (a paragraph, a list, a table, a heading) is one
  string of HTML, so a page draws each block with a key, and LiveView sends
  only the block that changed while the words arrive. Markdown that is
  still open at the end, such as `**bold` with no end, is closed.
  """

  # The kinds of record that a link of Ruby can go to, and their pages.
  @pages %{
    "resident" => "residents",
    "group" => "groups",
    "item" => "inventory",
    "location" => "housing"
  }

  @options [
    extension: [table: true, strikethrough: true],
    auto_close: [links: :text, images: :text],
    render: [github_pre_lang: true]
  ]

  @doc """
  The blocks of a text, each as safe HTML. A text that is no Markdown gives
  its words.

  A link whose address is a reference of `known` becomes a link to the
  page of that record in `organisation`: the references that a tool
  returned in this conversation, as `Rescord.Ruby.Steps.refs/1` gives
  them. Each other link is its words.
  """
  @spec blocks(String.t() | nil, keyword) :: [String.t()]
  def blocks(text, opts \\ [])

  def blocks(text, opts) when is_binary(text) and text != "" do
    case document(text, opts) do
      {:ok, document} ->
        document
        |> Map.fetch!(:nodes)
        |> Enum.map(&block_html/1)
        |> Enum.reject(&(&1 == ""))

      {:error, _error} ->
        [paragraph(text)]
    end
  end

  def blocks(_none, _opts), do: []

  @doc """
  The paths of the records that the links of a text go to, with the
  options of `blocks/2`: what the page shows of the text, and no more.
  """
  @spec paths(String.t() | nil, keyword) :: MapSet.t(String.t())
  def paths(text, opts) when is_binary(text) and text != "" do
    case document(text, opts) do
      {:ok, document} -> for %MDEx.Link{url: url} <- document, into: MapSet.new(), do: url
      {:error, _error} -> MapSet.new()
    end
  end

  def paths(_none, _opts), do: MapSet.new()

  defp document(text, opts) do
    links = links(opts[:organisation], opts[:known])

    with {:ok, document} <- MDEx.parse_document(text, @options) do
      safe = MDEx.Document.update_nodes(document, &rewrite?/1, &rewrite(&1, links))
      {:ok, outline(safe)}
    end
  end

  # The level of each heading, below the `h2` of the message. A model can
  # start at `##`, or go from `#` to `###`: only the order of the levels
  # counts. `above` holds the levels of the headings that the next one is
  # below.
  defp outline(document) do
    {document, _above} =
      MDEx.traverse_and_update(document, [], fn
        %MDEx.Heading{level: level} = heading, above ->
          above = [level | Enum.drop_while(above, &(&1 >= level))]
          {%{heading | level: min(length(above) + 2, 6)}, above}

        node, above ->
          {node, above}
      end)

    document
  end

  @doc "The whole text as one string of safe HTML, with the options of `blocks/2`."
  @spec html(String.t() | nil, keyword) :: String.t()
  def html(text, opts \\ []), do: text |> blocks(opts) |> Enum.join("\n")

  @doc """
  The path of the page of a record, from its reference, or `nil` for a
  kind of record that has no page of its own to link to. The reference
  `page:<topic>` of the help goes to the page of that topic.
  """
  @spec path(String.t(), map) :: String.t() | nil
  def path("page:" <> topic, %{short_name: short_name}) do
    # A page of the help (`rescord_help`): a fixed path, and no id.
    case Rescord.Ruby.help_page(topic) do
      nil -> nil
      page -> "/o/" <> URI.encode(short_name, &URI.char_unreserved?/1) <> "/" <> page
    end
  end

  def path(ref, %{short_name: short_name}) when is_binary(ref) do
    with [kind, id] <- String.split(ref, ":", parts: 2),
         {:ok, id} <- Ecto.UUID.cast(id),
         {:ok, page} <- Map.fetch(@pages, kind) do
      "/o/" <> URI.encode(short_name, &URI.char_unreserved?/1) <> "/" <> page <> "/" <> id
    else
      _no_page -> nil
    end
  end

  def path(_ref, _organisation), do: nil

  # A known reference and its path, as a function of the address of a link.
  defp links(%{short_name: _} = organisation, known) when not is_nil(known) do
    known = MapSet.new(known)
    fn url -> if MapSet.member?(known, url), do: path(url, organisation) end
  end

  defp links(_organisation, _known), do: fn _url -> nil end

  # What the text must not hold as it is: a link, an image and HTML become
  # words.
  defp rewrite?(%MDEx.Link{}), do: true
  defp rewrite?(%MDEx.Image{}), do: true
  defp rewrite?(%MDEx.HtmlInline{}), do: true
  defp rewrite?(%MDEx.HtmlBlock{}), do: true
  defp rewrite?(_node), do: false

  defp rewrite(%MDEx.Link{url: url, nodes: nodes} = link, links) do
    case links.(url) do
      path when is_binary(path) ->
        %{link | url: path, title: "", nodes: [%MDEx.Text{literal: words(nodes)}]}

      nil ->
        %MDEx.Text{literal: words(nodes)}
    end
  end

  defp rewrite(node, _links), do: rewrite(node)

  defp rewrite(%MDEx.HtmlBlock{literal: literal}),
    do: %MDEx.Paragraph{nodes: [%MDEx.Text{literal: String.trim_trailing(literal)}]}

  defp rewrite(%MDEx.HtmlInline{literal: literal}), do: %MDEx.Text{literal: literal}
  defp rewrite(%{nodes: nodes}), do: %MDEx.Text{literal: words(nodes)}

  # The plain words of the nodes inside a link or an image.
  defp words(nodes) when is_list(nodes), do: Enum.map_join(nodes, &words/1)
  defp words(%{literal: literal}) when is_binary(literal), do: literal
  defp words(%{nodes: nodes}), do: words(nodes)
  defp words(_node), do: ""

  # A table is drawn here, so that each cell of the body names its column
  # in `data-label`, which the stylesheet shows on a phone.
  defp block_html(%MDEx.Table{nodes: [%MDEx.TableRow{nodes: head} | rows]}) do
    labels = Enum.map(head, &escape(words(&1.nodes)))

    header = Enum.map_join(head, &"<th scope=\"col\">#{inline(&1.nodes)}</th>")

    body =
      Enum.map_join(rows, fn %MDEx.TableRow{nodes: cells} ->
        row =
          cells
          |> Enum.with_index()
          |> Enum.map_join(fn
            {cell, 0} ->
              "<td>#{inline(cell.nodes)}</td>"

            {cell, index} ->
              ~s(<td data-label="#{Enum.at(labels, index, "")}">#{inline(cell.nodes)}</td>)
          end)

        "<tr>" <> row <> "</tr>"
      end)

    "<table><thead><tr>" <> header <> "</tr></thead><tbody>" <> body <> "</tbody></table>"
  end

  defp block_html(node) do
    %MDEx.Document{nodes: [node]}
    |> MDEx.to_html!(@options)
    |> String.trim()
  end

  # The inline nodes of a cell as safe HTML, with no paragraph around them.
  defp inline(nodes) do
    %MDEx.Paragraph{nodes: nodes}
    |> block_html()
    |> String.replace_prefix("<p>", "")
    |> String.replace_suffix("</p>", "")
  end

  defp escape(text), do: text |> Phoenix.HTML.html_escape() |> Phoenix.HTML.safe_to_string()

  defp paragraph(text), do: "<p>" <> escape(text) <> "</p>"
end
