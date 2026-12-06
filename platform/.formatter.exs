[
  import_deps: [
    :ash_workflow,
    :ash_state_machine,
    :ash_oban,
    :oban,
    :oban_web,
    :ash_paper_trail,
    :ash_archival,
    :ash_authentication,
    :ash_boundary,
    :ash_rate_limiter,
    :ash_phoenix,
    :ash_postgres,
    :ash,
    :reactor,
    :ecto,
    :ecto_sql,
    :phoenix
  ],
  subdirectories: ["priv/*/migrations"],
  # Quokka rewrites the code after Spark and before the HTML formatter
  # (ADR 0147). `configs` sorts config/*.exs and moves its comments, and
  # `blocks` inverts a negated `if` with an `else`, which changes the branch
  # inside an Ash `expr/1` when a value is nil: both stay off.
  plugins: [Spark.Formatter, Quokka, Phoenix.LiveView.HTMLFormatter],
  quokka: [exclude: [:configs, :blocks]],
  inputs: ["*.{heex,ex,exs}", "{config,lib,test}/**/*.{heex,ex,exs}", "priv/*/seeds.exs"]
]
