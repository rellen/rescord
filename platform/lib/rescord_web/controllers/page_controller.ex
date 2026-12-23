defmodule RescordWeb.PageController do
  use RescordWeb, :controller

  def home(conn, _params) do
    organisations =
      case conn.assigns.current_user do
        nil -> []
        user -> Rescord.Accounts.organisations_for(user)
      end

    render(conn, :home, organisations: organisations, page_title: "Home")
  end

  # The statement about accessibility (ADR 0090, ADR 0149): what does not
  # work yet, what Rescord does, and the keyboard shortcuts. Each person
  # can read it, signed in or not.
  def accessibility(conn, _params) do
    render(conn, :accessibility, page_title: "Accessibility")
  end

  # The colophon (ADR 0090): what Rescord is and what it is built with.
  # Each person can read it, signed in or not. A person who is signed in
  # also sees the version of libvips (issue 37); a visitor does not, as for
  # the version of Rescord in the footer.
  def colophon(conn, _params) do
    libvips = conn.assigns[:current_user] && Rescord.Images.libvips_version()
    render(conn, :colophon, page_title: "Colophon", libvips: libvips)
  end
end
