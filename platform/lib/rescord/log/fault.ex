defmodule Rescord.Log.Fault do
  @moduledoc """
  A fault, as a reporter of faults gets it (ADR 0125, issue 42).

  `Rescord.Log.failure/4` makes one for a failure that the code reports,
  and `from_crash/3` makes one from the `crash_reason` of a crash report.
  Each field is safe to keep and to send: no field holds the message of an
  error, an argument of a call, a parameter of a request, an address or a
  name. The `reason` is the text of `Rescord.Log.reason/1`, and a frame
  names a module, a function, its arity, a file and a line.

  The `fingerprint` groups the faults that are the same fault: the place in
  the code and the kind of the error, never the words, which can hold an id
  or a count.

  `Rescord.Faults.Handler` adds the id of the organisation and of the
  request, and the `route`: the template of the route of the request or
  the page, such as `/o/:organisation/residents/:id`, never its path or
  its query string. `count` is how many times the fault came since the
  last report of it: more than 1 when `Rescord.Faults.Collector` held some
  back.
  """

  @enforce_keys [:level, :fingerprint, :site, :kind, :reason, :words]
  defstruct [
    :level,
    :fingerprint,
    :site,
    :kind,
    :reason,
    :words,
    :at,
    :organisation,
    :request_id,
    :route,
    source: :code,
    frames: [],
    count: 1
  ]

  @type frame :: %{
          module: String.t(),
          function: String.t(),
          file: String.t() | nil,
          line: non_neg_integer | nil
        }

  @type t :: %__MODULE__{
          level: :warning | :error,
          fingerprint: String.t(),
          site: String.t(),
          kind: String.t(),
          reason: String.t(),
          words: String.t(),
          at: DateTime.t() | nil,
          organisation: String.t() | nil,
          request_id: String.t() | nil,
          route: String.t() | nil,
          source: :code | :crash,
          frames: [frame],
          count: pos_integer
        }

  @frames 20

  @doc """
  A fault that the code reports at `site`, such as
  `"Rescord.Tasks.generate/2"`, with the words of the line.
  """
  @spec new(:warning | :error, String.t(), term, String.t(), Exception.stacktrace()) :: t
  def new(level, words, error, site, stacktrace \\ []) when level in [:warning, :error] do
    kind = kind(error)

    %__MODULE__{
      level: level,
      fingerprint: fingerprint(site, kind),
      site: site,
      kind: kind,
      reason: Rescord.Log.reason(error),
      words: words,
      at: DateTime.utc_now(),
      source: :code,
      frames: frames(stacktrace)
    }
  end

  @doc """
  A fault from a crash report: the exception or the reason of the exit, and
  its stack trace. The words name what crashed, never what the process held.
  """
  @spec from_crash(:warning | :error, term, Exception.stacktrace()) :: t
  def from_crash(level, reason, stacktrace) do
    level = if level == :warning, do: :warning, else: :error
    frames = frames(stacktrace)
    kind = kind(reason)
    site = site(frames)

    %__MODULE__{
      level: level,
      fingerprint: fingerprint(site, kind),
      site: site,
      kind: kind,
      reason: Rescord.Log.reason(reason),
      words: "A process crashed in #{site}",
      at: DateTime.utc_now(),
      source: :crash,
      frames: frames
    }
  end

  @doc """
  The kind of an error: the module of an exception or a struct, an atom as
  it is, or the atom that tags a tuple. Each other value gives its shape.

      iex> Rescord.Log.Fault.kind({:status, 503})
      ":status"
  """
  @spec kind(term) :: String.t()
  def kind(%module{}), do: inspect(module)
  def kind(atom) when is_atom(atom), do: inspect(atom)
  def kind(tuple) when is_tuple(tuple) and is_atom(elem(tuple, 0)), do: inspect(elem(tuple, 0))
  def kind(other), do: Shoddy.Terms.shape(other)

  @doc "The frames of a stack trace, with no argument of a call."
  @spec frames(Exception.stacktrace() | term) :: [frame]
  def frames(stacktrace) when is_list(stacktrace) do
    stacktrace
    |> Enum.take(@frames)
    |> Enum.flat_map(fn
      {module, function, arguments, location} when is_atom(module) and is_atom(function) ->
        arity = if is_list(arguments), do: length(arguments), else: arguments

        [
          %{
            module: inspect(module),
            function: "#{function}/#{arity}",
            file: location |> Keyword.get(:file) |> file(),
            line: Keyword.get(location, :line)
          }
        ]

      _other ->
        []
    end)
  end

  def frames(_none), do: []

  defp file(nil), do: nil
  defp file(file), do: List.to_string(file)

  # The first frame of Rescord, or the first frame, names where a crash was.
  defp site(frames) do
    frame =
      Enum.find(frames, List.first(frames), fn %{module: module} ->
        module == "Rescord" or String.starts_with?(module, ["Rescord.", "RescordWeb"])
      end)

    case frame do
      %{module: module, function: function} -> "#{module}.#{function}"
      nil -> "unknown"
    end
  end

  defp fingerprint(site, kind) do
    :sha256
    |> :crypto.hash([site, 0, kind])
    |> binary_part(0, 12)
    |> Base.encode16(case: :lower)
  end
end
