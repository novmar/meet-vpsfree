{ config, ... }:
{
  cluster."jvb7" = {
    spin = "nixos";
    swpins.channels = [ "nixos-stable" "vpsadminos-staging" ];
    host.target = "37.205.14.214";
    tags = [ "meet-jvb" "meet-nixos" ];
  };
}
