packages:
{
  config,
  lib,
  pkgs,
  utils,
  ...
}:
let
  inherit (lib) mkIf mkOption types;
  cfg = config.services.jj-server;
  isPostgres = cfg.database.type == "postgres";
  isSqlite = cfg.database.type == "sqlite";
  stateDir = "/var/lib/jj-server";
  serverSettings = import ./settings.nix { inherit lib; };
  environment = serverSettings.toEnvironment cfg.settings;
  needsNetwork =
    !(lib.elem cfg.database.type [
      "memory"
      "sqlite"
    ])
    || (
      if cfg.blobStore.type == null then
        cfg.environmentFile != null || environment ? S3_BUCKET || environment ? GCS_BUCKET
      else
        !(lib.elem cfg.blobStore.type [
          "memory"
          "local"
        ])
    );
  args = [
    "--host"
    cfg.host
    "--port"
    (toString cfg.port)
    "--store-type"
    cfg.database.type
  ]
  ++ lib.optionals (isSqlite && cfg.settings.storage.metadata.sqlite.path == null) [
    "--sqlite-path"
    "${stateDir}/jj_server.db"
  ]
  ++ lib.optionals (cfg.blobStore.type != null) [
    "--blob-store"
    cfg.blobStore.type
  ]
  ++ lib.optionals (cfg.blobStore.type == "local" && cfg.settings.storage.blob.local.path == null) [
    "--blob-path"
    "${stateDir}/blobs"
  ];
in
{
  options.services.jj-server = {
    enable = lib.mkEnableOption "the jj-server gRPC service";
    package = lib.mkPackageOption packages.${pkgs.stdenv.hostPlatform.system} "jj-server" { };

    host = mkOption {
      type = types.str;
      default = "127.0.0.1";
      description = "The bind address for gRPC. Use a TLS-terminating gRPC proxy for remote access.";
    };

    port = mkOption {
      type = types.port;
      default = 8080;
      description = "The gRPC listen port.";
    };

    database.type = mkOption {
      type = types.nonEmptyStr;
      default = "sqlite";
      description = ''
        Metadata backend passed to `--store-type`. The server validates the
        value; current options include `sqlite`, `postgres`, `spanner`, and `memory`.
      '';
    };

    blobStore.type = mkOption {
      type = types.nullOr types.nonEmptyStr;
      default = if isSqlite || isPostgres then "local" else null;
      defaultText = lib.literalMD "`\"local\"` for SQLite and PostgreSQL; `null` otherwise";
      example = "gcs";
      description = ''
        Blob backend passed to `--blob-store`. The server validates the value;
        current options include `local`, `memory`, `s3`, and `gcs`. Set to
        `null` to let the server choose from its configuration.
      '';
    };

    settings = mkOption {
      type = serverSettings.type;
      default = { };
      example = {
        auth.oidc = {
          issuer = "https://identity.example.org";
          audience = "jj-server-production";
        };
      };
      description = ''
        Typed, non-secret server settings. Unset options use the server or
        module defaults. Use `environmentFile` for variables not exposed here
        or to override the generated environment. Use runtime files
        (`environmentFile` or `authTokenFile`) for secrets.
      '';
    };

    extraArgs = mkOption {
      type = types.listOf types.str;
      default = [ ];
      description = ''
        Extra command-line arguments for settings without environment variables.
        Do not repeat flags managed by the module or put secrets here.
      '';
    };

    environmentFile = mkOption {
      type = types.nullOr types.externalPath;
      default = null;
      example = "/run/secrets/jj-server.env";
      description = ''
        A systemd environment file for backend-specific settings such as
        `POSTGRES_URL`, `SPANNER_DATABASE`, `S3_BUCKET`, or `GCS_BUCKET`.
        Do not put credentials in the Nix store.
      '';
    };

    authTokenFile = mkOption {
      type = types.nullOr types.externalPath;
      default = null;
      example = "/run/secrets/jj-server-tokens";
      description = "File containing bearer tokens, loaded as a systemd credential.";
    };
  };

  config = mkIf cfg.enable {
    assertions = [
      {
        assertion =
          isPostgres
          ->
            cfg.environmentFile != null
            || cfg.settings.storage.metadata.postgres.url != null
            || cfg.settings.storage.metadata.postgres.fallbackUrl != null;
        message = "Set services.jj-server.environmentFile or supply a passwordless services.jj-server.settings.storage.metadata.postgres.url (or fallbackUrl) when using PostgreSQL.";
      }
    ];

    systemd.services.jj-server = {
      description = "jj-server";
      wantedBy = [ "multi-user.target" ];
      wants = lib.optional needsNetwork "network-online.target";
      after =
        lib.optional needsNetwork "network-online.target" ++ lib.optional isPostgres "postgresql.target";
      inherit environment;

      serviceConfig = {
        ExecStart =
          "${lib.getExe' cfg.package "jj-server"} ${utils.escapeSystemdExecArgs (args ++ cfg.extraArgs)}"
          + lib.optionalString (cfg.authTokenFile != null) " --auth-token-file=%d/tokens";
        EnvironmentFile = mkIf (cfg.environmentFile != null) [ cfg.environmentFile ];
        LoadCredential = mkIf (cfg.authTokenFile != null) [ "tokens:${toString cfg.authTokenFile}" ];
        DynamicUser = true;
        StateDirectory = "jj-server";
        StateDirectoryMode = "0700";
        WorkingDirectory = stateDir;
        PrivateTmp = true;
        UMask = "0077";
        Restart = "on-failure";
        RestartSec = "5s";
      };
    };
  };
}
