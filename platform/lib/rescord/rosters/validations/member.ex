defmodule Rescord.Rosters.Validations.Member do
  @moduledoc """
  The person whom a keeper of the roster puts on a shift is a member of the
  organisation now. The members are read as the actor.
  """

  use Ash.Resource.Validation

  @impl true
  def validate(changeset, _opts, context) do
    user_id = Ash.Changeset.get_argument(changeset, :user_id)

    case Rescord.Accounts.members(actor: context.actor, tenant: changeset.tenant) do
      {:ok, members} ->
        if Enum.any?(members, &(&1.user_id == user_id)),
          do: :ok,
          else: {:error, field: :user_id, message: "is not a member"}

      {:error, _error} ->
        {:error, field: :user_id, message: "is not a member"}
    end
  end
end
