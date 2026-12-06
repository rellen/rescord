defmodule RescordWeb.ShiftComponents do
  @moduledoc """
  The parts of the page of the shifts (ADR 0139 and ADR 0037): the list of
  the shifts of the roster, and the form of a shift.
  """

  use RescordWeb, :html

  alias RescordWeb.{RosterWords, TaskWords}

  @doc "The form of a new shift, in a part of the page that is closed at first."
  attr :form, :any, required: true
  attr :pattern, :any, required: true
  attr :weekdays, :any, required: true
  attr :problems, :any, required: true
  attr :refused_form?, :any, required: true

  def new_shift(assigns) do
    ~H"""
    <details id="new-shift" open={@refused_form?}>
      <summary data-shortcut="n" aria-keyshortcuts="n"><.icon name="plus" /> New shift</summary>
      <.shift_form
        button="Add the shift"
        form={@form}
        pattern={@pattern}
        weekdays={@weekdays}
        problems={@problems}
        refused_form?={@refused_form?}
      />
    </details>
    """
  end

  @doc "The form that changes a shift, on its own page."
  attr :editing, :any, required: true
  attr :form, :any, required: true
  attr :pattern, :any, required: true
  attr :weekdays, :any, required: true
  attr :problems, :any, required: true
  attr :refused_form?, :any, required: true
  attr :organisation, :any, required: true

  def edit_shift(assigns) do
    ~H"""
    <section aria-labelledby="edit-heading">
      <h2 id="edit-heading">Change the shift {@editing.name}</h2>
      <p>
        A person who signed up for a day that the shift no longer has is taken off that day.
        The days that passed stay as they were.
      </p>
      <.shift_form
        button="Save the shift"
        form={@form}
        pattern={@pattern}
        weekdays={@weekdays}
        problems={@problems}
        refused_form?={@refused_form?}
        cancel={~p"/o/#{@organisation.short_name}/roster/shifts"}
      />
    </section>
    """
  end

  @doc "The shifts, each with when it is, how many it needs, and its actions."
  attr :shifts, :any, required: true
  attr :today, :any, required: true
  attr :organisation, :any, required: true
  attr :can_start?, :boolean, default: false
  attr :can_revise?, :any, required: true
  attr :can_remove?, :any, required: true

  def shifts_table(assigns) do
    ~H"""
    <section aria-labelledby="shifts-heading">
      <h2 id="shifts-heading">The shifts</h2>
      <p :if={@shifts == []}>
        No shift yet. A shift is a time at which volunteers come, such as the morning feed on
        each day.{if @can_start?, do: " Add one with New shift above."}
      </p>
      <p>
        <.link navigate={~p"/o/#{@organisation.short_name}/insights/hours"}>When the care is done</.link>
        shows which hours of the week are busy and which slip, to help you plan the shifts.
      </p>
      <div :if={@shifts != []} data-scroll>
        <table>
          <thead>
            <tr>
              <th scope="col">Shift</th>
              <th scope="col">When</th>
              <th scope="col">Time</th>
              <th scope="col">People</th>
              <th scope="col">State</th>
              <th :if={@can_revise? or @can_remove?} scope="col">Actions</th>
            </tr>
          </thead>
          <tbody>
            <tr :for={shift <- @shifts} id={"shift-#{shift.id}"}>
              <td>
                {shift.name}
                <small :if={shift.location}>{shift.location}</small>
                <small :if={shift.note}>{shift.note}</small>
              </td>
              <td data-label="When">
                {TaskWords.pattern(shift)}
                <small>{TaskWords.span(shift)}</small>
              </td>
              <td data-label="Time">{RosterWords.times(shift)}</td>
              <td data-label="People">{RosterWords.needed(shift.needed)}</td>
              <td>
                <.state kind={state_kind(shift, @today)}>{state_words(shift, @today)}</.state>
              </td>
              <td :if={@can_revise? or @can_remove?}>
                <.link
                  :if={@can_revise?}
                  navigate={~p"/o/#{@organisation.short_name}/roster/shifts/#{shift.id}/edit"}
                  aria-label={"Change the shift #{shift.name}"}
                >Change</.link>
                <.confirm
                  :if={@can_remove?}
                  id={"remove-details-#{shift.id}"}
                  summary="Remove"
                  label={"Remove the shift #{shift.name}"}
                >
                  <form id={"remove-#{shift.id}"} phx-submit="remove">
                    <input type="hidden" name="shift_id" value={shift.id} />
                    <p>
                      The shift goes off the roster, with each sign-up for a day that has not
                      started. The days that passed stay in its history.
                    </p>
                    <.button type="submit" variant="danger">Remove the shift {shift.name}</.button>
                  </form>
                </.confirm>
              </td>
            </tr>
          </tbody>
        </table>
      </div>
    </section>
    """
  end

  attr :form, :any, required: true
  attr :button, :string, required: true
  attr :pattern, :string, required: true
  attr :weekdays, :list, required: true
  attr :problems, :list, required: true
  attr :refused_form?, :boolean, required: true
  attr :cancel, :string, default: nil

  # The form of a shift: a new one, or one that a person changes.
  defp shift_form(assigns) do
    ~H"""
    <.form for={@form} id="shift" phx-change="shape" phx-submit="save">
      <.problems :if={@refused_form?} list={@problems} />
      <.input
        field={@form[:name]}
        type="text"
        label="Name"
        maxlength="120"
        hint="What the volunteers call it, such as Morning feed."
        required
      />
      <.input
        field={@form[:location]}
        type="text"
        label="Location"
        maxlength="120"
        hint="Where the people of the shift go, in a few words, such as The kennels. Leave it empty when the shift is all over the organisation."
      />
      <.input
        field={@form[:pattern]}
        type="select"
        label="How it repeats"
        options={TaskWords.pattern_options()}
        hint="The days on which the shift runs. A routine repeats in the same ways."
      />
      <fieldset :if={@pattern == "weekly"} id="shift-weekdays">
        <legend>Days of the week</legend>
        <label :for={{name, number} <- TaskWords.weekdays()}>
          <input
            type="checkbox"
            name="shift[weekdays][]"
            value={number}
            checked={to_string(number) in @weekdays}
          />
          {name}
        </label>
      </fieldset>
      <.input
        :if={@pattern in ["interval", "monthly"]}
        field={@form[:every]}
        type="number"
        label={if @pattern == "interval", do: "Every how many days", else: "Every how many months"}
        min="1"
        max={if @pattern == "interval", do: "366", else: "36"}
        hint="The days count from the first day of the shift."
        required
      />
      <.input
        field={@form[:start_time]}
        type="time"
        label="Starts at"
        hint="The time of the organisation."
        required
      />
      <.input
        field={@form[:end_time]}
        type="time"
        label="Ends at"
        hint="A time before the start time is on the next day, as for a shift through the night."
        required
      />
      <.input
        field={@form[:needed]}
        type="number"
        label="People needed"
        min="1"
        max="20"
        hint="From 1 to 20. More people can sign up, and the first page says when a shift has fewer."
        required
      />
      <.input
        field={@form[:starts_on]}
        type="date"
        label="First day"
        hint="The first day on which the shift runs."
        required
      />
      <.input
        field={@form[:ends_on]}
        type="date"
        label="Last day, if there is one"
        hint="Leave it empty for a shift that goes on."
      />
      <.input
        field={@form[:note]}
        type="text"
        label="Note"
        maxlength="1000"
        hint="What a volunteer needs to know, such as where the key is."
      />
      <footer>
        <.button type="submit">{@button}</.button>
        <.button :if={@cancel} navigate={@cancel}>Cancel</.button>
      </footer>
    </.form>
    """
  end

  @doc "Whether the last day of a shift is before `today`."
  def ended?(%{ends_on: %Date{} = ends_on}, today), do: Date.before?(ends_on, today)
  def ended?(_shift, _today), do: false

  defp state_words(shift, today) do
    cond do
      ended?(shift, today) -> "Finished"
      Date.after?(shift.starts_on, today) -> "Not started"
      true -> "Runs"
    end
  end

  defp state_kind(shift, today) do
    cond do
      ended?(shift, today) -> "none"
      Date.after?(shift.starts_on, today) -> "info"
      true -> "ok"
    end
  end
end
