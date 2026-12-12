{ config, ... }:
let
  nixpkgsBranch = branch: {
    type = "git-rev";
    git-rev = {
      url = "https://github.com/NixOS/nixpkgs";
      update.ref = "refs/heads/${branch}";
    };
  };
  vpsadminosBranch = branch: {
    type = "git-rev";
    git-rev = {
      url = "https://github.com/vpsfreecz/vpsadminos";
      update.ref = "refs/heads/${branch}";
    };
  };
in {
  confctl.swpins.channels = {
    nixos-stable = { nixpkgs = nixpkgsBranch "nixos-26.11"; };
    vpsadminos-staging = { vpsadminos = vpsadminosBranch "staging"; };
  };
}
