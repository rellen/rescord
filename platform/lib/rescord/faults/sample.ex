defmodule Rescord.Faults.Sample do
  @moduledoc """
  One of the last times that a fault came (ADR 0125): when, the words of
  its line, its safe reason, its frames, its route template and the ids of
  its organisation and its request. The store keeps the last 5 of each
  fault, and they go with it.

  In the shared schema, not temporal, with no paper trail and no archive,
  as `Rescord.Faults.Fault` is. Only a root user reads one.
  """

  use Rescord.Resource,
    domain: Rescord.Faults,
    shared?: true,
    temporal?: false,
    paper_trail?: false,
    archive?: false,
    authorizers: [Ash.Policy.Authorizer]

  @type t :: %__MODULE__{}

  postgres do
    table "fault_samples"

    references do
      reference :fault, on_delete: :delete
    end

    custom_indexes do
      # The store keeps the last few of each fault.
      index [:fault_id, :at]
    end
  end

  actions do
    defaults [:read]

    create :add do
      description "Keeps one time that a fault came. Only the store runs it"
      accept [:fault_id, :at, :words, :reason, :frames, :route, :organisation_id, :request_id]
    end

    destroy :forget do
      description "Deletes a sample past the last few of its fault"
    end
  end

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

    attribute :at, :utc_datetime_usec do
      allow_nil? false
      public? true
    end

    attribute :words, :string do
      allow_nil? false
      public? true
      constraints max_length: 500
    end

    attribute :reason, :string do
      allow_nil? false
      public? true
      constraints max_length: 2_000
    end

    attribute :frames, {:array, :map} do
      allow_nil? false
      default []
      public? true
    end

    attribute :route, :string do
      public? true
      constraints max_length: 300
    end

    attribute :organisation_id, :uuid do
      public? true
    end

    attribute :request_id, :string do
      public? true
      constraints max_length: 200
    end
  end

  relationships do
    belongs_to :fault, Rescord.Faults.Fault do
      allow_nil? false
      public? true
      attribute_writable? true
    end
  end
end
