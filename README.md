# antigravity-nix

A Nix flake packaging [Google Antigravity](https://antigravity.google) Hub (`antigravity`) and CLI (`agy`), auto-updated twice daily directly from official Google release artifacts.

## Outputs

- `packages.<system>.default` / `.antigravity-hub`
- `packages.<system>.antigravity-cli`
- `apps.<system>.default` / `.antigravity-hub` / `.antigravity-cli`
- `overlays.default` (adds `pkgs.antigravity-hub` and `pkgs.antigravity-cli`)

Supported systems: `x86_64-linux`, `aarch64-linux`, `aarch64-darwin`.

## Usage

### Flake input

```nix
inputs.antigravity-nix = {
  url = "github:stslex/antigravity-nix";
  inputs.nixpkgs.follows = "nixpkgs";
};
```

### NixOS (overlay)

```nix
{ inputs, pkgs, lib, ... }:
{
  nixpkgs.overlays = [ inputs.antigravity-nix.overlays.default ];

  # Antigravity is unfree.
  nixpkgs.config.allowUnfreePredicate =
    pkg: builtins.elem (lib.getName pkg) [ "antigravity-hub" "antigravity-cli" ];

  environment.systemPackages = [
    pkgs.antigravity-hub
    pkgs.antigravity-cli
  ];
}
```

### Ad-hoc

```sh
nix run github:stslex/antigravity-nix#antigravity-hub
nix run github:stslex/antigravity-nix#antigravity-cli
```

## Updating

```sh
./scripts/update.sh        # update both hub and cli
./scripts/update.sh --hub  # update hub only
./scripts/update.sh --cli  # update cli only
```

## Auto-updates

A GitHub Actions workflow (`.github/workflows/update.yml`) runs twice daily at **03:00 and 15:00 UTC**. When either upstream release advances, it:

1. updates `pkgs/antigravity-{hub,cli}/sources.json` from Google's official release manifests,
2. refreshes `nixpkgs` (`nix flake update nixpkgs`),
3. builds and verifies both `.#antigravity-hub` and `.#antigravity-cli`, then
4. commits and pushes.

Trigger manually with:

```sh
gh workflow run update.yml
```

## License

The packaging in this repository is licensed under the [MIT License](./LICENSE).

Google Antigravity itself is not MIT-licensed: it is distributed under Google's Terms of Service and Antigravity Additional Terms of Service (hence `allowUnfree`). This repository does not redistribute binaries; derivations fetch official artifacts directly from `storage.googleapis.com`.
