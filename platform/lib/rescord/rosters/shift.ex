defmodule Rescord.Rosters.Shift do
  @moduledoc """
  A shift of the roster (issue 47, ADR 0139): a time at which volunteers
  come, such as the morning feed, on the days of a pattern.

  ## When

  A shift has the pattern of a routine (`Rescord.Tasks.RoutinePattern`):
  `pattern`, `every`, `weekdays`, a first day and a last day or none. The
  days are those of the organisation, in its time zone, and
  `Rescord.Tasks.Pattern.dates/3` gives them. A shift has a start time and
  an end time. An end time before the start time ends on the next day, so
  a night shift from 22:00 to 6:00 is one shift.

  An occurrence of a shift is one of its days. It is not a row: only the
  sign-ups are (`Rescord.Rosters.Signup`).

  ## A change

  `revise` takes each person off a day after now that the shift no longer
  has, and `remove` off each day after now (`DropSignups`). The days that
  started keep their sign-ups: they say who came.

  Each person whom a change takes off a day, and each person on a day
  after now when a change moves the start or the end time, hears of it:
  `DropSignups` emits `:shift_changed` (`Rescord.Rosters.Signals`), and
  the notifications make one `:roster` for each.

  ## How many

  `needed` says how many people the shift needs, from 1 to 20. More people
  may sign up: the roster says "3 of 2".

  ## Not temporal

  A sign-up names its shift with a key of the database, as a task names its
  routine. So this resource is not temporal, as a routine. Its history is
  in its paper trail, and a removal archives the row.
  """

  use Rescord.Resource,
    domain: Rescord.Rosters,
    temporal?: false,
    authorizers: [Ash.Policy.Authorizer]

  alias Rescord.Rosters.Changes.{DropSignups, ShapeShift}

  @facts [
    :name,
    :note,
    :location,
    :pattern,
    :every,
    :weekdays,
    :starts_on,
    :ends_on,
    :start_time,
    :end_time,
    :needed
  ]

  postgres do
    table "shifts"
  end

  paper_trail do
    belongs_to_actor :user, Rescord.Accounts.User, domain: Rescord.Accounts
  end

  actions do
    defaults [:read]

    create :start do
      description "Adds a shift to the roster"
      accept @facts
      change ShapeShift
    end

    update :revise do
      description "Changes a shift, and takes each person off a day after now that it no longer has"
      accept @facts
      require_atomic? false
      change ShapeShift
      change DropSignups
      emit Rescord.Rosters.Signals, :shift_changed, dynamic?: true
    end

    destroy :remove do
      description "Takes a shift off the roster, and each person off its occurrences that have not started"
      require_atomic? false
      change {DropSignups, all?: true}
      emit Rescord.Rosters.Signals, :shift_changed, dynamic?: true
    end
  end

  policies do
    bypass actor_attribute_equals(:root?, true) do
      authorize_if always()
    end

    policy always() do
      authorize_if Rescord.Accounts.Checks.Granted
    end
  end

  attributes do
    uuid_primary_key :id

    attribute :name, :string do
      allow_nil? false
      public? true
      constraints min_length: 1, max_length: 120
    end

    attribute :note, :string do
      public? true
      constraints max_length: 1000
    end

    attribute :location, :string do
      public? true
      constraints max_length: 120
      description "Where the shift is, as words: a label, and no location of the housing"
    end

    attribute :pattern, Rescord.Tasks.RoutinePattern do
      allow_nil? false
      public? true
    end

    attribute :every, :integer do
      public? true
      description "The number of days of `:interval`, or of months of `:monthly`"
    end

    attribute :weekdays, {:array, :integer} do
      allow_nil? false
      default []
      public? true
      description "The days of the week of `:weekly`: 1 is Monday, and 7 is Sunday"
    end

    attribute :starts_on, :date do
      allow_nil? false
      public? true
    end

    attribute :ends_on, :date, public?: true

    attribute :start_time, :time do
      allow_nil? false
      public? true
      description "When the shift starts, in the time zone of the organisation"
    end

    attribute :end_time, :time do
      allow_nil? false
      public? true
      description "When the shift ends. A time before the start time is on the next day"
    end

    attribute :needed, :integer do
      allow_nil? false
      default 1
      public? true
      constraints min: 1, max: 20
      description "How many people the shift needs"
    end
  end

  relationships do
    has_many :signups, Rescord.Rosters.Signup do
      public? true
    end
  end
end
