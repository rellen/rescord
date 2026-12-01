defmodule Mix.Tasks.Rescord.DataAttributesTest do
  use ExUnit.Case, async: true

  alias Mix.Tasks.Rescord.DataAttributes

  @moduletag :tmp_dir

  defp write(root, path, text) do
    path = Path.join(root, path)
    File.mkdir_p!(Path.dirname(path))
    File.write!(path, text)
  end

  defp project(root, markup, css, script \\ "") do
    write(root, "lib/rescord_web/components/part_components.ex", markup)
    write(root, "assets/css/layers/components.css", css)
    write(root, "assets/js/part.ts", script)
    root
  end

  test "names an attribute with no value that only the stylesheet reads", %{tmp_dir: root} do
    project(
      root,
      """
      ~H\"\"\"
      <ul :if={@items != []} data-photos id="photos">
        <li
          id="one"
          data-tile
        >
          <span data-hidden />
        </li>
      </ul>
      \"\"\"
      """,
      "ul[data-photos] { gap: 1rem; }\n[data-tile] { margin: 0; }\n[data-hidden]{display:none}"
    )

    assert DataAttributes.markers(root) == [
             {"lib/rescord_web/components/part_components.ex", 2, "photos"},
             {"lib/rescord_web/components/part_components.ex", 5, "tile"},
             {"lib/rescord_web/components/part_components.ex", 7, "hidden"}
           ]
  end

  test "leaves an attribute with a value, one that a script reads, and one with no rule",
       %{tmp_dir: root} do
    project(
      root,
      """
      ~H\"\"\"
      <ul data-layout="cards" data-own={@own?}>
        <li data-composer data-copied data-unstyled>A data-photos word in a sentence</li>
      </ul>
      \"\"\"
      """,
      ~s([data-layout="cards"] {}\n[data-own] {}\n[data-composer] {}\n[data-copied] {}\n[data-photos] {}),
      ~s|form.hasAttribute("data-composer")\nbutton.dataset.copied|
    )

    assert DataAttributes.markers(root) == []
  end

  test "a prefix of another name is not a rule of it", %{tmp_dir: root} do
    project(root, "~H\"<ul data-chart>\"", "[data-charts] { gap: 0; }")

    assert DataAttributes.markers(root) == []
  end
end
