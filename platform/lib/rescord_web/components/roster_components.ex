defmodule RescordWeb.RosterComponents do
  @moduledoc """
  The parts of the page of the roster (ADR 0139 and ADR 0037): the days of
  one week, each a section, and each occurrence of a shift a card with its
  time, how many are on, the people, and what the person can do.
  """

  use RescordWeb, :html

  alias RescordWeb.{RosterWords, TaskWords}

  # How many weeks a person signs up for at once, with the words of each.
  @weeks [
    {"This day only", 1},
    {"Each week for 4 weeks", 4},
    {"Each week for 8 weeks", 8},
    {"Each week for 12 weeks", 12}
  ]

  @doc "The numbers of weeks that a form offers."
  def weeks, do: Enum.map(@weeks, &elem(&1, 1))

  @doc """
  The line of the first page for a person who is on a shift now, or whose
  shift starts within the hour (ADR 0139): it leads to the tasks of the
  shift, "My shift" in the filter Who.
  """
  attr :shift, :map, required: true, doc: "the occurrence of `Rescord.Rosters.current/3`"
  attr :organisation, :map, required: true

  def on_shift(assigns) do
    ~H"""
    <p id="on-shift">
      <.link navigate={~p"/o/#{@organisation.short_name}/tasks?#{[who: "shift"]}"}>
        <.icon name={RescordWeb.Icons.section(:roster)} />
        You are on {@shift.shift.name}, {RosterWords.times(@shift.shift)}
      </.link>
    </p>
    """
  end

  @doc "The days of the week, each with its occurrences."
  attr :days, :list, required: true, doc: "each date of the week with its occurrences"
  attr :user, :map, required: true
  attr :people, :map, required: true, doc: "the labels of `Rescord.Accounts.labels/1`"
  attr :members, :list, required: true, doc: "each member as `{email, user id}`"
  attr :now, :any, required: true
  attr :can_sign_up?, :boolean, required: true
  attr :can_leave?, :boolean, required: true
  attr :can_put_on?, :boolean, required: true
  attr :can_take_off?, :boolean, required: true

  def week(assigns) do
    ~H"""
    <section
      :for={{date, occurrences} <- @days}
      id={"day-#{date}"}
      aria-labelledby={"day-#{date}-heading"}
      data-layout="cards"
    >
      <h2 id={"day-#{date}-heading"}>{TaskWords.day(date)}</h2>
      <p :if={occurrences == []}>No shift on this day.</p>
      <.occurrence
        :for={occurrence <- occurrences}
        :key={"#{occurrence.shift.id}-#{occurrence.day}"}
        occurrence={occurrence}
        user={@user}
        people={@people}
        members={@members}
        now={@now}
        can_sign_up?={@can_sign_up?}
        can_leave?={@can_leave?}
        can_put_on?={@can_put_on?}
        can_take_off?={@can_take_off?}
      />
    </section>
    """
  end

  attr :occurrence, :map, required: true
  attr :user, :map, required: true
  attr :people, :map, required: true
  attr :members, :list, required: true
  attr :now, :any, required: true
  attr :can_sign_up?, :boolean, required: true
  attr :can_leave?, :boolean, required: true
  attr :can_put_on?, :boolean, required: true
  attr :can_take_off?, :boolean, required: true

  # One occurrence of a shift, as a card.
  defp occurrence(assigns) do
    occurrence = assigns.occurrence
    id = "occurrence-#{occurrence.shift.id}-#{occurrence.day}"
    mine = Enum.find(occurrence.signups, &(&1.user_id == assigns.user.id))
    on = MapSet.new(occurrence.signups, & &1.user_id)

    assigns =
      assign(assigns,
        id: id,
        mine: mine,
        ahead?: DateTime.compare(occurrence.starts, assigns.now) == :gt,
        count: length(occurrence.signups),
        when_words: "#{occurrence.shift.name} on #{TaskWords.day(occurrence.day)}",
        others: Enum.reject(assigns.members, fn {_email, id} -> MapSet.member?(on, id) end)
      )

    ~H"""
    <article id={@id} aria-labelledby={"#{@id}-heading"}>
      <h3 id={"#{@id}-heading"}>{@occurrence.shift.name}</h3>
      <p>
        {RosterWords.times(@occurrence.shift)}
        <small :if={@occurrence.shift.location}>{@occurrence.shift.location}</small>
      </p>
      <p>
        <.state kind={filled_kind(@count, @occurrence.shift.needed, @ahead?)}>
          {RosterWords.filled(@count, @occurrence.shift.needed)}
        </.state>
        <small>{RosterWords.needed(@occurrence.shift.needed)}</small>
      </p>
      <ul :if={@occurrence.signups != []} aria-label={"On #{@when_words}"}>
        <li :for={signup <- @occurrence.signups} id={"signup-#{signup.id}"}>
          {person(@people, signup.user_id)}
          <.confirm
            :if={@ahead? and @can_take_off? and signup.user_id != @user.id}
            id={"take-off-details-#{signup.id}"}
            summary="Remove"
            label={"Remove #{person(@people, signup.user_id)} from #{@when_words}"}
          >
            <form id={"take-off-#{signup.id}"} phx-submit="take_off">
              <input type="hidden" name="signup_id" value={signup.id} />
              <p>
                The person is no longer on the shift that day. They can sign up for it again.
              </p>
              <.button type="submit" variant="danger">
                Remove {person(@people, signup.user_id)} from {@when_words}
              </.button>
            </form>
          </.confirm>
        </li>
      </ul>
      <.button
        :if={@ahead? and @mine != nil and @can_leave?}
        phx-click="leave"
        phx-value-id={@mine.id}
        aria-label={"Can't come to #{@when_words}"}
      >
        <.icon name="arrow-uturn-left" /> Can't come
      </.button>
      <form
        :if={@ahead? and is_nil(@mine) and @can_sign_up?}
        id={"sign-up-#{@id}"}
        phx-submit="sign_up"
      >
        <input type="hidden" name="shift_id" value={@occurrence.shift.id} />
        <input type="hidden" name="day" value={Date.to_iso8601(@occurrence.day)} />
        <.input
          id={"sign-up-#{@id}-weeks"}
          name="weeks"
          value="1"
          type="select"
          label="How often"
          options={weeks_options()}
          hint="Each week signs you up for the same day of the week, when the shift has it."
        />
        <footer>
          <.button type="submit" aria-label={"Sign up for #{@when_words}"}>Sign up</.button>
        </footer>
      </form>
      <details
        :if={@ahead? and @can_put_on? and @others != []}
        id={"put-on-details-#{@id}"}
      >
        <summary><.icon name="user-plus" /> Put someone on</summary>
        <form id={"put-on-#{@id}"} phx-submit="put_on">
          <input type="hidden" name="shift_id" value={@occurrence.shift.id} />
          <input type="hidden" name="day" value={Date.to_iso8601(@occurrence.day)} />
          <.input
            id={"put-on-#{@id}-member"}
            name="user_id"
            value=""
            type="select"
            label="Member"
            prompt="Choose a member"
            options={@others}
            hint="A member who is not on this shift on this day."
            required
          />
          <.input
            id={"put-on-#{@id}-weeks"}
            name="weeks"
            value="1"
            type="select"
            label="How often"
            options={weeks_options()}
            hint="Each week puts the member on the same day of the week, when the shift has it."
          />
          <footer>
            <.button type="submit" aria-label={"Put the member on #{@when_words}"}>
              Put the member on
            </.button>
          </footer>
        </form>
      </details>
    </article>
    """
  end

  defp weeks_options, do: Enum.map(@weeks, fn {words, n} -> {words, to_string(n)} end)

  @doc "The name of a person on a shift: the label of `Rescord.Accounts.labels/1`."
  def person(people, user_id), do: Map.get(people, user_id, "A former member")

  # A shift with fewer people than it needs is short, until it starts.
  defp filled_kind(count, needed, true) when count < needed, do: "alert"
  defp filled_kind(_count, _needed, true), do: "ok"
  defp filled_kind(_count, _needed, false), do: "none"
end
