{ config, ... }:
{
  cluster."jvb10" = {
    spin = "nixos";
    swpins.channels = [ "nixos-stable" "vpsadminos-staging" ];
    host.target = "37.205.14.250";
    tags = [ "meet-jvb" "meet-nixos" ];
  };
}
