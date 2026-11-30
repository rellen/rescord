defmodule Rescord.Notifications.Preference do
  @moduledoc """
  On which channels one member gets one kind of notification in the
  organisation (issue 29, section 11). With no row, the member gets each
  kind on each channel that they set up: a device of Web Push, a topic of
  ntfy. The page of notifications writes a row for each kind.

  A notification is always in the app: the app is no channel here.

  The kind `:digest` is the morning list (issue 46, ADR 0143): its row
  has the hour of the organisation at which it comes, and the day on
  which the job last made it. With no row there is no morning list, so it
  has actions of its own: `set_morning`, `stop_morning`, and `mark_sent`,
  which only the job runs.
  """

  use Rescord.Resource,
    domain: Rescord.Notifications,
    temporal?: false,
    archive?: false,
    paper_trail?: false,
    authorizers: [Ash.Policy.Authorizer]

  @type t :: %__MODULE__{}

  postgres do
    table "notification_preferences"
  end

  actions do
    defaults [:read]

    create :set do
      description "The channels of one kind of notification of the actor"
      accept [:kind, :channels]
      upsert? true
      upsert_identity :one_kind
      upsert_fields [:channels]
      change Rescord.Notifications.Changes.SetUser
    end

    create :set_morning do
      description "The hour and the channels of the morning list of the actor"
      accept [:hour, :channels]
      upsert? true
      upsert_identity :one_kind
      upsert_fields [:hour, :channels]
      validate present(:hour)
      change set_attribute(:kind, :digest)
      change Rescord.Notifications.Changes.SetUser
    end

    destroy :stop_morning do
      description "The actor gets no morning list"
    end

    update :mark_sent do
      description "The job made the morning list of this day. Only the job of the morning lists runs it, and no role has a grant for it"
      accept []
      argument :on, :date, allow_nil?: false
      change filter(expr(is_nil(last_sent_on) or last_sent_on < ^arg(:on)))
      change set_attribute(:last_sent_on, arg(:on))
    end
  end

  # A preference is of one person: no bypass for a root user.
  policies do
    policy always() do
      authorize_if Rescord.Accounts.Checks.Granted
    end
  end

  attributes do
    uuid_primary_key :id

    attribute :user_id, :uuid do
      allow_nil? false
      public? true
      writable? false
    end

    attribute :kind, :atom do
      allow_nil? false
      public? true
      constraints one_of: [:told, :comment, :due, :digest, :roster]
    end

    attribute :channels, {:array, :atom} do
      allow_nil? false
      default []
      public? true
      constraints items: [one_of: [:web_push, :ntfy]]
    end

    attribute :hour, :integer do
      public? true
      constraints min: 0, max: 23

      description "The hour of the morning list, in the time zone of the organisation. Only of `:digest`"
    end

    attribute :last_sent_on, :date do
      public? true
      writable? false
      description "The day of the organisation on which the job last made the morning list"
    end
  end

  identities do
    identity :one_kind, [:user_id, :kind]
  end
end
