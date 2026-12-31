defmodule RescordWeb.Router do
  use RescordWeb, :router

  import Oban.Web.Router, only: [oban_dashboard: 2]
  import RescordWeb.UserAuth, only: [fetch_current_user: 2, require_root: 2]

  # In the tests only: a LiveView of a browser test uses the database
  # transaction of that test (ADR 0023). This hook is the first one of each
  # live session, because the hook after it reads the database.
  @sandbox_hooks (if Application.compile_env(:rescord, :sql_sandbox) do
                    [RescordWeb.LiveSandbox]
                  else
                    []
                  end)

  pipeline :browser do
    plug :accepts, ["html"]
    plug :fetch_session
    plug :fetch_live_flash
    plug :put_root_layout, html: {RescordWeb.Layouts, :root}
    plug :protect_from_forgery
    plug RescordWeb.SecurityHeaders
    plug :fetch_current_user
  end

  # A route of a root user that is not a page of the live session `:root`
  # (ADR 0110). Anyone else goes to `/`, before any part of the route runs.
  pipeline :root do
    plug :require_root
  end

  # Oban Web has an inline script and `style` attributes: its own policy,
  # with a nonce of each response (ADR 0115).
  pipeline :oban_web do
    plug RescordWeb.SecurityHeaders, oban: true
  end

  pipeline :api do
    plug :accepts, ["json"]
  end

  # The health of the server (ADR 0044): no session, no page.
  scope "/", RescordWeb do
    get "/health", HealthController, :show
  end

  # The calendar of a feed (ADR 0074): no session, no page. A calendar app
  # asks, and the token in the address is the key.
  scope "/", RescordWeb do
    get "/o/:organisation/calendar.ics", CalendarFeedController, :show
  end

  scope "/", RescordWeb do
    pipe_through :browser

    get "/", PageController, :home

    # How Rescord is built, and how well each person can use it (ADR 0090).
    get "/colophon", PageController, :colophon
    get "/accessibility", PageController, :accessibility

    # The privacy notices, at a random id of each organisation, and of the
    # server (ADR 0105).
    get "/privacy", PrivacyNoticeController, :index
    get "/privacy/:notice_id", PrivacyNoticeController, :show

    # The sign-in by a link in an email (ADR 0018).
    get "/sign-in", SignInController, :new
    post "/sign-in", SignInController, :create
    get "/sign-in/sent", SignInController, :sent
    get "/sign-in/link", SignInController, :link

    # The file of an attachment, which the person reads with their grants
    # (ADR 0041).
    get "/o/:organisation/attachments/:id", AttachmentController, :show
    get "/o/:organisation/attachments/:id/thumbnail", PhotoController, :attachment_thumbnail
    get "/o/:organisation/attachments/:id/display", PhotoController, :attachment_display

    # The photos of the residents and their thumbnails (ADR 0055).
    get "/o/:organisation/photos/:id", PhotoController, :show
    get "/o/:organisation/photos/:id/thumbnail", PhotoController, :thumbnail
    get "/o/:organisation/photos/:id/display", PhotoController, :display

    # The transfer files and the files of a copy (ADR 0043).
    post "/o/:organisation/transfers/export", TransferFileController, :export
    get "/o/:organisation/transfers/:id/files/:file", TransferFileController, :show

    # The reports, each as a PDF (ADR 0076).
    get "/o/:organisation/residents/:id/record.pdf", ReportController, :resident_record
    get "/o/:organisation/residents/:id/card.pdf", ReportController, :cage_card
    get "/o/:organisation/reports/register.pdf", ReportController, :register
    get "/o/:organisation/reports/movements.pdf", ReportController, :movements
    get "/o/:organisation/reports/tasks.pdf", ReportController, :task_sheet
    get "/o/:organisation/reports/stock.pdf", ReportController, :stock
    get "/o/:organisation/reports/housing.pdf", ReportController, :housing
    get "/o/:organisation/reports/expenses.pdf", ReportController, :expenses

    # The files of the receipts of the expenses, and the expenses as a CSV
    # file (ADR 0082).
    get "/o/:organisation/receipts/:id", ReceiptController, :show
    get "/o/:organisation/receipts/:id/thumbnail", ReceiptController, :thumbnail
    get "/o/:organisation/expenses.csv", ExpenseFileController, :index

    # The export of the data of an organisation (ADR 0054).
    post "/o/:organisation/export", ExportController, :create
    post "/sign-in/link", SignInController, :confirm
    delete "/sign-out", SignInController, :delete

    # The pages of a root user.
    live_session :root,
      on_mount:
        @sandbox_hooks ++
          [{RescordWeb.UserAuth, :require_root}, RescordWeb.Outdated, RescordWeb.Drafts] do
      live "/root", RootLive
      live "/root/lists", ListsLive, :shared
      # The providers of the assistant (ADR 0069).
      live "/root/ruby", RootRubyLive, :index
      live "/root/ruby/new", RootRubyLive, :new
      live "/root/ruby/:id", RootRubyLive, :provider
      # The usage counts of the server (ADR 0098).
      live "/root/usage", RootUsageLive
      live "/root/privacy", RootPrivacyLive
      # The sanity checks of the server (ADR 0115).
      live "/root/health", RootHealthLive
      # The faults of the server, and where they go (ADR 0125).
      live "/root/faults", RootFaultsLive, :index
      live "/root/faults/:id", RootFaultsLive, :show
      # The channels of the notifications: Web Push and ntfy (ADR 0106).
      live "/root/push", RootPushLive
      # The virus scan of the PDFs (issue 37).
      live "/root/scan", RootScanLive
    end

    # The pages of one organisation, which the path names (ADR 0011).
    live_session :organisation,
      on_mount:
        @sandbox_hooks ++
          [{RescordWeb.UserAuth, :require_organisation}, {RescordWeb.Inbox, :count}] ++
          [{RescordWeb.RubyLink, :check}, RescordWeb.Outdated, RescordWeb.Drafts] do
      live "/o/:organisation", OrganisationLive
      live "/o/:organisation/members", MembersLive
      live "/o/:organisation/privacy", PrivacyLive
      live "/o/:organisation/privacy/:id", PrivacyRequestLive
      live "/o/:organisation/roles", RolesLive
      live "/o/:organisation/partners", PartnersLive
      live "/o/:organisation/transfers", TransfersLive
      live "/o/:organisation/transfers/:id", TransfersLive
      live "/o/:organisation/settings", SettingsLive
      live "/o/:organisation/settings/ruby", RubySettingsLive
      live "/o/:organisation/settings/ruby/members/:user_id", RubyReadLive, :member

      live "/o/:organisation/settings/ruby/members/:user_id/:conversation_id",
           RubyReadLive,
           :conversation

      live "/o/:organisation/ruby", RubyLive, :start
      live "/o/:organisation/ruby/conversations", RubyConversationsLive
      live "/o/:organisation/ruby/how-it-works", RubyHowLive
      live "/o/:organisation/ruby/:conversation_id", RubyLive, :conversation
      live "/o/:organisation/export", ExportLive
      live "/o/:organisation/reports", ReportsLive
      live "/o/:organisation/lists", ListsLive, :organisation
      live "/o/:organisation/tasks", TasksLive
      live "/o/:organisation/tasks/:id", TaskLive
      live "/o/:organisation/notifications", NotificationsLive
      live "/o/:organisation/calendar", CalendarLive
      live "/o/:organisation/routines", RoutinesLive, :index
      live "/o/:organisation/routines/:id/edit", RoutinesLive, :edit
      live "/o/:organisation/plans", PlansLive, :index
      live "/o/:organisation/plans/:id/edit", PlansLive, :edit
      live "/o/:organisation/roster", RosterLive
      live "/o/:organisation/roster/shifts", ShiftsLive, :index
      live "/o/:organisation/roster/shifts/:id/edit", ShiftsLive, :edit
      live "/o/:organisation/inventory", InventoryLive
      live "/o/:organisation/inventory/suppliers", SuppliersLive
      live "/o/:organisation/inventory/:id", ItemLive
      live "/o/:organisation/tools", ToolsLive
      live "/o/:organisation/tools/dose", DoseLive
      live "/o/:organisation/insights/care", CareInsightsLive
      live "/o/:organisation/insights/residents", ResidentsInsightsLive
      live "/o/:organisation/insights/conditions", ConditionsInsightsLive
      live "/o/:organisation/insights/hours", HoursInsightsLive
      live "/o/:organisation/insights/stays", StaysInsightsLive
      live "/o/:organisation/insights/medication", MedicationInsightsLive
      live "/o/:organisation/insights/stock", StockInsightsLive
      live "/o/:organisation/insights/lengths", LengthsInsightsLive
      live "/o/:organisation/insights/spending", SpendingInsightsLive
      live "/o/:organisation/expenses", ExpensesLive
      live "/o/:organisation/expenses/new", ExpenseFormLive, :new
      live "/o/:organisation/expenses/:id", ExpenseLive
      live "/o/:organisation/expenses/:id/edit", ExpenseFormLive, :edit
      live "/o/:organisation/housing", HousingLive
      live "/o/:organisation/housing/:id", LocationLive
      live "/o/:organisation/groups", GroupsLive
      live "/o/:organisation/groups/:id", GroupLive
      live "/o/:organisation/groups/:id/measurements", GroupMeasurementsLive
      live "/o/:organisation/residents", ResidentsLive
      live "/o/:organisation/residents/conditions", ConditionsLive
      live "/o/:organisation/residents/new", ResidentFormLive, :new
      live "/o/:organisation/residents/:id", ResidentLive
      live "/o/:organisation/residents/:id/edit", ResidentFormLive, :edit
      live "/o/:organisation/residents/:id/journal", JournalLive
      live "/o/:organisation/residents/:id/measurements", MeasurementsLive
      live "/o/:organisation/residents/:id/photos", PhotosLive
      live "/o/:organisation/residents/:id/timeline", TimelineLive
      live "/o/:organisation/residents/:id/story", StoryLive
    end
  end

  # The jobs of Oban, for a root user (ADR 0110). Oban Web makes a live
  # session of its own, with its own layout, so it cannot be a page of the
  # live session `:root`. The plug `:require_root` guards each of its
  # routes, its files too; the hook guards the page each time it connects;
  # and the resolver says which actions a root user may take.
  scope "/root" do
    pipe_through [:browser, :root, :oban_web]

    oban_dashboard("/oban",
      csp_nonce_assign_key: :csp_nonce,
      on_mount: @sandbox_hooks ++ [{RescordWeb.UserAuth, :require_root}],
      resolver: RescordWeb.ObanResolver,
      logo_path: "/root"
    )
  end

  # Other scopes may use custom stacks.
  # scope "/api", RescordWeb do
  #   pipe_through :api
  # end

  # Enable LiveDashboard and Swoosh mailbox preview in development
  if Application.compile_env(:rescord, :dev_routes) do
    # If you want to use the LiveDashboard in production, you should put
    # it behind authentication and allow only admins to access it.
    # If your application does not have an admins-only section yet,
    # you can use Plug.BasicAuth to set up some basic authentication
    # as long as you are also using SSL (which you should anyway).
    import Phoenix.LiveDashboard.Router

    scope "/dev" do
      pipe_through :browser

      live_dashboard "/dashboard", metrics: RescordWeb.Telemetry
      forward "/mailbox", Plug.Swoosh.MailboxPreview

      # Each email with example values (ADR 0070).
      get "/mail", RescordWeb.MailPreviewController, :index
      get "/mail/:name/:part", RescordWeb.MailPreviewController, :show
    end
  end

  # The catalogue of the components (ADR 0095). Development has it, and the
  # tests, whose browser holds each example to the rules of a page.
  if Application.compile_env(:rescord, :catalogue, false) do
    scope "/dev", RescordWeb do
      pipe_through :browser

      get "/components", CatalogueController, :index
    end
  end
end
