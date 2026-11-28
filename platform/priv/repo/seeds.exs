# The seeds of a database of development (issue 51), which `mix setup` and
# `mix ecto.setup` run:
#
#   * a root user, root@example.org, when the database has none;
#   * the sample refuge of `Rescord.Seed`, wattle-creek, with the
#     administrator admin@example.org.
#
# When wattle-creek exists, the script says so and stops, so `mix setup`
# can run again. Sign in at /sign-in: the link is in /dev/mailbox.
# `mix rescord.seed` plants another sample with other flags.

case Rescord.Accounts.bootstrap_root("root@example.org") do
  {:ok, _user} -> IO.puts("The root user is root@example.org.")
  {:error, :root_exists} -> :ok
end

case Rescord.Seed.plant(short_name: "wattle-creek", admin: "admin@example.org") do
  {:ok, _seed} ->
    IO.puts("The sample refuge is at /o/wattle-creek. Sign in as admin@example.org.")

  {:error, :short_name_taken} ->
    IO.puts("The sample refuge wattle-creek is there already.")
end
