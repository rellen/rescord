defmodule Rescord.Rosters.Signals do
  @moduledoc """
  What the roster tells the other domains (ADR 0067, ADR 0139).

    * `:shift_changed` - a shift that people signed up for changed or was
      removed, and it took them off a day or moved their times.
      `Rescord.Notifications` listens in a job after the commit, and makes
      the notification `:roster` for each of those people who is a member
      then. The signal holds the id of the shift and the ids of the
      people, and nothing of its words.

  The roster cannot make a notification itself: the notifications use the
  roster for the reminders of a task for anybody, and Boundary holds no
  cycle. `mix ash.signals` prints what emits each signal and what listens
  to it.
  """

  use Ash.Signals

  signals do
    signal :shift_changed do
      description "A shift changed or was removed, and the people of `user_ids` signed up for it"
      argument :shift_id, :uuid, allow_nil?: false
      argument :user_ids, {:array, :uuid}, allow_nil?: false
    end
  end
end
