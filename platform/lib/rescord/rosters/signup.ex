defmodule Rescord.Rosters.Signup do
  @moduledoc """
  A person on one occurrence of a shift (ADR 0139): the shift, the day of
  the organisation, and the user. A person signs up once for a shift and a
  day.

  ## Who

  `sign_up` puts the actor on the shift, and `leave` ("Can't come") takes
  the actor off. `put_on` puts another member on, and `take_off` takes one
  off: those are for a person who keeps the roster. No action takes the
  user as an attribute: `sign_up` sets the actor, and `put_on` takes a
  member as an argument and checks that the person is a member now.

  ## Which day

  A day must be one of the shift (`Rescord.Rosters.day_of?/2`), its
  occurrence must start after now, and it is 26 weeks ahead at most. More
  people than the shift needs may sign up. A person comes off an
  occurrence only before it starts: the ones that started say who came.

  ## Not temporal

  A sign-up names its shift with a key of the database, so it is not
  temporal, as the shift. Its history is in its paper trail, and "Can't
  come" archives the row, so the person can sign up for that day again.
  """

  use Rescord.Resource,
    domain: Rescord.Rosters,
    temporal?: false,
    authorizers: [Ash.Policy.Authorizer]

  alias Rescord.Rosters.{Changes, Preparations, Validations}

  postgres do
    table "signups"

    # An archived sign-up does not count: the person can sign up again.
    identity_wheres_to_sql one_signup: "archived_at IS NULL"

    custom_indexes do
      index [:shift_id, :day]
      index [:user_id, :day]
    end
  end

  paper_trail do
    belongs_to_actor :user, Rescord.Accounts.User, domain: Rescord.Accounts
  end

  actions do
    defaults [:read]

    create :sign_up do
      description "Puts the actor on an occurrence of a shift"
      accept [:shift_id, :day]
      change Changes.SetUser
      validate Validations.DayOfShift, before_action?: true
    end

    create :put_on do
      description "Puts a member on an occurrence of a shift"
      accept [:shift_id, :day]
      argument :user_id, :uuid, allow_nil?: false
      change set_attribute(:user_id, arg(:user_id))
      validate Validations.Member, before_action?: true
      validate Validations.DayOfShift, before_action?: true
    end

    destroy :leave do
      description "Takes the actor off an occurrence that has not started: \"Can't come\""
      require_atomic? false
      validate Validations.NotStarted
    end

    destroy :take_off do
      description "Takes a member off an occurrence that has not started"
      require_atomic? false
      validate Validations.NotStarted
    end

    destroy :drop do
      description "Takes a person off a day that the shift no longer has. A change of the shift runs this, and no role has a grant for it"
      require_atomic? false
    end

    read :ahead_of_member do
      description "The sign-ups of a user whose occurrence starts after now"
      argument :user_id, :uuid, allow_nil?: false
      filter expr(user_id == ^arg(:user_id))
      prepare Preparations.Ahead
      # The listener reads the sign-ups in pages: its action is not atomic.
      pagination keyset?: true, required?: false
    end

    destroy :let_go do
      description "Takes a member who was removed off each occurrence that has not started. A listener runs this, and no role has a grant for it"
      require_atomic? false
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

  attributes do
    uuid_primary_key :id

    attribute :day, :date do
      allow_nil? false
      public? true
      description "The day of the occurrence, in the time zone of the organisation"
    end

    attribute :user_id, :uuid do
      allow_nil? false
      public? true
      writable? false
      description "The person on the shift. The scope `own` of a grant reads it"
    end

    create_timestamp :inserted_at, public?: true
  end

  relationships do
    belongs_to :shift, Rescord.Rosters.Shift do
      allow_nil? false
      public? true
      attribute_writable? true
    end
  end

  # A member who was taken out of the organisation comes off each
  # occurrence that has not started. The ones that started stay, with the
  # person as a former member (ADR 0105).
  signals_in do
    from Rescord.Accounts.Signals do
      on :member_removed, :let_go,
        read_action: :ahead_of_member,
        args: [:user_id]
    end
  end

  identities do
    identity :one_signup, [:shift_id, :day, :user_id],
      where: expr(is_nil(archived_at)),
      message: "is on this shift on that day already"
  end
end
