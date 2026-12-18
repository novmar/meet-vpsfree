{ config, ... }:
{
  cluster."jvb3" = {
    spin = "nixos";
    inputs.channels = [ "nixos-stable" "vpsadminos-staging" ];
    host.target = "37.205.14.163";
    tags = [ "meet-jvb" "meet-nixos" ];
  };
}
