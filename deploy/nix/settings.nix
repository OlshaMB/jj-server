{ lib }:
let
  inherit (lib) mkOption types;
  setting = type: env: description: {
    inherit env;
    option = mkOption {
      type = types.nullOr type;
      default = null;
      inherit description;
    };
  };
  text = setting types.nonEmptyStr;
  path = setting types.path;
  count = setting types.ints.unsigned;
  positive = setting types.ints.positive;
  flag = setting types.bool;
  csv = setting (types.listOf types.nonEmptyStr);

  schema = {
    auth = {
      allowUnauthenticated = flag "JJ_SERVER_ALLOW_UNAUTHENTICATED" "Allow unauthenticated non-loopback binds. Only use behind an authenticating proxy or on an isolated network.";
      oidc = {
        issuer = text "JJ_SERVER_AUTH_OIDC_ISSUER" "Deployment-private OIDC issuer URL.";
        audience = text "JJ_SERVER_AUTH_OIDC_AUDIENCE" "Required deployment-private audience for OIDC tokens.";
        jwksUri = text "JJ_SERVER_AUTH_OIDC_JWKS_URI" "Override the JWKS URI normally discovered from the OIDC issuer.";
        caCert = path "JJ_SERVER_AUTH_OIDC_CA_CERT" "PEM CA certificate bundle for the OIDC issuer and JWKS endpoint.";
        enforceActorRepoSuffix = flag "JJ_SERVER_AUTH_ENFORCE_ACTOR_REPO_SUFFIX" "Restrict OIDC actor JWT repository mutations to matching actor repository names.";
      };
      kubernetes = {
        tokenReviewUrl = text "JJ_SERVER_AUTH_K8S_TOKENREVIEW_URL" "Kubernetes API server or TokenReview URL.";
        audience = text "JJ_SERVER_AUTH_K8S_TOKENREVIEW_AUD" "Required deployment-private audience for TokenReview authentication.";
        caCert = path "JJ_SERVER_AUTH_K8S_CA_CERT" "PEM CA certificate bundle for the Kubernetes API server.";
        serviceAccountTokenFile = path "JJ_SERVER_AUTH_K8S_SA_TOKEN_FILE" "Path to the projected ServiceAccount token used for TokenReview requests.";
        allowedServiceAccounts = csv "JJ_SERVER_AUTH_K8S_ALLOWED_SERVICE_ACCOUNTS" "Kubernetes ServiceAccounts allowed to authenticate via TokenReview.";
        projectAllowlist = text "JJ_SERVER_PROJECT_SA_ALLOWLIST" "Per-project Kubernetes ServiceAccount allowlist in the server's `project=account1,account2;…` format.";
      };
      commitToken = {
        secretFile = path "JJ_SERVER_COMMIT_TOKEN_SECRET_FILE" "Path to the HMAC secret for commit-scoped read tokens.";
        ttlSeconds =
          setting (types.ints.between 1 86400) "JJ_SERVER_COMMIT_TOKEN_TTL_SECONDS"
            "Default lifetime in seconds for minted commit-scoped read tokens.";
      };
    };

    storage.metadata = {
      migrateOnly = flag "MIGRATE_ONLY" "Apply metadata migrations and exit without starting listeners.";
      sqlite.path = path "SQLITE_PATH" "SQLite database file. Defaults to `/var/lib/jj-server/jj_server.db` when using SQLite.";
      postgres = {
        url = text "POSTGRES_URL" "Passwordless PostgreSQL connection string. Use `environmentFile` if it contains credentials.";
        fallbackUrl = text "DATABASE_URL" "Fallback passwordless PostgreSQL connection string. Use `environmentFile` if it contains credentials.";
        caCert = path "POSTGRES_CA_CERT" "PEM CA certificate bundle for PostgreSQL TLS.";
        maxConnections = positive "POSTGRES_MAX_CONNS" "Maximum number of PostgreSQL connections.";
        autoMigrate = flag "POSTGRES_AUTO_MIGRATE" "Apply PostgreSQL schema migrations at startup.";
      };
      spanner = {
        database = text "SPANNER_DATABASE" "Cloud Spanner database resource path.";
        endpoint = text "SPANNER_ENDPOINT" "Spanner gRPC endpoint override.";
        autoMigrate = flag "SPANNER_AUTO_MIGRATE" "Create a missing Spanner database and apply its schema on startup.";
        emulator = flag "SPANNER_EMULATOR" "Connect to a local Cloud Spanner emulator.";
      };
    };

    storage.blob = {
      inlineBlobThresholdBytes =
        setting (types.ints.between 0 4194304) "INLINE_BLOB_THRESHOLD_BYTES"
          "Maximum blob size to store inline in metadata. Zero disables inlining.";
      local = {
        path = path "BLOB_PATH" "Local blob directory. Defaults to `/var/lib/jj-server/blobs` when `blobStore.type` is `local`.";
        locationId = text "BLOB_LOCATION_ID" "Logical location identifier for local blobs.";
        peerDirectories = csv "LOCAL_PEER_BLOB_DIRS" "Peer blob directories as `location=path` entries.";
      };
      gcs = {
        bucket = text "GCS_BUCKET" "Primary Google Cloud Storage bucket.";
        peerBuckets = csv "GCS_PEER_BUCKETS" "Peer Google Cloud Storage buckets.";
        endpoint = text "STORAGE_EMULATOR_HOST" "Google Cloud Storage endpoint override.";
        replicationRetryMs = count "GCS_REPLICATION_RETRY_MS" "Retry window for metadata-confirmed blobs missing from all configured stores, in milliseconds.";
        asyncWriteFanout = flag "GCS_ASYNC_WRITE_FANOUT" "Replicate uploaded blobs to peer buckets in the background.";
      };
      s3 = {
        bucket = text "S3_BUCKET" "Primary S3-compatible bucket.";
        endpoint = text "S3_ENDPOINT" "S3-compatible endpoint override.";
        locationId = text "S3_LOCATION_ID" "Logical location identifier for the primary S3-compatible bucket.";
        region = text "S3_REGION" "AWS SigV4 signing region.";
        pathStyle = flag "S3_PATH_STYLE" "Use path-style S3 addressing.";
        autoCreateBucket = flag "S3_AUTO_CREATE_BUCKET" "Create a missing S3-compatible bucket at startup.";
        peerBuckets = csv "S3_PEER_BUCKETS" "Peer S3-compatible buckets.";
      };
    };

    metrics.listen =
      setting types.str "METRICS_LISTEN"
        "Listen address for observability endpoints, for example `127.0.0.1:9090`. Blank disables the listener.";
    rpc = {
      maxMessageBytes =
        setting (types.ints.between 1048576 536870912) "GRPC_MAX_MESSAGE_BYTES"
          "Maximum gRPC message size in bytes.";
      defaultTimeoutSeconds = count "DEFAULT_RPC_TIMEOUT_SECS" "Default unary RPC timeout in seconds. Zero disables it.";
      defaultStreamTimeoutSeconds = count "DEFAULT_STREAM_RPC_TIMEOUT_SECS" "Default streaming RPC timeout in seconds. Zero disables it.";
    };
    uploads = {
      maxFileMiB = setting (types.ints.between 1 512) "MAX_FILE_MB" "Maximum uploaded file size in MiB.";
      streamMemoryBudgetMiB = positive "STREAM_MEMORY_BUDGET_MB" "Shared memory budget for streamed uploads in MiB.";
      streamSpillBudgetMiB = count "STREAM_SPILL_BUDGET_MB" "Disk budget for uploads that spill to temporary files in MiB.";
      spillDirectory = path "SPILL_DIR" "Directory for temporary uploads and asynchronous blob staging.";
    };
    cache = {
      blobMiB = count "BLOB_CACHE_MB" "Cross-request blob cache size in MiB. Zero disables it.";
      blobBytes = count "BLOB_CACHE_BYTES" "Exact blob cache size in bytes. Cannot be combined with a nonzero `blobMiB`.";
      projectEntries = count "SERVER_PROJECT_CACHE_ENTRIES" "Capacity of the cross-request registration cache. Leave at zero for multi-replica deployments.";
      workspaceRepoEntries = count "JJ_SERVER_WORKSPACES_REPO_CACHE_ENTRIES" "Capacity of the per-caller workspace repository cache.";
    };
    reconciliation = {
      bypassRepositories = csv "RECONCILE_BYPASS_REPOS" "Repositories where server-side op-head reconciliation is bypassed.";
      quarantineRepositories = csv "RECONCILE_QUARANTINE_REPOS" "Repositories where reconciliation and head updates are blocked.";
    };
  };

  render =
    value:
    if builtins.isBool value then
      lib.boolToString value
    else if builtins.isList value then
      lib.concatStringsSep "," value
    else
      toString value;

  # Keep the option declaration and its environment binding in the same schema.
  bindings =
    group: values:
    lib.concatLists (
      lib.mapAttrsToList (
        name: entry:
        let
          value = values.${name};
        in
        if entry ? env then
          lib.optional (value != null) (lib.nameValuePair entry.env (render value))
        else
          bindings entry value
      ) group
    );
in
{
  type = types.submodule {
    options = lib.mapAttrsRecursiveCond (entry: !(entry ? env)) (_: entry: entry.option) schema;
  };
  toEnvironment = values: builtins.listToAttrs (bindings schema values);
}
