{
  description = "Nix flake packaging Google Antigravity Hub and CLI, auto-updated";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    flake-utils.url = "github:numtide/flake-utils";
  };

  outputs =
    { nixpkgs, flake-utils, ... }:
    flake-utils.lib.eachSystem
      [
        "x86_64-linux"
        "aarch64-linux"
        "aarch64-darwin"
      ]
      (
        system:
        let
          pkgs = import nixpkgs {
            inherit system;
            config.allowUnfree = true;
          };
          antigravity-hub = pkgs.callPackage ./pkgs/antigravity-hub { };
          antigravity-cli = pkgs.callPackage ./pkgs/antigravity-cli { };
        in
        {
          packages = {
            default = antigravity-hub;
            inherit antigravity-hub antigravity-cli;
          };

          apps = {
            default = {
              type = "app";
              program = "${antigravity-hub}/bin/antigravity";
              meta.description = "Run Antigravity Hub";
            };
            antigravity-hub = {
              type = "app";
              program = "${antigravity-hub}/bin/antigravity";
              meta.description = "Run Antigravity Hub";
            };
            antigravity-cli = {
              type = "app";
              program = "${antigravity-cli}/bin/agy";
              meta.description = "Run Antigravity CLI";
            };
          };

          devShells.default = pkgs.mkShell {
            packages = with pkgs; [
              curl
              jq
              nixfmt
              shellcheck
            ];
          };
        }
      )
    // {
      overlays.default = final: _prev: {
        antigravity-hub = final.callPackage ./pkgs/antigravity-hub { };
        antigravity-cli = final.callPackage ./pkgs/antigravity-cli { };
      };
    };
}
