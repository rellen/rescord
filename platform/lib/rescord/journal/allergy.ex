defmodule Rescord.Journal.Allergy do
  @moduledoc """
  An allergy or a reaction of a resident (issue 44, ADR 0133): a cat that
  swelled up after a vaccine, a dog that cannot eat chicken. A standing
  fact, so a resource of its own and not a kind of journal entry: its
  certainty changes, and an entry changes only by a correction.

  A member with the power `:journal` records and revises one, also one
  that only a former owner told of. `remove` archives one that
  was recorded by mistake, with the power `:correct_journal`. An allergy
  that the resident does not have, or outgrew, is ruled out: it stays as
  history, with words.

  The pages show every allergy that is not ruled out where a person gives
  medication, and `Rescord.Journal.allergy_warnings/2` says which ones the
  words of a medication name.
  """

  # The read has a filter on purpose: a removed resident has no allergy.
  use Rescord.Resource,
    domain: Rescord.Journal,
    authorizers: [Ash.Policy.Authorizer],
    primary_read_warning?: false

  alias Rescord.Journal

  postgres do
    table "allergies"

    # The timeline reads the versions of the allergies of a resident (issue 45).
    custom_indexes do
      index [:resident_id]
    end
  end

  paper_trail do
    belongs_to_actor :user, Rescord.Accounts.User, domain: Rescord.Accounts
  end

  actions do
    read :read do
      primary? true

      description "The allergies and the reactions of residents: each with what it is, the reaction, whether it is severe, how sure, and the day of the last reaction"

      # A removed resident is archived: its allergies are in no list.
      filter expr(exists(resident, true))
    end

    create :record do
      description "Records an allergy or a reaction of a resident"

      accept [
        :resident_id,
        :substance,
        :category,
        :reaction,
        :severe,
        :certainty,
        :last_reacted_on
      ]

      validate {Rescord.Accounts.Validations.NotAfterToday, attribute: :last_reacted_on}
    end

    update :revise do
      description "Changes an allergy of a resident: what it is, the reaction, how sure, or when it last happened"
      require_atomic? false
      accept [:substance, :category, :reaction, :severe, :certainty, :last_reacted_on]

      validate {Rescord.Accounts.Validations.NotAfterToday, attribute: :last_reacted_on}
    end

    destroy :remove do
      description "Removes an allergy of a resident that was recorded by mistake"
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

    attribute :substance, :string do
      allow_nil? false
      public? true
      constraints min_length: 1, max_length: 120
      description "What the resident reacts to: Chicken, Amoxicillin"
    end

    attribute :category, Journal.AllergyCategory do
      allow_nil? false
      public? true
      description "A medication, a vaccine, a food, its surroundings, or other"
    end

    attribute :reaction, :string do
      public? true
      constraints max_length: 200
      description "What happens: Swollen face within an hour"
    end

    attribute :severe, :boolean do
      allow_nil? false
      default false
      public? true
      description "Whether it needed a vet at once"
    end

    attribute :certainty, Journal.Certainty do
      allow_nil? false
      default :confirmed
      public? true
      description "How sure it is: suspected, confirmed or ruled out"
    end

    attribute :last_reacted_on, :date do
      public? true
      description "The day of the last reaction, if known"
    end
  end

  relationships do
    belongs_to :resident, Rescord.Residents.Resident do
      allow_nil? false
      public? true
      temporal_keys {:valid_at, :valid_at}
    end
  end
end
