{ config, ... }:
{
  cluster."jvb1" = {
    spin = "nixos";
    inputs.channels = [ "nixos-stable" "vpsadminos-staging" ];
    host.target = "37.205.14.138";
    tags = [ "meet-jvb" "meet-nixos" ];
  };
}
