defmodule Rescord.Accounts.Changes.KeepViewNames do
  @moduledoc """
  Keeps in the `params` of a saved view only the names that its list allows
  (`Rescord.Accounts.SavedView.names/1`), each with a value that is text,
  and refuses more than 20 names or a value of more than 200 characters
  (ADR 0115, ADR 0137). An empty value is no filter, and goes.
  """

  use Ash.Resource.Change

  @most_names 20
  @longest 200

  @impl true
  def change(changeset, _opts, _context) do
    list = Ash.Changeset.get_attribute(changeset, :list)
    params = Ash.Changeset.get_attribute(changeset, :params) || %{}

    cond do
      not is_map(params) ->
        Ash.Changeset.add_error(changeset, field: :params, message: "must be a map")

      map_size(params) > @most_names ->
        Ash.Changeset.add_error(changeset,
          field: :params,
          message: "can hold at most #{@most_names} names"
        )

      Enum.any?(params, fn {_name, value} ->
        is_binary(value) and String.length(value) > @longest
      end) ->
        Ash.Changeset.add_error(changeset,
          field: :params,
          message: "can hold a value of at most #{@longest} characters"
        )

      true ->
        Ash.Changeset.force_change_attribute(
          changeset,
          :params,
          Rescord.Accounts.SavedView.keep(list, params)
        )
    end
  end
end
