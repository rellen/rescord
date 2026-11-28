defmodule Rescord.Faults.Fault do
  @moduledoc """
  A fault of the server in the fault store (ADR 0125, issue 42): one row
  for each fingerprint, which is the place in the code and the kind of the
  error. It holds what a `Rescord.Log.Fault` holds, and nothing else: the
  level, the words of the last line, the kind, the safe reason, the frames
  with no argument, the route template of the request or the page, the
  number of times it came, when it came first and last, and the ids of
  the last organisation and request.

  `state` is `open`, `resolved` or `muted`. A resolved fault that comes
  back is open again, and alerts the root users who watch; a muted one
  counts, and alerts nobody. `Rescord.Faults.Sample` keeps a few of the
  last times.

  In the shared schema, not temporal, with no paper trail and no archive:
  a fault changes each time that it comes, and its history would be its
  samples. Only a root user reads one, resolves it, mutes it or deletes it.
  No person writes one: the store does, with no actor.
  """

  use Rescord.Resource,
    domain: Rescord.Faults,
    shared?: true,
    temporal?: false,
    paper_trail?: false,
    archive?: false,
    authorizers: [Ash.Policy.Authorizer]

  @type t :: %__MODULE__{}

  @states [:open, :resolved, :muted]

  postgres do
    table "faults"

    custom_indexes do
      # The page sorts by the last time, and the prune reads it.
      index [:last_at]
    end
  end

  actions do
    defaults [:read]

    read :list do
      description "The faults, the last first, for the page of a root user"
      prepare build(sort: [last_at: :desc])
    end

    create :add do
      description "Adds `by` to the count of a fault, or makes it. Only the store runs it"

      accept [
        :fingerprint,
        :level,
        :site,
        :kind,
        :words,
        :reason,
        :frames,
        :source,
        :route,
        :last_at,
        :last_organisation_id,
        :last_request_id,
        :state
      ]

      argument :by, :integer, allow_nil?: false, constraints: [min: 1]
      upsert? true
      upsert_identity :one_fault

      upsert_fields [
        :level,
        :words,
        :reason,
        :frames,
        :source,
        :route,
        :last_at,
        :last_organisation_id,
        :last_request_id,
        :state
      ]

      change set_attribute(:count, arg(:by))
      change set_attribute(:first_at, &DateTime.utc_now/0)
      change atomic_update(:count, expr(count + ^arg(:by)))
    end

    update :resolve do
      description "A root user says that the fault is fixed. It opens again if it comes back"
      change set_attribute(:state, :resolved)
      change set_attribute(:resolved_at, &DateTime.utc_now/0)
    end

    update :mute do
      description "The fault still counts, and alerts nobody"
      change set_attribute(:state, :muted)
    end

    update :reopen do
      description "The fault is open again: it alerts when it comes back after a resolve"
      change set_attribute(:state, :open)
      change set_attribute(:resolved_at, nil)
    end

    destroy :forget do
      description "Deletes a fault and its samples: at the wish of a root user, or too old"
    end
  end

  # Only a root user. A fault comes from the store, with no actor.
  policies do
    bypass actor_attribute_equals(:root?, true) do
      authorize_if always()
    end

    policy always() do
      forbid_if always()
    end
  end

  attributes do
    uuid_primary_key :id

    attribute :fingerprint, :string do
      allow_nil? false
      public? true
      constraints max_length: 64
      description "The place in the code and the kind of the error, as a hash"
    end

    attribute :level, :atom do
      allow_nil? false
      public? true
      constraints one_of: [:warning, :error]
    end

    attribute :site, :string do
      allow_nil? false
      public? true
      constraints max_length: 300
      description "The place in the code, such as Rescord.Tasks.generate/2"
    end

    attribute :kind, :string do
      allow_nil? false
      public? true
      constraints max_length: 300
      description "The module of the exception, the atom, or the tag of the tuple"
    end

    attribute :words, :string do
      allow_nil? false
      public? true
      constraints max_length: 500
      description "The words of the last line, which hold no name"
    end

    attribute :reason, :string do
      allow_nil? false
      public? true
      constraints max_length: 2_000
      description "The safe reason of Rescord.Log.reason/1"
    end

    attribute :frames, {:array, :map} do
      allow_nil? false
      default []
      public? true
      description "Module, function and arity, file and line: no argument of a call"
    end

    attribute :source, :atom do
      allow_nil? false
      default :code
      public? true
      constraints one_of: [:code, :crash]
      description "A failure that the code reported, or a process that crashed"
    end

    attribute :route, :string do
      public? true
      constraints max_length: 300
      description "The route template of the request or the page, never its path"
    end

    attribute :count, :integer do
      allow_nil? false
      default 1
      public? true
      constraints min: 0
    end

    attribute :first_at, :utc_datetime_usec do
      allow_nil? false
      public? true
    end

    attribute :last_at, :utc_datetime_usec do
      allow_nil? false
      public? true
    end

    attribute :last_organisation_id, :uuid do
      public? true
      description "The id of the organisation of the last time, if it had one"
    end

    attribute :last_request_id, :string do
      public? true
      constraints max_length: 200
      description "The id of the request of the last time, as the log writes it"
    end

    attribute :state, :atom do
      allow_nil? false
      default :open
      public? true
      constraints one_of: @states
    end

    attribute :resolved_at, :utc_datetime_usec do
      public? true
    end
  end

  relationships do
    has_many :samples, Rescord.Faults.Sample do
      public? true
      sort at: :desc
    end
  end

  identities do
    identity :one_fault, [:fingerprint]
  end

  @doc "The states of a fault."
  @spec states() :: [atom]
  def states, do: @states
end
