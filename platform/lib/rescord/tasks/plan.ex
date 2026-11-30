defmodule Rescord.Tasks.Plan do
  @moduledoc """
  A plan of care (issue 46, ADR 0141): a course of tasks with a known
  shape, such as the vaccines of a kitten at 8, 12 and 16 weeks, or the
  checks on day 1, 3 and 10 after a surgery. A member applies it to a
  resident from a day 0, which makes each task at once
  (`Rescord.Tasks.PlanRun`).

  A plan is not a routine: it has an end, and no horizon or job. It is not
  a workflow either: no step waits for the one before.

  A plan has 40 steps at most, and makes 200 tasks at most for one
  resident. Not temporal, with its history in its paper trail, as a
  routine.
  """

  use Rescord.Resource,
    domain: Rescord.Tasks,
    temporal?: false,
    authorizers: [Ash.Policy.Authorizer]

  # The tasks that one run of a plan makes at most.
  @most_tasks 200

  @doc "The tasks that one run of a plan makes at most."
  def most_tasks, do: @most_tasks

  postgres do
    table "task_plans"
  end

  paper_trail do
    belongs_to_actor :user, Rescord.Accounts.User, domain: Rescord.Accounts
  end

  actions do
    defaults [:read]

    read :by_name do
      description "The plans in the order of their names"
      prepare build(sort: [name: :asc, id: :asc])
    end

    create :add do
      accept [:name, :note, :steps]
      validate {Rescord.Tasks.Validations.TasksOfPlan, most: @most_tasks}
    end

    update :revise do
      description "Changes the plan. A run that is there keeps the steps that it copied"
      accept [:name, :note, :steps]
      require_atomic? false
      validate {Rescord.Tasks.Validations.TasksOfPlan, most: @most_tasks}
    end

    destroy :remove do
      description "Takes the plan off the list. Each run of it and its tasks stay"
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

    attribute :steps, {:array, Rescord.Tasks.PlanStep} do
      allow_nil? false
      public? true
      constraints min_length: 1, max_length: 40
    end

    create_timestamp :inserted_at
  end
end
