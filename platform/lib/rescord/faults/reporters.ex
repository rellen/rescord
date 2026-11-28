defmodule Rescord.Faults.Reporters do
  @moduledoc """
  The reporters of faults that this version of Rescord knows (ADR 0125).
  A new one is a module of `Rescord.Faults.Reporter` and a line here.
  """

  @all [Rescord.Faults.Reporters.Store, Rescord.Faults.Reporters.Sentry]

  @doc "Each reporter, in the order of the page."
  @spec all() :: [module]
  def all, do: @all

  @doc "The keys of the reporters, for the settings."
  @spec keys() :: [atom]
  def keys, do: [:store, :sentry]

  @doc "The reporter with this key, or `nil`."
  @spec find(atom) :: module | nil
  def find(key), do: Enum.find(@all, &(&1.key() == key))
end
