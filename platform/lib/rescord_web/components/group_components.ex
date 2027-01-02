defmodule RescordWeb.GroupComponents do
  @moduledoc """
  The parts of the pages of the groups (ADR 0028 and ADR 0037): the table of
  the groups, the members of a group, and the forms that shape a group.
  """

  use RescordWeb, :html

  alias Rescord.Residents

  @doc "The groups, each with how its members are related, its kind and its size."
  attr :groups, :any, required: true
  attr :organisation, :any, required: true

  def groups_table(assigns) do
    ~H"""
    <div role="region" tabindex="0" aria-label="The table of the groups">
      <table>
        <thead>
          <tr>
            <th scope="col">Group</th>
            <th scope="col">How they are related</th>
            <th scope="col">Kind</th>
            <th scope="col">Residents</th>
          </tr>
        </thead>
        <tbody>
          <tr :for={group <- @groups}>
            <td>
              <.link navigate={~p"/o/#{@organisation.short_name}/groups/#{group.id}"}>
                {Residents.group_name(group)}
              </.link>
            </td>
            <td data-label="How they are related">
              {Residents.words(group) || "No relation is recorded"}
            </td>
            <td data-label="Kind">{if group.kind, do: group.kind.label, else: "Not recorded"}</td>
            <td data-label="Residents">{RescordWeb.Locale.number(length(group.members))}</td>
          </tr>
        </tbody>
      </table>
    </div>
    """
  end

  @doc "The form of a new group, with its first members."
  attr :form, :any, required: true
  attr :kinds, :any, required: true
  attr :residents, :any, required: true

  def new_group(assigns) do
    ~H"""
    <details id="new-group">
      <summary data-shortcut="n" aria-keyshortcuts="n"><.icon name="plus" /> New group</summary>
      <.form for={@form} id="group" phx-change={Drafts.event(:form)} phx-submit="form">
        <.input field={@form[:name]} type="text" label="Name, if the group has one" maxlength="80" />
        <.input
          field={@form[:kind_id]}
          type="select"
          label="Kind"
          prompt="Not recorded"
          options={@kinds}
        />
        <fieldset>
          <legend>Residents in the group</legend>
          <p :if={@residents == []}>There is no resident yet.</p>
          <label :for={{name, id} <- @residents}>
            <input type="checkbox" name="group[resident_ids][]" value={id} />
            {name}
          </label>
        </fieldset>
        <footer><.button type="submit">Add the group</.button></footer>
      </.form>
    </details>
    """
  end

  @doc "The form that changes the name, the kind and the words of a group."
  attr :form, :any, required: true
  attr :kinds, :any, required: true

  def group_form(assigns) do
    ~H"""
    <details id="change-group">
      <summary><.icon name="pencil" /> Change the group</summary>
      <.form for={@form} id="group" phx-change={Drafts.event(:form)} phx-submit="revise">
        <.input
          field={@form[:name]}
          type="text"
          label="Name, if the group has one"
          maxlength="80"
        />
        <.input
          field={@form[:kind_id]}
          type="select"
          label="Kind"
          prompt="Not recorded"
          options={@kinds}
        />
        <.input
          field={@form[:description]}
          type="text"
          label="How they are related"
          hint="In your words. Leave it empty, and Rescord writes it from their parents and families."
          maxlength="200"
        />
        <footer><.button type="submit">Save the group</.button></footer>
      </.form>
    </details>
    """
  end

  @doc "The facts of a group, and where it lives."
  attr :group, :any, required: true
  attr :home, :any, required: true
  attr :organisation, :any, required: true
  attr :role, :any, required: true
  attr :form, :any, required: true
  attr :kinds, :any, required: true

  def about_group(assigns) do
    ~H"""
    <section aria-labelledby="about-heading">
      <h2 id="about-heading">About</h2>
      <.list>
        <:item title="Kind">{if @group.kind, do: @group.kind.label, else: "Not recorded"}</:item>
        <:item title="Lives in">
          <.link
            :if={@home}
            navigate={~p"/o/#{@organisation.short_name}/housing/#{@home.location_id}"}
          >{@home.location.name}</.link>
          <span :if={is_nil(@home)}>No location in the housing yet</span>
        </:item>
        <:item title="How they are related">
          {Residents.words(@group) || "No relation is recorded"}
          <small :if={@group.description}>(the words of a member)</small>
        </:item>
      </.list>

      <.group_form :if={can?(@role, :group, :revise)} form={@form} kinds={@kinds} />
    </section>
    """
  end

  @doc "The form that takes a member out of a group, at the time that it left."
  attr :member, :any, required: true

  def leave_form(assigns) do
    ~H"""
    <.confirm
      id={"leave-details-#{@member.id}"}
      summary="Take out"
      label={"Take out #{@member.resident.name || "the resident with no name"}"}
      icon="minus"
    >
      <p>The resident leaves the group. The group stays.</p>
      <form id={"leave-#{@member.id}"} phx-submit="leave">
        <input type="hidden" name="member_id" value={@member.id} />
        <.input
          id={"leave-#{@member.id}-at"}
          name="leave[at]"
          type="datetime-local"
          label={"When #{@member.resident.name || "the resident with no name"} left the group, if not now"}
          value=""
        />
        <footer>
          <.button type="submit" variant="danger">
            Take {@member.resident.name || "the resident with no name"} out of the group
          </.button>
        </footer>
      </form>
    </.confirm>
    """
  end

  @doc "A member of a group, with the form that takes it out."
  attr :organisation, :any, required: true
  attr :member, :any, required: true
  attr :role, :any, required: true

  def member_item(assigns) do
    ~H"""
    <li>
      <.link navigate={~p"/o/#{@organisation.short_name}/residents/#{@member.resident_id}"}>
        {@member.resident.name || "A resident with no name"}
      </.link>
      <.leave_form :if={can?(@role, :group_member, :leave)} member={@member} />
    </li>
    """
  end

  @doc "The form that adds a resident to a group, at the time that it joined."
  attr :join_form, :any, required: true
  attr :others, :any, required: true

  def join_form(assigns) do
    ~H"""
    <details id="add-member">
      <summary><.icon name="plus" /> Add a resident</summary>
      <.form for={@join_form} id="member" phx-change={Drafts.event(:join_form)} phx-submit="join">
        <.input
          field={@join_form[:resident_id]}
          type="select"
          label="Resident"
          prompt="Choose"
          options={@others}
          required
        />
        <.input
          field={@join_form[:at]}
          type="datetime-local"
          label="When it joined the group, if not now"
        />
        <footer><.button type="submit">Add to the group</.button></footer>
      </.form>
    </details>
    """
  end

  @doc "The members of a group."
  attr :group, :any, required: true
  attr :organisation, :any, required: true
  attr :role, :any, required: true
  attr :others, :any, required: true
  attr :join_form, :any, required: true

  def group_members(assigns) do
    ~H"""
    <section aria-labelledby="members-heading">
      <h2 id="members-heading">Residents in the group</h2>
      <p :if={@group.members == []}>The group has no resident yet.</p>
      <ul :if={@group.members != []}>
        <.member_item
          :for={member <- @group.members}
          organisation={@organisation}
          member={member}
          role={@role}
        />
      </ul>

      <.join_form
        :if={can?(@role, :group_member, :join) and @others != []}
        join_form={@join_form}
        others={@others}
      />
    </section>
    """
  end

  attr :group, :map, required: true
  attr :home, :any, required: true, doc: "the placement of the group, or `nil`"

  attr :loses_home, :list,
    required: true,
    doc: "the names of the residents that have no location when the group closes"

  @doc "The closing of a group, and what ends with it."
  def close_group(assigns) do
    ~H"""
    <.confirm id="close-group" summary="Close this group" icon="no-symbol">
      <p>
        Close a group that is no more. Its history stays, and no page opens it again. A task or a
        routine for the group stays, and names no group any more.
      </p>
      <p :if={@home} id="close-group-home">
        The group lives in {@home.location.name}, and that ends too.
        <span :if={@loses_home != []}>
          {RescordWeb.Locale.list(@loses_home)} {if match?([_one], @loses_home),
            do: "has no other location. Give it",
            else: "have no other location. Give each"} one on the housing page.
        </span>
      </p>
      <.button variant="danger" phx-click="close">
        Close the group {Residents.group_name(@group)}
      </.button>
    </.confirm>
    """
  end

  attr :group, :map, required: true
  attr :home, :any, required: true
  attr :loses_home, :list, required: true

  @doc "The part of the page that closes a group."
  def close_group_section(assigns) do
    ~H"""
    <section aria-labelledby="close-heading">
      <h2 id="close-heading">Close</h2>
      <.close_group group={@group} home={@home} loses_home={@loses_home} />
    </section>
    """
  end

  def can?(role, subject, action), do: Residents.role_can?(role, subject, action)
end
