defmodule Rescord.Faults.Settings do
  @moduledoc """
  Where the faults of the server go (ADR 0125): one row for the whole
  server, which a root user sets at `/root/faults`. No setting of it is in
  the environment or in the application config (ADR 0068). A server with
  no row keeps its faults in its own database, and sends nothing.

  - `reporters`: the keys of the reporters that are on
    (`Rescord.Faults.Reporters`). `store` by default.
  - `keep_days`: how long the store keeps a fault that did not come back.
  - `alert?`: whether a new fault, or a resolved one that came back,
    alerts the root users who watch the server (`Rescord.Health.Watcher`).
  - `sentry_dsn`: the address of a receiver of the format of Sentry, with
    its key, encrypted with AshCloak in `Rescord.Vault`. `dsn_hint` is in
    the clear, so that the page names the host and decrypts nothing. Only
    `Rescord.Faults.Reporters.Sentry` decrypts it.

  In the shared schema, not temporal: a history row would keep each old
  address. Its paper trail leaves the encrypted address out, and the notes
  of each send and each test, which say nothing that a person did.
  """

  use Rescord.Resource,
    domain: Rescord.Faults,
    shared?: true,
    temporal?: false,
    archive?: false,
    extensions: [AshCloak],
    authorizers: [Ash.Policy.Authorizer]

  @type t :: %__MODULE__{}

  @results [:ok, :status, :unreachable, :sealed, :no_dsn]

  postgres do
    table "fault_settings"
    migration_defaults reporters: "[\"store\"]"
  end

  cloak do
    # A function, so that AshCloak asks for no vault of the package `cloak`.
    vault(fn _resource, _context -> Rescord.Vault end)
    attributes([:sentry_dsn])
    encrypt_nil?(false)
    on_decrypt({__MODULE__, :may_decrypt, []})
  end

  paper_trail do
    belongs_to_actor :user, Rescord.Accounts.User, domain: Rescord.Accounts
    # Without this line a version holds the encrypted address.
    ignore_attributes [:encrypted_sentry_dsn]
    # A send and a test write what they found: no person did it.
    ignore_actions [:note_send, :note_test]
  end

  actions do
    defaults [:read]

    create :start do
      description "The row of the server, at the first save of a root user"
      accept []
    end

    update :change do
      accept [:reporters, :keep_days, :alert?]
    end

    # The address has an action of its own, so that its version says
    # `set_dsn`, with the new hint and nothing else.
    update :set_dsn do
      require_atomic? false
      accept [:sentry_dsn]
      validate present(:sentry_dsn), message: "type the DSN"
      change Rescord.Faults.Changes.NoteDsn
    end

    update :forget_dsn do
      require_atomic? false
      change fn changeset, _context -> AshCloak.encrypt_and_set(changeset, :sentry_dsn, nil) end
      change set_attribute(:dsn_hint, nil)
    end

    update :note_send do
      description "Writes what a send found. Only the domain runs it"
      accept [:last_sent_at, :last_result, :last_status]
    end

    update :note_test do
      description "Writes what \"Send a test\" found. Only the domain runs it"
      accept [:tested_at, :test_result, :test_status]
    end
  end

  # Only a root user. The domain writes the notes of a send with no actor.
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

    # Each row has the same value here, so the identity allows one row.
    attribute :which, :atom do
      allow_nil? false
      default :settings
      writable? false
      constraints one_of: [:settings]
    end

    attribute :reporters, {:array, :atom} do
      allow_nil? false
      default [:store]
      public? true
      constraints items: [one_of: Rescord.Faults.Reporters.keys()]
      description "The reporters that are on"
    end

    attribute :alert?, :boolean do
      allow_nil? false
      default true
      public? true
      description "Whether a new fault, or one that came back, alerts the root users who watch"
    end

    attribute :keep_days, :integer do
      allow_nil? false
      default 30
      public? true
      constraints min: 1, max: 365
      description "How many days the store keeps a fault that did not come back"
    end

    # AshCloak takes this attribute away, and makes the attribute
    # `encrypted_sentry_dsn` and the calculation `sentry_dsn`.
    attribute :sentry_dsn, :string do
      sensitive? true
      constraints max_length: 500
    end

    attribute :dsn_hint, :string do
      public? true
      description "The host and the project of the DSN, with no key"
    end

    attribute :last_sent_at, :utc_datetime_usec do
      public? true
    end

    attribute :last_result, :atom do
      public? true
      constraints one_of: @results
    end

    attribute :last_status, :integer do
      public? true
    end

    attribute :tested_at, :utc_datetime_usec do
      public? true
    end

    attribute :test_result, :atom do
      public? true
      constraints one_of: @results
    end

    attribute :test_status, :integer do
      public? true
    end

    create_timestamp :inserted_at
    update_timestamp :updated_at
  end

  identities do
    identity :one_row, [:which]
  end

  @doc "What a send or a test can find."
  @spec results() :: [atom]
  def results, do: @results

  @doc """
  AshCloak asks this before each decryption. Only a call with the mark
  passes, and `Rescord.Faults.Reporters.Sentry` is the one module that
  writes it.
  """
  def may_decrypt(_resource, _records, _field, %{source_context: %{rescord_vault: :open}}),
    do: :ok

  def may_decrypt(_resource, _records, field, _context),
    do: {:error, Rescord.Vault.Sealed.exception(field: field)}
end
