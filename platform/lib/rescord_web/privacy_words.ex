defmodule RescordWeb.PrivacyWords do
  @moduledoc """
  The words of the requests to erase data and of the settings of privacy
  (ADR 0105).
  """

  alias RescordWeb.Locale

  @doc """
  The days until a request is due, in words.

      iex> RescordWeb.PrivacyWords.days_left(3)
      "3 days left"
      iex> RescordWeb.PrivacyWords.days_left(1)
      "1 day left"
      iex> RescordWeb.PrivacyWords.days_left(0)
      "Due today"
      iex> RescordWeb.PrivacyWords.days_left(-2)
      "2 days overdue"
  """
  @spec days_left(integer) :: String.t()
  def days_left(0), do: "Due today"
  def days_left(days) when days > 0, do: "#{Locale.count(days, "day", "days")} left"
  def days_left(days), do: "#{Locale.count(-days, "day", "days")} overdue"

  @ways [
    own_page: "From their own page",
    email: "By email",
    letter: "By letter",
    in_person: "In person",
    account: "Erasure of the account",
    automatic: "After the months of the settings"
  ]

  @doc "How a request came, in words."
  @spec how(atom) :: String.t()
  def how(way), do: Keyword.fetch!(@ways, way)

  @doc "The ways that a person records a request, for a select."
  @spec way_options() :: [{String.t(), String.t()}]
  def way_options,
    do:
      for(
        {way, words} <- Keyword.take(@ways, [:email, :letter, :in_person]),
        do: {words, to_string(way)}
      )

  @doc """
  The button that saves settings that take people or requests with them
  (`Rescord.Privacy.reached_by/3`), with how many.

      iex> RescordWeb.PrivacyWords.save_and(2, 0)
      "Save, and pseudonymise 2 former members"
      iex> RescordWeb.PrivacyWords.save_and(1, 3)
      "Save, pseudonymise 1 former member and delete 3 closed requests"
  """
  @spec save_and(non_neg_integer, non_neg_integer) :: String.t()
  def save_and(people, 0), do: "Save, and " <> pseudonymise(people)
  def save_and(0, requests), do: "Save, and " <> delete(requests)

  def save_and(people, requests),
    do: "Save, " <> pseudonymise(people) <> " and " <> delete(requests)

  defp pseudonymise(people),
    do: "pseudonymise " <> Locale.count(people, "former member", "former members")

  defp delete(requests),
    do: "delete " <> Locale.count(requests, "closed request", "closed requests")

  @doc "The state of a request, in words, with the kind of its badge."
  @spec state(atom) :: {String.t(), String.t()}
  def state(:received), do: {"Waits", "info"}
  def state(:done), do: {"Erased", "ok"}
  def state(:refused), do: {"Refused", "alert"}
  def state(:withdrawn), do: {"Withdrawn", "info"}
end
