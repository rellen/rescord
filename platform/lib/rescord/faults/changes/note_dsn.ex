defmodule Rescord.Faults.Changes.NoteDsn do
  @moduledoc """
  Holds a new DSN to the rules of `Rescord.Faults.Dsn`, and writes its
  hint: the host and the project, with no key, in the clear, so that the
  page names where the faults go and decrypts nothing.

  It reads the argument `sentry_dsn` while the changeset is built. AshCloak
  encrypts the argument in a hook before the action.
  """

  use Ash.Resource.Change

  alias Rescord.Faults.Dsn

  @impl true
  def change(changeset, _opts, _context) do
    case Ash.Changeset.fetch_argument(changeset, :sentry_dsn) do
      {:ok, dsn} when is_binary(dsn) and dsn != "" ->
        case Dsn.parse(dsn) do
          {:ok, %{hint: hint}} ->
            Ash.Changeset.force_change_attribute(changeset, :dsn_hint, hint)

          {:error, words} ->
            Ash.Changeset.add_error(changeset, field: :sentry_dsn, message: words)
        end

      _none ->
        changeset
    end
  end
end
