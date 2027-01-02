defmodule Bacon8Web.Router do
  use Bacon8Web, :router
  import Phoenix.LiveView.Router

  pipeline :browser do
    plug Bacon8Web.Plugs.IpBlockerPlug
    plug Bacon8Web.Plugs.SuspiciousRequestPlug
    plug Bacon8Web.Plugs.HoneypotPlug
    plug :accepts, ["html"]
    plug :fetch_session
    plug :fetch_live_flash
    plug :put_root_layout, {Bacon8Web.Layouts, :root}
    plug :protect_from_forgery
    plug :put_secure_browser_headers
  end

  pipeline :api do
    plug :accepts, ["json"]
    plug :fetch_session
    plug Bacon8Web.Plugs.RateLimitPlug, endpoint: "api_general"
  end

  pipeline :api_auth do
    plug :accepts, ["json"]
    plug Guardian.Plug.Pipeline, module: Bacon8.Auth.Guardian,
                                  error_handler: Bacon8Web.AuthErrorHandler
    plug Guardian.Plug.VerifyHeader, scheme: "Bearer"
    plug Guardian.Plug.LoadResource, allow_blank: true
    plug Bacon8Web.Plugs.RateLimitPlug, endpoint: "auth_login"
  end

  # Gameplay traffic (character list/create, server list, holo-sim CRUD,
  # server heartbeats). Needs the SAME Guardian behaviour as :api_auth -
  # allow_blank: true, because a dedicated-server call authenticates with the
  # server API key instead of a player bearer token and must not be rejected
  # by Guardian before the controller ever sees it (that rules out
  # :api_authenticated, whose EnsureAuthenticated plug would 401 those calls).
  # What it must NOT share is :api_auth's rate limit bucket: that bucket is
  # "auth_login" at 5 attempts / 5 minutes, sized for login POSTs, and every
  # character refresh, server list poll and heartbeat from a single player or
  # server was quietly spending it - a session that logs in and then opens the
  # character screen a couple of times exhausts it before doing anything else.
  pipeline :games_api do
    plug :accepts, ["json"]
    plug Guardian.Plug.Pipeline, module: Bacon8.Auth.Guardian,
                                  error_handler: Bacon8Web.AuthErrorHandler
    plug Guardian.Plug.VerifyHeader, scheme: "Bearer"
    plug Guardian.Plug.LoadResource, allow_blank: true
    plug Bacon8Web.Plugs.RateLimitPlug, endpoint: "api_general"
  end

  # games_api without :accepts. Release blobs are binary downloads, and a
  # client that says "Accept: application/octet-stream" (the launcher did, in
  # its first build) is refused by accepts(["json"]) with a 406 before the
  # controller runs - which also stopped that launcher updating itself.
  pipeline :games_blob do
    plug Guardian.Plug.Pipeline, module: Bacon8.Auth.Guardian,
                                  error_handler: Bacon8Web.AuthErrorHandler
    plug Guardian.Plug.VerifyHeader, scheme: "Bearer"
    plug Guardian.Plug.LoadResource, allow_blank: true
    plug Bacon8Web.Plugs.RateLimitPlug, endpoint: "api_general"
  end

  pipeline :api_authenticated do
    plug :accepts, ["json"]
    plug Guardian.Plug.Pipeline, module: Bacon8.Auth.Guardian,
                                  error_handler: Bacon8Web.AuthErrorHandler
    plug Guardian.Plug.VerifyHeader, scheme: "Bearer"
    plug Guardian.Plug.EnsureAuthenticated
    plug Guardian.Plug.LoadResource
  end
  
  # The page builder's picture and file uploads (EditorMediaController): the session signs the
  # request in, the CSRF token in the x-csrf-token header guards it, and the answer is JSON.
  pipeline :editor_media do
    plug Bacon8Web.Plugs.IpBlockerPlug
    plug :accepts, ["json"]
    plug :fetch_session
    plug :protect_from_forgery
    plug Bacon8Web.Auth
  end

  pipeline :quiet_health do
    plug Bacon8Web.Plugs.QuietHealthCheck
  end

  # Drive file bodies (BACON8.md §7). Not :browser - that pipeline's
  # `accepts ["html"]` would refuse some <img>/<video> requests - and no CSRF,
  # since these are GET-only reads authorised per file by DriveController.
  pipeline :drive_files do
    plug Bacon8Web.Plugs.IpBlockerPlug
    plug :fetch_session
    plug Bacon8Web.Auth
  end

  scope "/", Bacon8Web do
    pipe_through :drive_files

    get "/files/:id", DriveController, :show
    get "/s/:token", DriveController, :shared

  end

  # --------------------
  # Plugins (BACON8.md §9): one gate pipeline per installed plugin. Their
  # routes are expanded below: API before the core /api/games/:game_slug
  # scopes, pages after the main live_session.
  # --------------------
  import Bacon8Web.PluginRouter
  plugin_pipelines()

  scope "/editor", Bacon8Web do
    pipe_through :editor_media
    post "/media", EditorMediaController, :create
  end

  # --------------------
  # Feed and sitemap (built from what is published; before /blog/:slug so "feed.xml" isn't a slug)
  # --------------------
  scope "/", Bacon8Web do
    get "/blog/feed.xml", SeoController, :feed
    get "/sitemap.xml", SeoController, :sitemap
  end

  # Push notifications' service worker (Bacon8.Push, 2026-11-03). In its own folder, so its scope
  # is /push/ and it never replaces Bacon World's game worker at /. No session: it's a script.
  scope "/push", Bacon8Web do
    get "/sw.js", PushController, :service_worker
  end

  # --------------------
  # Public LiveViews
  # --------------------
  scope "/", Bacon8Web do
    pipe_through :browser

    # Single live_session for all LiveViews - enables seamless navigation
    # Admin routes use :require_admin_user on_mount for access control
    live_session :app,
    on_mount: {Bacon8Web.UserAuth, :default},
    session: %{},
    layout: {Bacon8Web.Layouts, :app} do

    # Homepage is always public
    live "/", HomeLive, :index

    # Public auth routes
    live "/login", AuthLive, :login
    live "/register", AuthLive, :register
    live "/forgot-password", ForgotPasswordLive, :index
    live "/reset-password", ResetPasswordLive, :index
    live "/auth/verify", AuthLive, :verify_code
    live "/auth/verify-email", AuthLive, :verify_email
    live "/auth/resend-verification", AuthLive, :resend_verification
    live "/auth/google/finish", GoogleLive

    # Public blog/store/chat/etc.
    live "/blog", BlogLive, :index
    live "/blog/:slug", BlogLive, :show
    
    live "/pages/:slug", PageLive, :show
    # report content, open to everyone (Bacon8.Moderation, 2026-11-03)
    live "/report", ReportLive, :index
    live "/games", GamesLive, :index
    get "/shop", PageController, :redirect_to_store

    # Profile routes (with auth check in mount)
    live "/profile", ProfileLive, :index
    live "/profile/security", ProfileLive, :security
    live "/profile/uploads", ProfileUploadsLive, :index
    live "/avatar", AvatarLive, :index

    # Admin routes - access controlled in each LiveView's mount
    live "/admin", AdminLive.Dashboard, :index
    live "/admin/blog-management", AdminLive.BlogManagement, :index
    live "/admin/blog-management/:id", AdminLive.BlogManagement, :edit
    live "/admin/pages", AdminLive.Pages, :index
    live "/admin/comments", AdminLive.Comments, :index
    live "/admin/pages/:id", AdminLive.Pages, :edit
    live "/admin/projects", AdminLive.Projects, :index
    live "/admin/scheduler", AdminLive.Scheduler, :index
    live "/admin/uploads", AdminLive.Uploads, :index
    live "/admin/user-management", AdminLive.UserManagementLive, :index
    live "/admin/sql", AdminLive.SQL, :index
    live "/admin/security", AdminLive.Security, :index
    live "/admin/emails", AdminLive.Emails, :index
    live "/admin/api-toolbox", AdminLive.ApiToolbox, :index
    live "/admin/plugins", AdminLive.Plugins, :index
    live "/admin/audit", AdminLive.Audit, :index
    live "/admin/moderation", AdminLive.Moderation, :index
    live "/admin/notifications", AdminLive.Notifications, :index
    live "/admin/content", AdminLive.GameContent, :index
    live "/admin/content/:game", AdminLive.GameContent, :game
    live "/admin/content/:game/:kind", AdminLive.GameContent, :kind

  end
  end

  # Plugin pages: /games/<plugin slug>/..., one live_session per plugin.
  plugin_browser_routes()

  # Plugin admin pages: /admin/<plugin slug>/..., admins only.
  plugin_admin_routes()

  # Plugin site pages: /<mount>/... (e.g. the store at /store).
  plugin_site_routes()

  # Renamed plugins: 301 from /games/<old slug>/... and /admin/<old slug>/...
  plugin_redirect_routes()

  # --------------------
  # Auth Controller Actions (non-Live)
  # --------------------
  scope "/", Bacon8Web do
    pipe_through :browser

    get "/auth/login_success", AuthController, :login_success
    get "/auth/google", GoogleController, :start
    get "/auth/google/callback", GoogleController, :callback
    get "/games/:game_slug/launcher", LauncherDownloadController, :show
    get "/auth/logout", AuthController, :logout
    post "/auth/logout", AuthController, :logout
  end

  # --------------------
  # API authentication (JSON)
  # --------------------
  scope "/api/auth", Bacon8Web do
    pipe_through :api

    # Public auth endpoints
    post "/register", Api.ApiAuthController, :register
    post "/login", Api.ApiAuthController, :login
    post "/verify", Api.ApiAuthController, :verify_token
    post "/logout", Api.ApiAuthController, :logout
    
    # Email verification endpoints
    post "/verify-email", Api.ApiAuthController, :verify_email
    post "/verify-code", Api.ApiAuthController, :verify_code  # New 6-digit code verification
    post "/resend-verification", Api.ApiAuthController, :resend_verification
    post "/dev-verify", Api.ApiAuthController, :dev_verify  # Development only
    
    # Project calendar for Taskbar calendar app
    get "/projects/calendar", Api.ProjectController, :calendar
  end

  # --------------------
  # Auth endpoints that read the Authorization header.
  #
  # These MUST NOT sit in the `:api` pipeline above. That pipeline runs no
  # Guardian plugs, so `Guardian.Plug.current_token/1` is always nil there and
  # `verify_bearer` would 401 unconditionally regardless of the token sent.
  # `:api_auth` installs VerifyHeader + LoadResource, which is what these need.
  # --------------------
  scope "/api/auth", Bacon8Web do
    pipe_through :api_auth

    post "/verify-bearer", Api.ApiAuthController, :verify_bearer
  end

  # --------------------
  # For webhooks from outside services (plugins use it via `pipe_through:`;
  # the store's payment webhooks, BACON8.md §8). The sender authenticates by a
  # signature the controller checks. No session, no rate limit: the sender
  # retries on failure, and a refused retry is a missed event.
  # --------------------
  pipeline :webhooks do
    plug :accepts, ["json"]
  end

  # Plugins' site APIs (/api/<mount>/...) and fixed paths, before the core
  # /api scopes below.
  plugin_site_api_routes()

  # --------------------
  # Scheduler Webhook (public; the secret travels in the X-Webhook-Secret
  # header, never in the URL, so request lines in logs don't carry it)
  # --------------------
  scope "/api/webhooks", Bacon8Web do
    pipe_through :api

    post "/scheduler", Api.SchedulerController, :trigger_webhook
    # The old form, secret in the path: answers 410 and runs nothing.
    post "/scheduler/:secret", Api.SchedulerController, :trigger_webhook_gone
  end

  # Plugin APIs: /api/games/<game slug>/... MUST stay above the core
  # "/api/games/:game_slug" scopes, or the dynamic segment captures them.
  plugin_api_routes()

  # --------------------
  # Games Platform API (shared by every game; game-specific APIs are plugins')
  # Auth enforced per-request by GamesApiKeyOrAuth (player JWT or server API key)
  # --------------------
  scope "/api/games", Bacon8Web do
    pipe_through :games_blob
    get "/:game_slug/releases/blobs/:sha", Api.ReleasesController, :blob
  end

  scope "/api/games", Bacon8Web do
    pipe_through :games_api

    # Shard registry. `servers` is readable by any authenticated player;
    # `heartbeat` and `offline` are refused unless the caller presented the
    # server API key (enforced in the controller, not here).
    get "/:game_slug/servers", Api.GamesController, :list_servers
    post "/:game_slug/servers/heartbeat", Api.GamesController, :heartbeat_server
    post "/:game_slug/servers/offline", Api.GamesController, :deregister_server

    # Client releases for the launcher. /missing and /:build_id/live are above
    # the bare /blobs/:sha route only for readability - none of them collide.
    get "/:game_slug/releases/latest", Api.ReleasesController, :latest
    post "/:game_slug/releases/missing", Api.ReleasesController, :missing
    post "/:game_slug/releases/:build_id/live", Api.ReleasesController, :set_live
    post "/:game_slug/releases", Api.ReleasesController, :publish

    # The player's items and passes in this game (store items, mounts), and a one-item check.
    get "/:game_slug/entitlements", Api.GamesController, :list_entitlements
    get "/:game_slug/entitlements/check", Api.GamesController, :check_entitlement

    # "No nudity", the player's own setting for every game (Bacon8.Accounts.Nudity)
    get "/:game_slug/nudity", Api.NudityController, :show
    put "/:game_slug/nudity", Api.NudityController, :update

    # The land of every game's zones, changed while they run (2027-01-02: Bacon8.Landscape)
    get "/:game_slug/land/tools", Api.LandscapeController, :tools
    get "/:game_slug/land/zones/:zone", Api.LandscapeController, :show
    post "/:game_slug/land/zones/:zone", Api.LandscapeController, :stroke
    get "/:game_slug/land/zones/:zone/saves", Api.LandscapeController, :saves
    post "/:game_slug/land/zones/:zone/saves", Api.LandscapeController, :save
    post "/:game_slug/land/zones/:zone/saves/:id/restore", Api.LandscapeController, :restore
    post "/:game_slug/land/undo", Api.LandscapeController, :undo
    post "/:game_slug/land/redo", Api.LandscapeController, :redo

    # Build mode for the games that build through the hub (2026-11-14: Bacon8.Building)
    get "/:game_slug/build/catalogue", Api.BuildingController, :catalogue
    put "/:game_slug/build/rules/:asset", Api.BuildingController, :set_rule
    get "/:game_slug/build/zones/:zone", Api.BuildingController, :list
    post "/:game_slug/build/zones/:zone", Api.BuildingController, :place
    post "/:game_slug/build/zones/:zone/:id/damage", Api.BuildingController, :damage
    put "/:game_slug/build/zones/:zone/:id", Api.BuildingController, :move
    delete "/:game_slug/build/zones/:zone/:id", Api.BuildingController, :delete

    # A game's definitions through the hub (2026-11-15: Bacon8.GameContent): zones, camps,
    # creature types, loot tables, items. /history and /loot_table/:id/roll stay above /:kind.
    get "/:game_slug/content", Api.ContentController, :index
    get "/:game_slug/content/history", Api.ContentController, :history
    post "/:game_slug/content/history/:change/undo", Api.ContentController, :undo
    post "/:game_slug/content/loot_table/:id/roll", Api.ContentController, :roll
    get "/:game_slug/content/:kind", Api.ContentController, :list
    get "/:game_slug/content/:kind/:id", Api.ContentController, :show
    put "/:game_slug/content/:kind/:id", Api.ContentController, :put
    delete "/:game_slug/content/:kind/:id", Api.ContentController, :delete

    # The jeweller's Gem-only sets for the games that keep their own bags (2026-11-24: Bacon8.GemShop)
    get "/:game_slug/gems/jeweller", Api.GemsController, :jeweller
    post "/:game_slug/gems/jeweller/buy", Api.GemsController, :buy

    # An account's bank for the games that keep their own bags (2026-11-24: Bacon8.GameBank)
    get "/:game_slug/bank", Api.BankController, :show
    put "/:game_slug/bank", Api.BankController, :update

    # The mounts of the account (Bacon8.Mounts): the list, what's owned, and which one a character rides
    get "/:game_slug/mounts", Api.MountsController, :index
    post "/:game_slug/characters/:id/mount", Api.MountsController, :choose

    get "/:game_slug/characters", Api.GamesController, :list_characters
    post "/:game_slug/characters", Api.GamesController, :create_character

    # Single-session claim. Server API key only, enforced in the controller.
    # Above the bare /:id routes for the same reason /access/ and /members/ are
    # above theirs - Phoenix would otherwise be free to read "claim" as an :id.
    post "/:game_slug/characters/:id/claim", Api.GamesController, :claim_character
    post "/:game_slug/characters/:id/release", Api.GamesController, :release_character
    put "/:game_slug/characters/:id/instance_location", Api.GamesController, :set_instance_location
    # The PvP switch (Bacon8.Games.Pvp), by the player or by a game server for one.
    post "/:game_slug/characters/:id/pvp", Api.GamesController, :set_pvp

    get "/:game_slug/characters/:id", Api.GamesController, :get_character
    put "/:game_slug/characters/:id", Api.GamesController, :update_character
    delete "/:game_slug/characters/:id", Api.GamesController, :delete_character
  end

  # --------------------
  # Scheduler API (Authenticated)
  # --------------------
  scope "/api/scheduler", Bacon8Web do
    pipe_through :api_authenticated
    
    get "/events", Api.SchedulerController, :list_events
    post "/events", Api.SchedulerController, :create_event
    get "/events/:id", Api.SchedulerController, :get_event
    put "/events/:id", Api.SchedulerController, :update_event
    delete "/events/:id", Api.SchedulerController, :delete_event
    post "/events/:id/run", Api.SchedulerController, :run_event
    post "/events/:id/pause", Api.SchedulerController, :pause_event
    post "/events/:id/resume", Api.SchedulerController, :resume_event
    
    get "/project-events", Api.SchedulerController, :list_project_events
  end

  



  # --------------------
  # Admin API (authenticated + admin-only via controller plug)
  # --------------------
  scope "/api/admin", Bacon8Web do
    pipe_through :api_authenticated

    get "/users", Api.AdminController, :list_users
    delete "/users/:id", Api.AdminController, :delete_user
    post "/users/:id/enable", Api.AdminController, :enable_user
    post "/users/:id/disable", Api.AdminController, :disable_user
    post "/users/:id/role", Api.AdminController, :update_role
  end

  # --------------------
  # Health Check (for Kubernetes)
  # --------------------
  scope "/", Bacon8Web do
    pipe_through :quiet_health
    
    get "/health", HealthController, :check
    get "/uploads/signed", UploadController, :signed_download
  end

  # --------------------
  # API (Rust API Migration)
  # --------------------
  scope "/api", Bacon8Web do
    pipe_through :api

    get "/status", Api.ApiController, :status
  end



end
