{
  description = "jj-server packages, NixOS service, and development shell";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    rust-overlay = {
      url = "github:oxalica/rust-overlay";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    {
      nixpkgs,
      rust-overlay,
      ...
    }:
    let
      systems = [
        "x86_64-linux"
        "aarch64-linux"
      ];
      forAllSystems =
        f:
        nixpkgs.lib.genAttrs systems (
          system:
          f (
            import nixpkgs {
              inherit system;
              overlays = [ (import rust-overlay) ];
            }
          )
        );
      toolchain = (builtins.fromTOML (builtins.readFile ./rust-toolchain.toml)).toolchain;
      packages = forAllSystems (
        pkgs:
        import ./deploy/nix/packages.nix {
          inherit pkgs toolchain;
          src = ./.;
        }
      );
    in
    {
      inherit packages;

      nixosModules = rec {
        jj-server = import ./deploy/nix/service.nix packages;
        jj-server-client = import ./deploy/nix/program.nix packages;
        default.imports = [
          jj-server
          jj-server-client
        ];
      };

      devShells = forAllSystems (pkgs: {
        default = pkgs.mkShell {
          packages = [
            (pkgs.rust-bin.fromRustupToolchain (
              toolchain
              // {
                components = (toolchain.components or [ ]) ++ [
                  "rust-src"
                  "rust-analyzer"
                ];
              }
            ))
            pkgs.cargo-nextest
            pkgs.cmake
            pkgs.git # tests run git init and git import
            pkgs.pkg-config
            pkgs.protobuf
          ];
        };
      });
    };
}
