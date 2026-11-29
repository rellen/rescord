defmodule RescordWeb.Features.ReadmePicturesTest do
  @moduledoc """
  Makes the pictures of `README.md` (issue 52): the first page of the
  sample refuge (issue 51), in the light and in the dark scheme, into
  `docs/images/`.

  The test has the tag `:pictures`, which `mix test` leaves out, because
  it writes files of the repository. Make the pictures again with
  `mix test --only pictures`, after a change to the first page, and commit
  them. The sample has the dates of the day of the run.

  The test creates an organisation, so it does not run beside others.
  """

  use RescordWeb.FeatureCase, async: false, pictures: true
  use RescordWeb.Roles, browser: true

  @images Path.expand("../../../../docs/images", __DIR__)

  for scheme <- [:light, :dark] do
    @tag browser_context_opts: [
           viewport: %{width: 1280, height: 800},
           device_scale_factor: 2.0,
           color_scheme: scheme
         ]
    test "the first page of the sample refuge in the #{scheme} scheme", %{conn: session} do
      Rescord.Seed.plant!(short_name: "wattle-creek", admin: "admin@example.org")
      file = "sample-refuge-#{unquote(scheme)}.png"

      session
      |> sign_in_with_link("admin@example.org")
      |> visit("/o/wattle-creek")
      |> assert_has(main() |> heading(level: 1), text: "Wattle Creek Animal Rescue (sample)")
      |> assert_connected()
      |> PhoenixTest.Playwright.screenshot(file, full_page: false)

      screenshots = PhoenixTest.Playwright.Config.global(:screenshot_dir)
      File.mkdir_p!(@images)
      File.rename!(Path.join(screenshots, file), Path.join(@images, file))
    end
  end
end
