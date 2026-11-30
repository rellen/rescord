defmodule Rescord.Notifications.Notification do
  @moduledoc """
  Something new for one person of the organisation (issue 29, ADR 0106):
  a comment that told them (`:told`), a comment on a record that they
  follow (`:comment`), a task of theirs whose reminder is due (`:due`,
  issue 46, ADR 0142), or a shift that they signed up for that changed
  (`:roster`, ADR 0139). A check of the database holds the subject to the
  kind: a comment for `:told` and `:comment`, a task for `:due`, a shift
  for `:roster`, and none for `:digest`, the morning list (ADR 0143).

  The listener of `:commented` makes the notifications of a comment
  (`Rescord.Notifications.Actions.NotifyOfComment`), and the listener of
  `:shift_changed` those of a shift
  (`Rescord.Notifications.Actions.NotifyOfShift`). Each one
  then starts a job (the trigger `deliver`), which sends it on each channel
  that the person chose and that the server has: a device of Web Push,
  a topic of ntfy (`Rescord.Notifications.Channel`). A channel carries a
  pointer, never the words of the comment.

  A notification is of one person: they read it and mark it as read, and
  nobody else, a root user neither. It goes with its comment (a foreign
  key), and the job of each night deletes it 30 days after it was read and
  90 days after it was made (`Rescord.Notifications.prune/2`). Not
  temporal, no archive, no paper trail: it is not a record of the rescue.
  """

  use Rescord.Resource,
    domain: Rescord.Notifications,
    temporal?: false,
    archive?: false,
    paper_trail?: false,
    extensions: [AshOban],
    authorizers: [Ash.Policy.Authorizer]

  @type t :: %__MODULE__{}

  @kinds [:told, :comment, :due, :digest, :roster]
  # The kinds whose channels a person chooses in "What goes where". The
  # morning list has its own form, and no row is no morning list.
  @channel_kinds [:told, :comment, :due, :roster]

  postgres do
    table "notifications"

    references do
      reference :comment, on_delete: :delete
      reference :task, on_delete: :delete
      reference :shift, on_delete: :delete
    end

    custom_indexes do
      index [:user_id, :id]
      index [:comment_id]
      index [:task_id]
      index [:shift_id]
    end

    check_constraints do
      check_constraint :kind, "notifications_subject_of_kind",
        check: """
        (kind IN ('told', 'comment') AND comment_id IS NOT NULL AND task_id IS NULL AND shift_id IS NULL)
        OR (kind = 'due' AND task_id IS NOT NULL AND comment_id IS NULL AND shift_id IS NULL)
        OR (kind = 'roster' AND shift_id IS NOT NULL AND comment_id IS NULL AND task_id IS NULL)
        OR (kind = 'digest' AND comment_id IS NULL AND task_id IS NULL AND shift_id IS NULL)
        """,
        message: "does not fit what the notification is about"
    end
  end

  oban do
    triggers do
      trigger :deliver do
        action :deliver
        queue :default
        where expr(is_nil(delivered_at))
        # No scheduler: `make` starts the job of its notification.
        scheduler_cron false
        # A channel that failed tries again; one that took it is not sent
        # again (`delivered`).
        max_attempts 5
        log_errors? false
        log_final_error? false
        worker_module_name Rescord.Notifications.Notification.Workers.Deliver
        scheduler_module_name Rescord.Notifications.Notification.Schedulers.Deliver
      end
    end
  end

  actions do
    defaults [:read]

    read :mine do
      description "The newest notifications of the actor"
      filter expr(user_id == ^actor(:id))
      prepare build(sort: [id: :desc], limit: 50)
    end

    create :make do
      description "A notification for one person. Only the listeners of `:commented` and `:shift_changed`, and the jobs of the reminders and the morning list, run it"
      accept [:user_id, :kind, :comment_id, :task_id, :shift_id]
      change run_oban_trigger(:deliver)
    end

    update :deliver do
      description "Sends the notification on the channels of its person. Only the job runs it"
      accept []
      require_atomic? false
      # A request to a push service is no work for a transaction.
      transaction? false
      change Rescord.Notifications.Changes.Deliver
    end

    update :mark_read do
      description "The person read the notification"
      accept []
      change set_attribute(:read_at, &DateTime.utc_now/0)
    end

    destroy :forget do
      description "Deletes a notification that is old. Only the job of each night runs it"
    end

    action :notify_of_comment do
      description "Makes the notifications of a new comment. The listener of `:commented` runs it"

      # Not the struct as the type: AshBoundary exports a type that a public
      # resource names, and `boundary` does not know a struct that a signal
      # module generates (ADR 0067).
      argument :signal, :struct,
        allow_nil?: false,
        constraints: [instance_of: Rescord.Comments.Signals.Commented]

      run Rescord.Notifications.Actions.NotifyOfComment
    end

    action :notify_of_shift do
      description "Makes the notifications of a shift that changed (ADR 0139). The listener of `:shift_changed` runs it"

      # Not the struct as the type, as `:notify_of_comment` says.
      argument :signal, :struct,
        allow_nil?: false,
        constraints: [instance_of: Rescord.Rosters.Signals.ShiftChanged]

      run Rescord.Notifications.Actions.NotifyOfShift
    end
  end

  policies do
    # AshOban asks the policy for the read and the action of a trigger.
    bypass AshOban.Checks.AshObanInteraction do
      authorize_if always()
    end

    # No bypass for a root user: a notification is of one person.
    policy always() do
      # The comment was the decision: the listener makes the notifications.
      authorize_if signal_in(Rescord.Comments.Signals, :commented)
      # The change of the shift was the decision (ADR 0139).
      authorize_if signal_in(Rescord.Rosters.Signals, :shift_changed)
      # The erasure of the person on request is the decision (ADR 0105).
      authorize_if signal_in(Rescord.Accounts.Signals, :member_erased)
      authorize_if Rescord.Accounts.Checks.Granted
    end
  end

  attributes do
    # The id holds the time, so the newest sort first.
    uuid_v7_primary_key :id

    attribute :user_id, :uuid do
      allow_nil? false
      public? true
      description "The person whom the notification is for"
    end

    attribute :kind, :atom do
      allow_nil? false
      public? true
      constraints one_of: @kinds
    end

    attribute :read_at, :utc_datetime_usec do
      public? true
      writable? false
    end

    attribute :delivered, {:array, :atom} do
      allow_nil? false
      default []
      public? true
      writable? false
      description "The channels that took the notification"
    end

    attribute :tries, :integer do
      allow_nil? false
      default 0
      public? true
      writable? false
      description "How many times the job sent it"
    end

    attribute :delivered_at, :utc_datetime_usec do
      public? true
      writable? false
      description "When the job ended, whatever each channel did"
    end

    create_timestamp :inserted_at, public?: true
  end

  relationships do
    belongs_to :comment, Rescord.Comments.Comment do
      public? true
      description "The comment of `:told` and `:comment`"
    end

    belongs_to :task, Rescord.Tasks.Task do
      public? true
      description "The task of `:due`"
    end

    belongs_to :shift, Rescord.Rosters.Shift do
      public? true
      description "The shift of `:roster` (ADR 0139)"
    end
  end

  # A new comment makes its notifications in a job, after the transaction
  # of the comment: the writer does not wait, and a fault makes no comment
  # fail. Oban tries again after a fault.
  signals_in do
    # The notifications of a person erased on request go (ADR 0105).
    from Rescord.Accounts.Signals do
      on :member_erased, :forget_of_erased_member,
        action: :forget,
        get_by: [user_id: :user_id]
    end

    from Rescord.Comments.Signals do
      on :commented, :notify_of_comment,
        delivery: {AshOban.Signals, queue: :default, max_attempts: 5}
    end

    # A shift that changed tells its people in a job too (ADR 0139).
    from Rescord.Rosters.Signals do
      on :shift_changed, :notify_of_shift,
        delivery: {AshOban.Signals, queue: :default, max_attempts: 5}
    end
  end

  @doc "The kinds of notification."
  @spec kinds() :: [atom]
  def kinds, do: @kinds

  @doc "The kinds of notification whose channels a person chooses: all but the morning list."
  @spec channel_kinds() :: [atom]
  def channel_kinds, do: @channel_kinds
end
