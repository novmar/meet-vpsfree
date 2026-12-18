{ config, ... }:
{
  cluster."test-meet" = {
    spin = "nixos";
    inputs.channels = [ "nixos-stable" "vpsadminos-staging" ];
    host.target = "37.205.13.90";
    tags = [ "test-meet" ];
  };
}
