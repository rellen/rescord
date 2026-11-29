defmodule RescordWeb.SamplePagesTest do
  @moduledoc """
  Holds the sample refuge (issue 51) on the pages: its administrator signs
  in and opens the first page, a resident, the tasks, the care calendar and
  the stock, and each page shows its records with no error.

  The test creates an organisation, so it does not run beside others.
  """

  use RescordWeb.ConnCase, async: false
  use RescordWeb.Roles

  import Rescord.AccountsFixtures, only: [sign_in: 2]

  test "the administrator of the sample opens its pages", %{conn: conn} do
    seed = Rescord.Seed.plant!(short_name: "wattle-creek", admin: "admin@example.org")
    base = "/o/wattle-creek"
    biscuit = seed.residents["Biscuit"]

    conn = sign_in(conn, seed.members.administrator)

    conn
    |> visit(base)
    |> assert_has(heading("Wattle Creek Animal Rescue (sample)"))

    conn
    |> visit("#{base}/residents/#{biscuit.id}")
    |> assert_has(heading("Biscuit"))
    |> assert_has("main", text: "Goat herd")

    conn
    |> visit("#{base}/tasks")
    |> assert_has("main", text: "Feed the goats")

    conn
    |> visit("#{base}/insights/care")
    |> assert_has(region("Tasks done on time"))

    conn
    |> visit("#{base}/inventory")
    |> assert_has("main", text: "Lucerne hay")
    |> assert_has("main", text: "Meloxicam oral suspension")
  end
end
