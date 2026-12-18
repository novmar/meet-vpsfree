{ config, ... }:
{
  cluster."jvb10" = {
    spin = "nixos";
    inputs.channels = [ "nixos-stable" "vpsadminos-staging" ];
    host.target = "37.205.14.250";
    tags = [ "meet-jvb" "meet-nixos" ];
  };
}
