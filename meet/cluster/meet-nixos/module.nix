{ config, ... }:
{
  cluster."meet-nixos" = {
    spin = "nixos";
    inputs.channels = [ "nixos-stable" "vpsadminos-staging" ];
    host.target = "37.205.14.113";
    tags = [ "meet-nixos" "meet-master" ];
  };
}
