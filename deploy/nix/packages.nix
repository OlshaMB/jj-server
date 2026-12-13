{
  pkgs,
  src,
  toolchain,
}:
let
  inherit (pkgs) lib;
  rust = pkgs.rust-bin.fromRustupToolchain (
    toolchain
    // {
      profile = "minimal";
      components = [ ];
    }
  );
  rustPlatform = pkgs.makeRustPlatform {
    cargo = rust;
    rustc = rust;
  };
  cargoSource = lib.fileset.toSource {
    root = src;
    fileset = lib.fileset.unions (
      map (path: src + path) [
        "/Cargo.toml"
        "/Cargo.lock"
        "/.cargo"
        "/cli"
        "/common"
        "/daemon"
        "/lib"
        "/server"
        "/testutils"
        "/thin"
        "/xtask"
      ]
    );
  };
  versionOf =
    crate: (builtins.fromTOML (builtins.readFile (src + "/${crate}/Cargo.toml"))).package.version;
  build =
    {
      pname,
      version,
      mainProgram,
      cargoBuildFlags,
      binaries,
    }:
    rustPlatform.buildRustPackage {
      inherit pname version cargoBuildFlags;
      src = cargoSource;
      cargoLock.lockFile = src + "/Cargo.lock";
      nativeBuildInputs = [
        pkgs.cmake
        pkgs.pkg-config
        pkgs.protobuf
      ];
      # Use the Cargo-pinned AWS-LC and bundled SQLite, as in the container build.
      dontCargoUseSystemLibs = true;
      # Integration tests build and start additional services; leave those to CI.
      doCheck = false;
      doInstallCheck = true;
      installCheckPhase = ''
        runHook preInstallCheck
        ${lib.concatMapStringsSep "\n" (bin: ''"$out/bin/${bin}" --help > /dev/null'') binaries}
        runHook postInstallCheck
      '';
      meta = {
        inherit mainProgram;
        license = lib.licenses.asl20;
        platforms = lib.platforms.linux;
      };
    };
in
rec {
  jj-server = build {
    pname = "jj-server";
    version = versionOf "server";
    mainProgram = "jj-server";
    cargoBuildFlags = [
      "-p"
      "jj-server"
      "--bin"
      "jj-server"
    ];
    binaries = [ "jj-server" ];
  };

  jj = build {
    pname = "jj-server-cli";
    version = versionOf "cli";
    mainProgram = "jj";
    cargoBuildFlags = [
      "-p"
      "cli"
      "-p"
      "jj-server-daemon"
      "--bins"
    ];
    binaries = [
      "jj"
      "jj-server-daemon"
    ];
  };

  default = jj-server;
}
