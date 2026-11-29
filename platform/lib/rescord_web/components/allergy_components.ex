defmodule RescordWeb.AllergyComponents do
  @moduledoc """
  The parts that show the allergies and the reactions of a resident
  (ADR 0133): the section of the page of a resident with its forms, the
  short list where a person gives medication, and the warning when a word
  of an allergy is in the words of a medication.

  An allergy here is a `Rescord.Journal.Allergy`.
  """

  use RescordWeb, :html

  alias RescordWeb.{JournalWords, ResidentWords}

  @categories [:medication, :vaccine, :food, :environment, :other]
  @certainties [:suspected, :confirmed, :ruled_out]

  @doc "What a resident reacts to, in a word."
  def category(:medication), do: "Medication"
  def category(:vaccine), do: "Vaccine"
  def category(:food), do: "Food"
  def category(:environment), do: "Surroundings"
  def category(:other), do: "Other"

  @doc """
  One allergy in one line, after its substance: `food · Swollen face
  within an hour · suspected · last on 3 May 2026`.
  """
  def line(allergy) do
    [
      String.downcase(category(allergy.category)),
      allergy.reaction,
      allergy.certainty != :confirmed &&
        String.downcase(JournalWords.certainty(allergy.certainty)),
      allergy.last_reacted_on && "last on #{ResidentWords.date(allergy.last_reacted_on)}"
    ]
    |> Enum.reject(&(&1 in [nil, false, ""]))
    |> Enum.join(" · ")
  end

  @doc """
  The section of the allergies on the page of a resident: the ones that
  are not ruled out, severe first, the ruled-out ones in a closed part,
  and the forms for a person who can write the journal.
  """
  attr :allergies, :list, required: true
  attr :resident, :any, required: true
  attr :today, :any, required: true
  attr :can_record?, :boolean, required: true
  attr :can_remove?, :boolean, required: true
  attr :drafts, :map, default: %{}

  def resident_allergies(assigns) do
    {known, ruled_out} = Enum.split_with(assigns.allergies, &(&1.certainty != :ruled_out))
    assigns = assign(assigns, known: known, ruled_out: ruled_out)

    ~H"""
    <section aria-labelledby="allergies-heading">
      <h2 id="allergies-heading">Allergies and reactions</h2>
      <p :if={@known == []}>None known.</p>
      <ul :if={@known != []} id="allergies-now" aria-label="Allergies and reactions now">
        <.allergy_item
          :for={allergy <- @known}
          allergy={allergy}
          today={@today}
          can_record?={@can_record?}
          can_remove?={@can_remove?}
          drafts={@drafts}
        />
      </ul>
      <details :if={@ruled_out != []} id="allergies-ruled-out">
        <summary>{JournalWords.count(length(@ruled_out), "ruled-out allergy")}</summary>
        <ul aria-label="Ruled-out allergies">
          <.allergy_item
            :for={allergy <- @ruled_out}
            allergy={allergy}
            today={@today}
            can_record?={@can_record?}
            can_remove?={@can_remove?}
            drafts={@drafts}
          />
        </ul>
      </details>
      <details :if={@can_record?} id="new-allergy">
        <summary><.icon name="plus" /> New allergy or reaction</summary>
        <.allergy_form id="allergy-form" submit="record_allergy" today={@today} drafts={@drafts}>
          <:footer><.button type="submit">Record the allergy</.button></:footer>
        </.allergy_form>
      </details>
    </section>
    """
  end

  attr :allergy, :any, required: true
  attr :today, :any, required: true
  attr :can_record?, :boolean, required: true
  attr :can_remove?, :boolean, required: true
  attr :drafts, :map, required: true

  defp allergy_item(assigns) do
    ~H"""
    <li id={"allergy-#{@allergy.id}"}>
      <strong>{@allergy.substance}</strong>
      <.state :if={@allergy.severe and @allergy.certainty != :ruled_out} kind="alert">
        Severe
      </.state>
      <small>{line(@allergy)}</small>
      <details :if={@can_record?} id={"change-allergy-details-#{@allergy.id}"}>
        <summary><.icon name="pencil" /> Change</summary>
        <.allergy_form
          id={"change-allergy-#{@allergy.id}"}
          submit="revise_allergy"
          allergy={@allergy}
          today={@today}
          drafts={@drafts}
        >
          <:footer><.button type="submit">Save the allergy</.button></:footer>
        </.allergy_form>
      </details>
      <.confirm
        :if={@can_remove?}
        id={"remove-allergy-#{@allergy.id}"}
        summary="Remove"
        label={"Remove the allergy #{@allergy.substance}"}
      >
        <p>
          Remove an allergy only when somebody recorded it by mistake. For one that the resident
          does not have, choose Ruled out: it stays as history.
        </p>
        <.button
          variant="danger"
          phx-click="remove_allergy"
          phx-value-id={@allergy.id}
        >
          Remove the allergy {@allergy.substance}
        </.button>
      </.confirm>
    </li>
    """
  end

  attr :id, :string, required: true
  attr :submit, :string, required: true
  attr :allergy, :any, default: nil
  attr :today, :any, required: true
  attr :drafts, :map, required: true
  slot :footer, required: true

  defp allergy_form(assigns) do
    ~H"""
    <form id={@id} phx-change={Drafts.event(@id)} phx-submit={@submit}>
      <input :if={@allergy} type="hidden" name="allergy_id" value={@allergy.id} />
      <.input
        id={"#{@id}-substance"}
        name="allergy[substance]"
        type="text"
        label="What the resident reacts to"
        value={value(@drafts, @id, "substance", @allergy && @allergy.substance)}
        maxlength="120"
        required
        hint="A medication, a vaccine, a food or a thing: Amoxicillin, Chicken, Flea collar."
      />
      <.input
        id={"#{@id}-category"}
        name="allergy[category]"
        type="select"
        label="Kind"
        prompt="Choose"
        options={for c <- categories(), do: {category(c), Atom.to_string(c)}}
        value={value(@drafts, @id, "category", @allergy && Atom.to_string(@allergy.category))}
        required
      />
      <.input
        id={"#{@id}-reaction"}
        name="allergy[reaction]"
        type="text"
        label="The reaction"
        value={value(@drafts, @id, "reaction", @allergy && @allergy.reaction)}
        maxlength="200"
        hint="What happens, and how soon: Swollen face within an hour."
      />
      <.input
        id={"#{@id}-severe"}
        name="allergy[severe]"
        type="checkbox"
        label="Severe: it needed a vet at once"
        checked={@allergy && @allergy.severe}
      />
      <.input
        id={"#{@id}-certainty"}
        name="allergy[certainty]"
        type="select"
        label="How sure"
        options={for c <- certainties(), do: {JournalWords.certainty(c), Atom.to_string(c)}}
        value={
          value(
            @drafts,
            @id,
            "certainty",
            Atom.to_string((@allergy && @allergy.certainty) || :confirmed)
          )
        }
        hint="Ruled out for one that the resident does not have, or outgrew: it stays as history."
      />
      <.input
        id={"#{@id}-last-reacted-on"}
        name="allergy[last_reacted_on]"
        type="date"
        label="Last reaction, if known"
        value={
          value(
            @drafts,
            @id,
            "last_reacted_on",
            @allergy && @allergy.last_reacted_on && Date.to_iso8601(@allergy.last_reacted_on)
          )
        }
        max={Date.to_iso8601(@today)}
      />
      <footer>{render_slot(@footer)}</footer>
    </form>
    """
  end

  defp value(drafts, id, field, default),
    do: Drafts.value(drafts, id, ["allergy", field], default)

  defp categories, do: @categories
  defp certainties, do: @certainties

  @doc """
  The allergies of a resident where a person gives medication: each one
  that is not ruled out, as recorded facts, severe first. With none, it
  says "None known".
  """
  attr :allergies, :list, required: true
  attr :id, :string, required: true
  attr :name, :string, default: nil, doc: "the name of the resident, when the page has several"

  def allergy_facts(assigns) do
    assigns =
      assign(assigns, :known, Enum.reject(assigns.allergies, &(&1.certainty == :ruled_out)))

    ~H"""
    <aside id={@id} aria-labelledby={"#{@id}-title"} data-allergies>
      <p id={"#{@id}-title"}>
        <strong>
          {if @name, do: "Allergies and reactions of #{@name}", else: "Allergies and reactions"}
        </strong>
      </p>
      <p :if={@known == []}>None known.</p>
      <ul :if={@known != []}>
        <li :for={allergy <- @known}>
          <strong>{allergy.substance}</strong>
          <.state :if={allergy.severe} kind="alert">Severe</.state>
          <small>{line(allergy)}</small>
        </li>
      </ul>
    </aside>
    """
  end

  @doc """
  The warning when a word of an allergy is in the words of a medication
  (`Rescord.Journal.allergy_warnings/2`). It never stops a save, and says
  that it is a guess from the words.
  """
  attr :warnings, :list, required: true
  attr :id, :string, required: true

  def allergy_warning(assigns) do
    ~H"""
    <div :if={@warnings != []} id={@id} role="alert" data-allergy-warning>
      <p :for={allergy <- @warnings}>
        Allergy on record: {allergy.substance} ({String.downcase(
          JournalWords.certainty(allergy.certainty)
        )}). Rescord compared the words only. Check the medication yourself: no warning does not mean it is safe.
      </p>
    </div>
    """
  end

  @doc """
  The allergies of the resident of a medication task, in a row of the page
  of a day (ADR 0133): the substances, severe ones marked, and the warning
  when the medication may be about one. Nothing for a task with none.
  """
  attr :allergies, :any,
    required: true,
    doc: "a value of `Rescord.Journal.medication_allergies/1`, or nil"

  def task_allergies(%{allergies: nil} = assigns), do: ~H""

  def task_allergies(assigns) do
    ~H"""
    <small data-allergies>
      Allergies: {Enum.map_join(@allergies.allergies, ", ", &substance/1)}
    </small>
    <small :if={@allergies.warnings != []} data-allergy-warning>
      Allergy on record: {Enum.map_join(@allergies.warnings, ", ", & &1.substance)}. Rescord compared
      the words only. Check the medication yourself: no warning does not mean it is safe.
    </small>
    """
  end

  defp substance(%{severe: true} = allergy), do: "#{allergy.substance} (severe)"
  defp substance(allergy), do: allergy.substance
end
