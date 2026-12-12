{ config, ... }:
{
  cluster."test-jvb01" = {
    spin = "nixos";
    swpins.channels = [ "nixos-stable" "vpsadminos-staging" ];
    host.target = "37.205.14.250";
    tags = [ "test-meet" ];
  };
}
