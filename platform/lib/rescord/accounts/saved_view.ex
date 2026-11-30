defmodule Rescord.Accounts.SavedView do
  @moduledoc """
  The view of one list that one member keeps (issue 49, ADR 0137): the
  filters, the search, the sort and the size of a page with which the list
  opens for them, when they come from the menu or from a link with no
  filter. The row is in the schema of the organisation, so a view is of one
  list in one organisation by nature.

  `params` are the parameters of the address that Cinder writes for the
  list (ADR 0084), as strings. `:save` keeps only the names of `names/1`:
  never `page`, `day` or `view`. A value that is gone later, such as a
  retired species or a member who left, is ignored by Cinder, so a view
  never breaks a page.

  A view is a setting of one person, as `Rescord.Notifications.Preference`
  is: not temporal, no paper trail, no archive. A person reads and writes
  only their own rows, a root user too. The erasure of a member on request
  deletes their rows (ADR 0105).
  """

  use Rescord.Resource,
    domain: Rescord.Accounts,
    temporal?: false,
    archive?: false,
    paper_trail?: false,
    authorizers: [Ash.Policy.Authorizer]

  @type t :: %__MODULE__{}

  # The names of the address that a view of each list keeps: the filters of
  # the list, the search, the sort and the size of a page.
  @names %{
    residents: ~w(species_id sex status search sort page_size),
    tasks: ~w(who kind_id priority state search page_size)
  }

  @doc "The lists that have a view."
  @spec lists() :: [atom]
  def lists, do: Map.keys(@names)

  @doc "The names of the address that a view of `list` keeps."
  @spec names(atom) :: [String.t()]
  def names(list), do: Map.get(@names, list, [])

  @doc """
  The parameters of `params` that a view of `list` keeps: the names of
  `names/1`, each with a value that is text and not blank.
  """
  @spec keep(atom, map) :: %{String.t() => String.t()}
  def keep(list, params) when is_map(params) do
    names = names(list)

    for {name, value} <- params,
        is_binary(name),
        name in names,
        is_binary(value),
        String.trim(value) != "",
        into: %{},
        do: {name, value}
  end

  postgres do
    table "saved_views"
  end

  actions do
    defaults [:read]

    create :save do
      description "Keeps the view of one list of the actor: its filters, search, sort and page size"
      accept [:list, :params]
      upsert? true
      upsert_identity :one_list
      upsert_fields [:params, :updated_at]
      change Rescord.Accounts.Changes.SetUser
      change Rescord.Accounts.Changes.KeepViewNames
    end

    destroy :forget do
      description "The actor forgets their view of a list"
    end
  end

  # A view is of one person: no bypass for a root user.
  policies do
    policy always() do
      # The erasure of the person on request is the decision (ADR 0105).
      authorize_if signal_in(Rescord.Accounts.Signals, :member_erased)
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

    attribute :list, :atom do
      allow_nil? false
      public? true
      constraints one_of: [:residents, :tasks]
    end

    attribute :params, :map do
      allow_nil? false
      default %{}
      public? true
    end

    update_timestamp :updated_at, public?: true
  end

  # A person erased on request keeps no view (ADR 0105).
  signals_in do
    from Rescord.Accounts.Signals do
      on :member_erased, :forget_of_erased_member,
        action: :forget,
        get_by: [user_id: :user_id]
    end
  end

  identities do
    identity :one_list, [:user_id, :list]
  end
end
