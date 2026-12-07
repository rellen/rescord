defmodule Rescord.Privacy.UserColumnsTest do
  @moduledoc """
  Holds that each column of the database that can name a person has a
  decision for an erasure (ADR 0105, issue 31, section 13 step 2).

  The test reads the columns of a real organisation and of the shared
  schema, and picks the ones that are shaped as a person's: an id of a user
  or a member (`user_id`, `author_id`, `*_by_id`, `assignee_ids`, ...), and
  a word of a person (`email`, `contact`, `address`, `phone`). Each one must
  be in a list of this file, with what an erasure does to it. A new column
  of that shape fails the test until its author says what the erasure does
  with it, and writes the test of that in `Rescord.Privacy.ErasureTest`.

  Each test creates an organisation, so the tests do not run beside others
  (see `Rescord.Accounts.OrganisationTest`).
  """

  use Rescord.DataCase, async: false

  import Rescord.AccountsFixtures

  # A column that holds only an id of a user or of a member. An erasure
  # keeps the id: it holds no word of the person, because the email of the
  # account goes (and its versions), and each page then names the person
  # "Former member N" through `Rescord.Accounts.people/1`.
  @kept_ids ~w(
    calendar_feeds.member_id comments.author_id
    expense_receipts.author_id expenses.author_id expenses.decided_by_id
    expenses.payer_id expenses.reimbursed_by_id journal_attachments.author_id
    journal_entries.author_id photos.author_id privacy_requests.author_id
    privacy_requests.member_id stock_movements.author_id tasks.finished_by_id
    partnerships.answered_by_id partnerships.asked_by_id
    remote_partners.recorded_by_id transfers.answered_by_id transfers.sent_by_id
  )

  # A column that holds the id of the actor of the change (`belongs_to_actor`
  # of each resource): the same rule as a kept id, so one rule for each table.
  @actor_column "user_id"

  # Each other column of the shape of a person's, and what an erasure does.
  @decided %{
    "calendar_feeds.owner_id" =>
      "the erasure revokes the feeds of the person and blanks their names",
    "members.encrypted_held_email" =>
      "kept only until the end of the money period, then emptied by the daily job",
    "privacy_requests.encrypted_contact" => "goes when the request closes",
    "privacy_settings.contact_email" => "the contact of the organisation, not of a person",
    "privacy_settings.contact_name" => "the contact of the organisation, not of a person",
    "ruby_conversations.owner_id" => "the erasure deletes the conversations of the person",
    "ruby_messages.owner_id" => "the erasure deletes the messages of the person",
    "tasks.assignee_ids" => "the removal of the member takes the id out of the open tasks",
    "routines.assignee_ids" => "the removal of the member takes the id out of the routines",
    "expenses.paid_by" => "the words member or organisation, not a person",
    "suppliers.contact" => "a contact of a supplier, who is no member",
    "notification_settings.contact" => "the contact of the operator for push, not of a person",
    "privacy_instance_settings.operator_contact" => "the contact of the operator, not a member",
    "scan_settings.address" => "the address of the server of the scan, not a person",
    "oban_jobs.attempted_by" => "the names of the nodes of Oban, not a person",
    "tokens.subject" => "an erasure of the account deletes each token",
    "users.email" => "the erasure of the account empties it, and its versions"
  }

  test "each column that can name a person has a decision for an erasure" do
    root = root!()
    organisation = organisation!(root, "Wattle Creek")
    schema = "org_" <> organisation.id

    %{rows: rows} =
      Rescord.Repo.query!(
        """
        SELECT table_name, column_name
        FROM information_schema.columns
        WHERE table_schema IN ($1, 'public')
          AND (column_name ~ '(^|_)(user|author|payer|member|assignee|recipient|owner|requester|subject)s?(_id|_ids)?$'
               OR column_name ~ '_by(_id)?$'
               OR column_name LIKE '%email%' OR column_name LIKE '%contact%'
               OR column_name LIKE '%address%' OR column_name LIKE '%phone%')
          AND table_name NOT LIKE '%_versions'
          AND table_name <> 'schema_migrations'
        ORDER BY 1, 2
        """,
        [schema]
      )

    columns = for [table, column] <- rows, do: {table, column}
    assert columns != [], "the query found no column: has the schema changed?"

    unexplained =
      for {table, column} <- columns,
          column != @actor_column,
          name = "#{table}.#{column}",
          name not in @kept_ids and not Map.has_key?(@decided, name),
          do: name

    assert unexplained == [], """
    A column that can name a person has no decision for an erasure:

      #{Enum.join(unexplained, "\n  ")}

    Say what an erasure does with it: add it to @kept_ids when it holds only an
    id, or to @decided with the reason, and test what the erasure does in
    Rescord.Privacy.ErasureTest.
    """
  end

  test "each decision is for a column that is there" do
    root = root!()
    organisation = organisation!(root, "Wattle Creek")
    schema = "org_" <> organisation.id

    %{rows: rows} =
      Rescord.Repo.query!(
        """
        SELECT table_name || '.' || column_name
        FROM information_schema.columns
        WHERE table_schema IN ($1, 'public')
        """,
        [schema]
      )

    existing = MapSet.new(rows, fn [name] -> name end)
    decided = @kept_ids ++ Map.keys(@decided)

    assert for(name <- decided, not MapSet.member?(existing, name), do: name) == [],
           "a decision names a column that is gone: take it out of the list"
  end
end
