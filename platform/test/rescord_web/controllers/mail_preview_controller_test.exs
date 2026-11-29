defmodule RescordWeb.MailPreviewControllerTest do
  @moduledoc """
  The pages that show each email to a developer (ADR 0070). The router has
  them with `dev_routes` alone, so the tests call the controller.
  """

  use RescordWeb.ConnCase, async: true
  use RescordWeb.Roles

  alias RescordWeb.MailPreviewController

  defp call(conn, action, params) do
    conn
    |> bypass_through(RescordWeb.Router, :browser)
    |> get("/")
    |> Map.put(:params, params)
    |> MailPreviewController.call(MailPreviewController.init(action))
  end

  test "the list names each email, with a link to each part", %{conn: conn} do
    html = conn |> call(:index, %{}) |> html_response(200)
    assert text(html, main() |> heading(level: 1)) == "The emails of Rescord"

    for {name, email} <- Rescord.Mail.previews() do
      line = main() |> item(~r/^#{Regex.escape(email.subject)}:/)
      assert href(html, line |> link("the HTML part")) == "/dev/mail/#{name}/html"
      assert href(html, line |> link("the text part")) == "/dev/mail/#{name}/text"
    end
  end

  test "the HTML part is the email as it is sent, and may load nothing", %{conn: conn} do
    {name, email} = hd(Rescord.Mail.previews())
    conn = call(conn, :show, %{"name" => name, "part" => "html"})

    assert html_response(conn, 200) == email.html_body

    assert get_resp_header(conn, "content-security-policy") == [
             "default-src 'none'; style-src 'unsafe-inline'"
           ]
  end

  test "the text part is plain text", %{conn: conn} do
    {name, email} = hd(Rescord.Mail.previews())
    conn = call(conn, :show, %{"name" => name, "part" => "text"})

    assert text_response(conn, 200) == email.text_body
  end

  test "an email that is not there is not found", %{conn: conn} do
    assert conn |> call(:show, %{"name" => "none", "part" => "html"}) |> text_response(404)
    assert conn |> call(:show, %{"name" => "invitation", "part" => "pdf"}) |> text_response(404)
  end
end
