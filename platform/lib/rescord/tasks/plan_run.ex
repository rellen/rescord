defmodule Rescord.Tasks.PlanRun do
  @moduledoc """
  A plan applied to one resident from a day 0 (issue 46, ADR 0141).

  `apply` writes the run and each task of it in one transaction: a task
  for each day of each step, through the action `from_plan` of the task,
  which names the run and the resident. The run copies the name and the
  steps of the plan, so a later change of the plan changes no run. Several
  residents, such as a litter, make one run each (call 4).

  `stop` cancels the tasks of the run that are due after now, and the run
  stays as history. A departure or a removal of the resident skips its
  due tasks as for each task that names only it (ADR 0067); the run stays.

  Not temporal: a task names its run with a key of the database. The
  history is in the paper trail.
  """

  use Rescord.Resource,
    domain: Rescord.Tasks,
    temporal?: false,
    archive?: false,
    authorizers: [Ash.Policy.Authorizer]

  postgres do
    table "plan_runs"

    custom_indexes do
      index [:resident_id]
    end
  end

  paper_trail do
    belongs_to_actor :user, Rescord.Accounts.User, domain: Rescord.Accounts
  end

  actions do
    defaults [:read]

    read :of_resident do
      argument :resident_id, :uuid, allow_nil?: false
      filter expr(resident_id == ^arg(:resident_id))
      prepare build(sort: [inserted_at: :desc, id: :desc])
    end

    create :apply do
      description "Applies a plan to a resident from day 0, and makes each task of it"
      accept [:resident_id, :starts_on]
      argument :plan_id, :uuid, allow_nil?: false

      argument :assignee_ids, {:array, :uuid},
        default: [],
        description: "The members that the tasks are for. None is each member"

      change Rescord.Tasks.Changes.ApplyPlan
    end

    update :stop do
      description "Stops the run: its tasks that are due after now are cancelled"
      accept []
      require_atomic? false
      change filter(expr(is_nil(stopped_at)))
      change set_attribute(:stopped_at, &DateTime.utc_now/0)
      change Rescord.Tasks.Changes.StopRun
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

    # The resident is of a temporal resource: a plain id (ADR 0032).
    attribute :resident_id, :uuid do
      allow_nil? false
      public? true
    end

    attribute :starts_on, :date do
      allow_nil? false
      public? true
      description "Day 0 of the run, in the time zone of the organisation"
    end

    attribute :plan_name, :string do
      allow_nil? false
      public? true
      writable? false
      description "The name of the plan when it was applied"
    end

    attribute :steps, {:array, Rescord.Tasks.PlanStep} do
      allow_nil? false
      public? true
      writable? false
      description "The steps of the plan when it was applied"
    end

    attribute :stopped_at, :utc_datetime_usec do
      public? true
      writable? false
    end

    create_timestamp :inserted_at
  end

  relationships do
    belongs_to :plan, Rescord.Tasks.Plan do
      public? true
      allow_nil? false
      attribute_writable? false
    end

    has_many :tasks, Rescord.Tasks.Task do
      public? true
    end
  end
end
