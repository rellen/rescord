defmodule Mix.Tasks.Rescord.Seed do
  @shortdoc "Plants the sample refuge, with made-up records and a history"

  @moduledoc """
  Plants the sample refuge of `Rescord.Seed` (issue 51) in the database of
  this environment: made-up residents, housing, tasks, a journal, stock,
  expenses and comments, with a history of some weeks.

      mix rescord.seed
      mix rescord.seed --short-name demo-2 --admin you@example.org --time-zone Europe/London

  ## The flags

    * `--short-name NAME` - the short name of the organisation,
      `wattle-creek` by default. A short name that exists is refused, with
      the status 1;
    * `--admin ADDRESS` - the address of the administrator,
      `admin@example.org` by default: a user who exists, or a new one;
    * `--name NAME` - the name of the organisation;
    * `--time-zone ZONE` - `Australia/Brisbane` by default;
    * `--locale TAG` - `en-AU` by default;
    * `--no-history` - the records of today alone.

  Sign in at `/sign-in` with the address of the administrator. In
  development the link is in `/dev/mailbox`.
  """

  use Mix.Task

  use Boundary, top_level?: true, deps: [Rescord.Seed]

  @requirements ["app.start"]

  @switches [
    short_name: :string,
    admin: :string,
    name: :string,
    time_zone: :string,
    locale: :string,
    history: :boolean
  ]

  @impl Mix.Task
  def run(args) do
    {flags, rest, invalid} = OptionParser.parse(args, strict: @switches)

    if rest != [] or invalid != [] do
      Mix.raise("mix rescord.seed takes only flags: mix help rescord.seed lists them.")
    end

    short_name = flags[:short_name] || "wattle-creek"
    admin = flags[:admin] || "admin@example.org"

    options =
      [short_name: short_name, admin: admin]
      |> put(:name, flags[:name])
      |> put(:time_zone, flags[:time_zone])
      |> put(:locale, flags[:locale])
      |> put(:history, flags[:history])

    case Rescord.Seed.plant(options) do
      {:ok, _seed} ->
        Mix.shell().info("""
        The sample refuge is at /o/#{short_name}.
        Sign in at /sign-in as #{admin}: in development the link is in /dev/mailbox.\
        """)

      {:error, :short_name_taken} ->
        Mix.shell().error(
          "An organisation has the short name #{short_name} already. " <>
            "Choose another with --short-name, such as --short-name #{short_name}-2."
        )

        exit({:shutdown, 1})
    end
  end

  defp put(options, _key, nil), do: options
  defp put(options, key, value), do: Keyword.put(options, key, value)
end
