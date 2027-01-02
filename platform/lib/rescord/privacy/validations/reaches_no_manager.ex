defmodule Rescord.Privacy.Validations.ReachesNoManager do
  @moduledoc """
  Only a root user lets the months of the settings reach a former member
  who could change the members or work on privacy (ADR 0154).

  Only a root user erases such a person from a request
  (`Rescord.Privacy.erasable?/2`). The daily job pseudonymises with no
  request, so without this rule a person with the power `privacy` erases
  them with one field. `Rescord.Privacy.may_reach?/3` decides.
  """

  use Ash.Resource.Validation

  alias Rescord.Privacy

  @impl true
  def validate(changeset, _opts, %{actor: actor}) do
    old = changeset.data.pseudonymise_after_months
    new = Ash.Changeset.get_attribute(changeset, :pseudonymise_after_months)

    if Privacy.may_reach?(new, old, actor: actor, tenant: changeset.tenant),
      do: :ok,
      else:
        {:error,
         field: :pseudonymise_after_months,
         message:
           "reaches a former member who could change the members or work on privacy. Only a root user sets it, or makes it fewer"}
  end
end
