defmodule Rescord.Tasks.PlanStep do
  @moduledoc """
  One step of a plan of care (issue 46, ADR 0141): a task that comes a
  number of days after day 0, at a time of the organisation, on one day or
  on several days in a row.

  A step is a value inside a plan and inside each run of it, and not a
  record of its own: a run copies the steps of its plan, so a later change
  of the plan changes no run. So it is an embedded resource, which has no
  table, no history and no policy of its own; `Rescord.Resource` is for a
  resource with a table.
  """

  use Ash.Resource, data_layer: :embedded

  validations do
    validate one_of(:remind_before, Rescord.Tasks.Lead.values()), where: [present(:remind_before)]
  end

  attributes do
    attribute :title, :string do
      allow_nil? false
      public? true
      constraints min_length: 1, max_length: 120
    end

    attribute :kind_id, :uuid, public?: true

    attribute :day, :integer do
      allow_nil? false
      public? true
      constraints min: 0, max: 400
      description "The day of the first task, from day 0 of the run"
    end

    attribute :time, :time do
      allow_nil? false
      public? true
      description "The time of each task, in the time zone of the organisation"
    end

    attribute :days, :integer do
      allow_nil? false
      default 1
      public? true
      constraints min: 1, max: 30
      description "The number of days in a row with a task"
    end

    attribute :remind_before, :integer do
      public? true

      description "How many minutes before its time a task reminds its members: 0, 15, 60 or 1440. None reminds nobody (ADR 0142)"
    end

    attribute :priority, Rescord.Tasks.Priority do
      allow_nil? false
      default :normal
      public? true
    end
  end
end
