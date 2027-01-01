defmodule RescordWeb.CollectionComponents do
  @moduledoc """
  The parts of a `Cinder.collection` that are our own markup (ADR 0153).
  """
  use Phoenix.Component

  alias Phoenix.LiveView.JS

  @doc """
  The search and the filters of a collection, in the slot `:controls` of
  Cinder. Each collection has it.

  On a wide screen the search and the filters stand in one row. On a phone
  only the search shows, and the button "Filters" opens the rest. The
  button says how many filters are on, so that a closed part hides
  nothing. "Clear all" shows while a filter is on.

  The parts keep the `data-key` of Cinder, so `vendor.css` and
  `cinder_tables.ts` read them as those that Cinder draws itself.

  ## Examples

      <Cinder.collection id="tasks" query={@query}>
        <:controls :let={controls}><.filter_block controls={controls} /></:controls>
      </Cinder.collection>
  """
  attr :controls, :map, required: true, doc: "what the slot `:controls` gives"

  def filter_block(assigns) do
    ~H"""
    <div data-key="filter_inputs_class" role="group" aria-label={@controls.filters_label}>
      <Cinder.Controls.render_search
        search={@controls.search}
        theme={@controls.theme}
        target={@controls.target}
      />
      <%!-- LiveView keeps what `toggle_attribute` set when it patches, so
           the part stays open while a person chooses. --%>
      <button
        :if={@controls.filters != []}
        type="button"
        aria-expanded="false"
        aria-controls={"#{@controls.table_id}-more-filters"}
        phx-click={JS.toggle_attribute({"aria-expanded", "true", "false"})}
      >
        Filters <span :if={@controls.active_filter_count > 0}>({@controls.active_filter_count})</span>
      </button>
      <div :if={@controls.filters != []} id={"#{@controls.table_id}-more-filters"}>
        <Cinder.Controls.render_filter
          :for={{_name, filter} <- @controls.filters}
          filter={filter}
          theme={@controls.theme}
          target={@controls.target}
          filter_values={@controls.filter_values}
          raw_filter_params={@controls.raw_filter_params}
        />
      </div>
      <%!-- "Clear all". The group has the name "Filters", so
           the header says it no second time. --%>
      <Cinder.Controls.render_header
        :if={@controls.filters != []}
        table_id={@controls.table_id}
        filters_label=""
        active_filter_count={@controls.active_filter_count}
        target={@controls.target}
        theme={@controls.theme}
      />
    </div>
    """
  end
end
