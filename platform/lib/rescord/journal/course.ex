defmodule Rescord.Journal.Course do
  @moduledoc """
  Whether a prescription is a short course or long-term (issue 44, ADR
  0132): a fixed list (ADR 0025).

    * `short`: a course with a last day, such as ten days of antibiotics;
    * `long_term`: a medication with no planned last day, such as tablets
      for the thyroid for life.

  A prescription from before this list, or from a transfer copy of an
  earlier server, has none: "not said". The care check `open_courses`
  (`Rescord.Health.Checks.OpenCourses`) finds the short and the not said
  ones with no last day that began long ago.
  """

  use Ash.Type.Enum, values: [:short, :long_term]
end
