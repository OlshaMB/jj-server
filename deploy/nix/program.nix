packages:
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.programs.jj-server-client;
in
{
  options.programs.jj-server-client = {
    enable = lib.mkEnableOption "the jj-server client and its on-demand cache daemon";
    package = lib.mkPackageOption packages.${pkgs.stdenv.hostPlatform.system} "jj" { };
  };

  config = lib.mkIf cfg.enable {
    environment.systemPackages = [ cfg.package ];
  };
}
