defmodule Rescord.Rosters.Changes.SetUser do
  @moduledoc """
  Puts the actor on the shift of a sign-up: a person signs up only
  themselves. With no actor it does nothing, and the policy refuses.
  """

  use Ash.Resource.Change

  @impl true
  def change(changeset, _opts, %{actor: %{id: id}}),
    do: Ash.Changeset.force_change_attribute(changeset, :user_id, id)

  def change(changeset, _opts, _context), do: changeset
end
