defmodule RescordWeb.NotificationComponents do
  @moduledoc """
  The parts of the page of notifications that are not of a device: the
  morning list (issue 46, ADR 0143).
  """

  use RescordWeb, :html

  alias RescordWeb.CommentWords

  @doc """
  The morning list of the person: what it is, when it comes and on which
  channels, the form that turns it on or changes it, and a stop.
  """
  attr :morning, :any, required: true, doc: "the preference of the morning list, or nil"
  attr :channels, :list, required: true, doc: "the channels that the server offers"
  attr :organisation, :any, required: true

  def morning_list(assigns) do
    assigns =
      assign(assigns,
        hour: if(assigns.morning, do: assigns.morning.hour, else: 7),
        chosen: if(assigns.morning, do: assigns.morning.channels, else: assigns.channels)
      )

    ~H"""
    <section aria-labelledby="morning-heading">
      <h2 id="morning-heading">The morning list</h2>
      <p>
        One notification at the hour that you choose, when something on the first page of {@organisation.name} needs you. On a day when nothing does, nothing comes. It is off
        until you turn it on.
      </p>
      <p :if={@morning} id="morning-now">
        Your morning list comes at {CommentWords.hour(@morning.hour)}{CommentWords.channels(
          @morning.channels
        )}.
      </p>
      <form id="morning-form" phx-submit="save-morning">
        <.input
          id="morning-hour"
          name="morning[hour]"
          value={Integer.to_string(@hour)}
          type="select"
          label="At"
          options={for hour <- 0..23, do: {CommentWords.hour(hour), Integer.to_string(hour)}}
          hint="In the time zone of the organisation."
        />
        <fieldset :if={@channels != []} id="morning-channels">
          <legend>Also on</legend>
          <input type="hidden" name="morning[channels][]" value="" />
          <label :for={channel <- @channels}>
            <input
              type="checkbox"
              name="morning[channels][]"
              value={channel}
              checked={channel in @chosen}
            />
            {CommentWords.channel(channel)}
          </label>
        </fieldset>
        <footer>
          <button type="submit">
            {if @morning, do: "Save the morning list", else: "Turn the morning list on"}
          </button>
        </footer>
      </form>
      <.confirm
        :if={@morning}
        id="stop-morning-details"
        summary="Stop"
        label="Stop the morning list"
        icon="no-symbol"
      >
        <form id="stop-morning" phx-submit="stop-morning">
          <p>No morning list comes from tomorrow. You can turn it on again here.</p>
          <.button type="submit" variant="danger">Stop the morning list</.button>
        </form>
      </.confirm>
    </section>
    """
  end
end
