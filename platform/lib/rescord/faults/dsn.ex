defmodule Rescord.Faults.Dsn do
  @moduledoc """
  Reads a DSN of the format of Sentry (ADR 0125), which Sentry, GlitchTip
  and other receivers of the envelope give:
  `https://<key>@<host>[:<port>][/<path>]/<project>`.

  It gives the address of the envelopes, `https://<host>/<path>/api/<project>/envelope/`,
  the key, and a hint for the page with the host and the project and no
  key. A DSN goes only to `https://`, or to this machine with `http://`,
  so that nobody on the way reads the key and the faults.
  """

  @type t :: %{url: String.t(), key: String.t(), hint: String.t()}

  @doc """
  The parts of a DSN, or the problem as words.

      iex> {:ok, dsn} = Rescord.Faults.Dsn.parse("https://abc123@faults.example.org/42")
      iex> {dsn.url, dsn.key, dsn.hint}
      {"https://faults.example.org/api/42/envelope/", "abc123", "faults.example.org, project 42"}
  """
  @spec parse(String.t()) :: {:ok, t} | {:error, String.t()}
  def parse(dsn) when is_binary(dsn) do
    with {:ok, %URI{scheme: scheme, host: host, userinfo: userinfo, path: path} = uri}
         when scheme in ["http", "https"] and is_binary(host) and host != "" <-
           URI.new(String.trim(dsn)),
         {:ok, key} <- key(userinfo),
         {:ok, prefix, project} <- project(path),
         :ok <- secure(scheme, host) do
      base = %URI{scheme: scheme, host: host, port: uri.port}

      {:ok,
       %{
         url: URI.to_string(%URI{base | path: "#{prefix}/api/#{project}/envelope/"}),
         key: key,
         hint: "#{host_and_port(uri)}, project #{project}"
       }}
    else
      {:error, words} -> {:error, words}
      _other -> {:error, "give a DSN such as https://key@host/1"}
    end
  end

  def parse(_other), do: {:error, "give a DSN such as https://key@host/1"}

  defp key(userinfo) when is_binary(userinfo) do
    case userinfo |> String.split(":", parts: 2) |> hd() do
      "" -> {:error, "the DSN has no key before the @"}
      key -> {:ok, key}
    end
  end

  defp key(nil), do: {:error, "the DSN has no key before the @"}

  # The last part of the path is the project, a number; what is before it
  # is the path of a receiver behind a prefix.
  defp project(path) when is_binary(path) do
    parts = String.split(path, "/", trim: true)

    with [_ | _] <- parts,
         project = List.last(parts),
         true <- project =~ ~r/\A\d{1,20}\z/ do
      prefix = parts |> Enum.drop(-1) |> Enum.map_join(&("/" <> &1))
      {:ok, prefix, project}
    else
      _other -> {:error, "the DSN ends with no number of a project"}
    end
  end

  defp project(nil), do: {:error, "the DSN ends with no number of a project"}

  defp secure("https", _host), do: :ok

  defp secure("http", host) do
    if host in ["localhost", "127.0.0.1", "::1", "[::1]"],
      do: :ok,
      else: {:error, "a DSN goes only to an address with https://, or to this machine"}
  end

  defp host_and_port(%URI{host: host, port: port, scheme: scheme}) do
    if port == URI.default_port(scheme), do: host, else: "#{host}:#{port}"
  end
end
