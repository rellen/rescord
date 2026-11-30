defmodule Rescord.Tasks.Task do
  @moduledoc """
  One piece of work that a member does for a resident, a group or a location
  (`docs/domain.md`, section 5.7, and ADR 0032).

  A task is due at a time. It names members, or it is for each member: any
  member can take a task. When one of the members completes the task, it is
  done for all of them (the maintainer, 18 November 2026). A member completes a task, or skips
  it with a reason, and can open it again.

  ## States

      due --complete--> done
      due --skip------> skipped
      due --skip_left_alone--> skipped   (its only resident was removed, or left)
      done, skipped --reopen--> due

  AshStateMachine holds the states, so this resource is not temporal
  (ADR 0012). Its history is in its paper trail.

  ## A dose

  A task can name a prescription. When a member completes such a task,
  Rescord writes a journal entry for the dose, for the resident of the
  prescription. It does not change the inventory.

  ## Two members at the same time

  The state machine reads the state of the record that the caller has in
  hand, which can be old. Each action that changes the state also has a
  filter on the state in the database. When a second member completes a
  task that a first member completed a moment before, the second action
  returns `Ash.Error.Changes.StaleRecord`, and writes no second dose.

  `Rescord.Tasks.TaskSubject` names what a task is for.

  ## A task that loses its only subject

  When an administrator removes a resident, a task that is due and named
  only that resident is skipped, with the reason "The resident was
  removed" (ADR 0067). When a resident leaves, such a task is skipped with
  the reason "The resident left". A member can open it again. It does not make the
  next tasks of a routine: the routine has lost the resident too, and the
  job of each hour makes its tasks.
  """

  use Rescord.Resource,
    domain: Rescord.Tasks,
    temporal?: false,
    extensions: [AshStateMachine],
    authorizers: [Ash.Policy.Authorizer]

  alias Rescord.Tasks

  postgres do
    table "tasks"

    # A page reads the tasks of a day, and a routine reads its own.
    custom_indexes do
      index [:due_at]
      index [:routine_id]
      index [:plan_run_id]
      # The reminders that wait, for the job each 5 minutes (ADR 0142).
      index [:due_at],
        name: "tasks_to_remind_index",
        where: "state = 'due' AND remind_before IS NOT NULL AND reminded_at IS NULL"
    end
  end

  state_machine do
    initial_states [:due]
    default_initial_state :due

    transitions do
      transition :complete, from: :due, to: :done
      transition :skip, from: :due, to: :skipped
      transition :skip_left_alone, from: :due, to: :skipped
      transition :reopen, from: [:done, :skipped], to: :due
    end
  end

  paper_trail do
    belongs_to_actor :user, Rescord.Accounts.User, domain: Rescord.Accounts
  end

  actions do
    defaults [:read]

    create :plan do
      description "Plans a task, for a time that can be months ahead"

      accept [
        :title,
        :note,
        :due_at,
        :priority,
        :remind_before,
        :kind_id,
        :assignee_ids,
        :prescription_id,
        :vaccination_id
      ]

      argument :resident_ids, {:array, :uuid}, default: []
      argument :group_ids, {:array, :uuid}, default: []
      argument :location_ids, {:array, :uuid}, default: []
      change Tasks.Changes.WriteSubjects
    end

    create :from_plan do
      description "Makes a task of a run of a plan. `ApplyPlan` runs this, and no role has a grant for it"

      accept [
        :title,
        :due_at,
        :priority,
        :remind_before,
        :kind_id,
        :assignee_ids,
        :plan_run_id
      ]

      argument :resident_ids, {:array, :uuid}, default: []
      change Tasks.Changes.WriteSubjects
    end

    create :generate do
      description "Makes a task of a routine. `SyncTasks` runs this, and no role has a grant for it"

      accept [
        :title,
        :note,
        :due_at,
        :priority,
        :remind_before,
        :kind_id,
        :assignee_ids,
        :prescription_id,
        :routine_id
      ]

      argument :resident_ids, {:array, :uuid}, default: []
      argument :group_ids, {:array, :uuid}, default: []
      argument :location_ids, {:array, :uuid}, default: []
      change Tasks.Changes.WriteSubjects
    end

    update :revise do
      accept [:title, :note, :due_at, :priority, :remind_before, :kind_id]
      # A task reminds again only after its time or its lead moved.
      change set_attribute(:reminded_at, nil), where: [changing(:due_at)]
      change set_attribute(:reminded_at, nil), where: [changing(:remind_before)]
    end

    update :take do
      description "The actor is one of the members that the task is for"
      accept []
      require_atomic? false
      change Tasks.Changes.TakeTask
    end

    update :give do
      description "Gives the task to members, or to each member when `assignee_ids` is empty"
      accept [:assignee_ids]
    end

    update :complete do
      description "Completes the task. A task with a prescription writes a journal entry for the dose, and one with a vaccination an entry for the booster"
      accept [:note]
      require_atomic? false
      change filter(expr(state == :due))
      change transition_state(:done)
      change Tasks.Changes.Finish
      change Tasks.Changes.WriteDose
      change Tasks.Changes.WriteVaccination
      change Tasks.Changes.NextOfRoutine
    end

    update :skip do
      description "Skips the task, with the reason"
      accept [:skip_reason]
      require_atomic? false
      validate present(:skip_reason), message: "is required to skip a task"
      change filter(expr(state == :due))
      change transition_state(:skipped)
      change Tasks.Changes.Finish
      change Tasks.Changes.NextOfRoutine
    end

    update :skip_left_alone do
      description "Skips a task that lost its only subject, with a reason that says so. The removal and the departure of a resident run this, and no role has a grant for it"

      accept []
      require_atomic? false
      argument :reason, :string, allow_nil?: false
      change filter(expr(state == :due))
      change transition_state(:skipped)
      change set_attribute(:skip_reason, arg(:reason))
      change Tasks.Changes.Finish
    end

    update :reopen do
      accept []
      require_atomic? false
      change filter(expr(state in [:done, :skipped]))
      change transition_state(:due)
      change set_attribute(:finished_at, nil)
      change set_attribute(:finished_by_id, nil)
      change set_attribute(:skip_reason, nil)
      change set_attribute(:reminded_at, nil)
    end

    update :mark_reminded do
      description "The reminder of the task is sent. Only the job of the reminders runs this, and no role has a grant for it"
      accept []
      change filter(expr(is_nil(reminded_at)))
      change set_attribute(:reminded_at, &DateTime.utc_now/0)
    end

    read :open_for_member do
      description "The tasks that are due and are for a member"
      argument :user_id, :uuid, allow_nil?: false
      filter expr(state == :due and ^arg(:user_id) in assignee_ids)
      # The listener reads the tasks in pages: its change is not atomic.
      pagination keyset?: true, required?: false
    end

    update :forget_member do
      description "Takes a member who was removed out of a task that is due. A listener runs this, and no role has a grant for it"

      accept []
      require_atomic? false
      argument :user_id, :uuid, allow_nil?: false
      change Tasks.Changes.ForgetMember
    end

    destroy :cancel do
      description "Cancels a task that is not necessary. The row and its history stay"
    end
  end

  policies do
    bypass actor_attribute_equals(:root?, true) do
      authorize_if always()
    end

    policy always() do
      # The removal of a member is the decision (ADR 0105).
      authorize_if signal_in(Rescord.Accounts.Signals, :member_removed)
      authorize_if Rescord.Accounts.Checks.Granted
    end
  end

  validations do
    validate one_of(:remind_before, Rescord.Tasks.Lead.values()), where: [present(:remind_before)]
  end

  attributes do
    uuid_primary_key :id

    attribute :title, :string do
      allow_nil? false
      public? true
      constraints min_length: 1, max_length: 120
    end

    attribute :note, :string do
      public? true
      constraints max_length: 1000
    end

    attribute :due_at, :utc_datetime do
      allow_nil? false
      public? true
    end

    attribute :remind_before, :integer do
      public? true

      description "How many minutes before its time a task reminds its members: 0, 15, 60 or 1440. None reminds nobody (ADR 0142)"
    end

    attribute :reminded_at, :utc_datetime_usec do
      public? true
      writable? false

      description "When the reminder of the task was sent. A change of its time or its lead, or a reopen, empties it"
    end

    attribute :priority, Tasks.Priority do
      allow_nil? false
      default :normal
      public? true
      description "Urgent comes before the other tasks of its day (ADR 0140)"
    end

    # The ids below name records of temporal resources, and of the users. The
    # database can hold no key from a table with no period to one with a
    # period, so each is a plain id.
    attribute :kind_id, :uuid, public?: true
    attribute :prescription_id, :uuid, public?: true

    attribute :vaccination_id, :uuid do
      public? true
      description "The vaccination whose booster the task gives (ADR 0134), or none"
    end

    attribute :assignee_ids, {:array, :uuid} do
      allow_nil? false
      default []
      public? true

      description "The users that the task is for. A task with none is for each member. One of them completes it"
    end

    attribute :skip_reason, :string do
      public? true
      constraints max_length: 200
    end

    attribute :finished_at, :utc_datetime_usec do
      public? true
      writable? false
    end

    attribute :finished_by_id, :uuid do
      public? true
      writable? false
    end
  end

  relationships do
    has_many :subjects, Tasks.TaskSubject do
      public? true
    end

    belongs_to :routine, Tasks.Routine do
      public? true
      description "The routine that made the task, or none"
    end

    belongs_to :plan_run, Tasks.PlanRun do
      public? true
      description "The run of a plan that made the task, or none (ADR 0141)"
    end

    belongs_to :kind, Rescord.Lists.TaskKind do
      public? true
      define_attribute? false
      source_attribute :kind_id
      temporal_keys {nil, :valid_at}
    end
  end

  # A task that is due lets go of a member who was taken out of the
  # organisation (ADR 0105).
  signals_in do
    from Rescord.Accounts.Signals do
      on :member_removed, :forget_member,
        read_action: :open_for_member,
        args: [:user_id],
        inputs: [:user_id]
    end
  end

  calculations do
    # The order of the priorities, as `Rescord.Tasks.Priority.rank/1`: a
    # query sorts on it before the time (ADR 0140).
    calculate :rank, :integer, expr(if priority == :urgent, do: 0, else: 1)
  end
end
