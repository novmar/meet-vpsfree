{
  description = "meet.vpsfree.cz (confctl flake)";

  inputs = {
    # v4 drops swpins compatibility and is unreleased; bump deliberately
    confctl.url = "github:vpsfreecz/confctl/v3.0.0";
    # Only for confctl's own evaluation, machines use the channels below
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

    # confctl migrate swpins-to-flakes: BEGIN inputs
    # Must stay a flake input: confctl builds NixOS machines via its lib.nixosSystem
    "nixpkgs__nixos-stable".url = "github:NixOS/nixpkgs/nixos-26.11";

    # Not "vpsadminos": confctl's own vpsadminos input would take that lock node name and
    # confctl v3 records inputs-info by node name, i.e. the wrong revision
    vpsadminosStaging = {
      url = "github:vpsfreecz/vpsadminos/staging";
      flake = false;
    };

    # confctl migrate swpins-to-flakes: END inputs
  };

  outputs = inputs@{ self, confctl, ... }:
    let
      channels = {
        # confctl migrate swpins-to-flakes: BEGIN channels
        "nixos-stable" = {
          nixpkgs = "nixpkgs__nixos-stable";
        };

        "vpsadminos-staging" = {
          vpsadminos = "vpsadminosStaging";
        };

        # confctl migrate swpins-to-flakes: END channels
      };
    in
    {
      confctl = confctl.lib.mkConfctlOutputs {
        confDir = ./.;
        inherit inputs channels;
      };

      devShells.x86_64-linux.default = confctl.lib.mkConfigDevShell {
        system = "x86_64-linux";
        mode = "minimal";
      };
    };
}
