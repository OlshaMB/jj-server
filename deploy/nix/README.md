# Deploy jj-server on NixOS

The root flake packages `jj-server` and the custom `jj` for `x86_64-linux` and
`aarch64-linux`. From a checkout, run `nix build .#jj-server` or
`nix run .#jj-server -- --help` without enabling any service. The `jj` package
also ships `jj-server-daemon`;
the client starts its per-user cache on demand, so there is no system service for it.

## SQLite

Add the jj-server flake as an input to your host flake (`inputs.jj-server.url =
"github:jj-vcs/jj-server/<ref>";`, with `<ref>` pointing to a revision or branch
that contains these files). Include its module in the host's `modules` list:

```nix
[
  inputs.jj-server.nixosModules.default
  {
    services.jj-server.enable = true;
    programs.jj-server-client.enable = true; # Optional on a server-only host
  }
]
```

The `default` module imports both modules; you can also import
`nixosModules.jj-server` or `nixosModules.jj-server-client` separately. Enabling the
client module installs the custom `jj`; don't install another `jj` into the
same system profile.

By default, the service binds `127.0.0.1:8080` and stores metadata in
`/var/lib/jj-server/jj_server.db` and blobs in `/var/lib/jj-server/blobs`.
The unit runs with a dynamic service user and a persistent systemd state directory.

## PostgreSQL

Provision a PostgreSQL database and login with permission to create tables there.
The service initializes its schema on startup; the module does not provision PostgreSQL.
Set these options instead of using the SQLite defaults:

```nix
services.jj-server = {
  enable = true;
  database.type = "postgres";
  environmentFile = "/run/secrets/jj-server.env";
};
```

Have your secret manager create that root-readable file with a `POSTGRES_URL`
entry, for example:

```ini
POSTGRES_URL=postgresql://jj_server:REPLACE_ME@db.example.org:5432/jj_server?sslmode=verify-full
```

Use a trusted database CA (set `sslrootcert` in the URL or `POSTGRES_CA_CERT`
in the file for a private CA). Blobs still live on local disk unless you select
a different blob store. Back up both stores and run a single jj-server instance
when using local blobs. Changing a backend does not migrate existing data.

## Other storage backends

`database.type` and `blobStore.type` select metadata and blob storage independently.
The server validates their names, so the module does not need to list every backend
supported by the installed server package. SQLite and PostgreSQL default to local
blobs. Set `blobStore.type = null` to let the server choose from its configuration.

For example, to pair Cloud Spanner with Google Cloud Storage:

```nix
services.jj-server = {
  enable = true;
  database.type = "spanner";
  blobStore.type = "gcs";
  settings.storage = {
    metadata.spanner.database = "projects/my-project/instances/my-instance/databases/jj-server";
    blob.gcs.bucket = "my-jj-blobs";
  };
};
```

Configure Google application default credentials for the service user. For
S3-compatible blobs, use `blobStore.type = "s3"` and set `settings.storage.blob.s3.bucket`
and any endpoint override. Put credentials in a runtime file. Spanner and
PostgreSQL need an explicitly configured blob store.
Use `database.type = "memory"` for throwaway deployments; metadata is lost on restart.

## Server settings

Use `services.jj-server.settings` for typed, non-secret settings, grouped under
`auth`, `storage.metadata`, `storage.blob`, `metrics`, `rpc`, `uploads`, `cache`, and
`reconciliation`.
Unset options leave the server or module defaults in effect.

For example, to validate OIDC tokens and configure the metrics listener:

```nix
services.jj-server.settings = {
  auth.oidc = {
    issuer = "https://identity.example.org";
    audience = "jj-server-production";
  };
  metrics.listen = "127.0.0.1:9090";
};
```

Use a deployment-private issuer and audience: tokens passing validation can
have broad repository access. This configures token validation, not an interactive
login flow. Keep using `host`, `port`, `database.type`, and `blobStore.type` to
select the listener and backends. Use `environmentFile` for variables not exposed
in `settings`, or `extraArgs` for CLI-only flags. Put secrets in `environmentFile`
or `authTokenFile`, not in `settings` or `extraArgs`; Nix may store those values
in plain text.

## Start and connect

Deploy with `sudo nixos-rebuild switch --flake .#YOUR_HOST`, then check
`systemctl status jj-server` or `journalctl -u jj-server -b`. On the same host,
with the custom CLI installed:

```sh
jj server init --server http://127.0.0.1:8080 --create --repo-id hello-repo ~/jj-workspace
```

For remote access, keep the application on loopback behind an HTTPS reverse
proxy that supports gRPC over HTTP/2. Set `services.jj-server.authTokenFile`
to a runtime secret path containing a bearer token. Set
`JJ_SERVER_CLIENT_AUTH_TOKEN_FILE` on the client to a client-readable copy of
that token and use the proxy's `https://` URL. Restart `jj-server` after changing
its secret files. The module does not open firewall ports.
