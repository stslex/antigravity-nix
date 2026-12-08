#!/usr/bin/env bash
# Update pkgs/antigravity-hub/sources.json and pkgs/antigravity-cli/sources.json
# from official Google release feeds.
#
# Usage:
#   ./scripts/update.sh          # update both hub and cli
#   ./scripts/update.sh --hub    # update hub only
#   ./scripts/update.sh --cli    # update cli only
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
root="$here/.."

do_hub=true
do_cli=true

case "${1:-}" in
  "") ;;
  --hub) do_cli=false ;;
  --cli) do_hub=false ;;
  *)
    echo "usage: $0 [--hub|--cli]" >&2
    exit 1
    ;;
esac

# --- antigravity-hub ----------------------------------------------------------
update_hub() {
  local sources_file="$root/pkgs/antigravity-hub/sources.json"
  local manifest_base="https://antigravity-hub-auto-updater-974169037036.us-central1.run.app/manifest"
  local download_base="https://storage.googleapis.com/antigravity-public/antigravity-hub"

  read_hub_manifest() {
    local name="$1"
    local body ver url seg bid
    body="$(curl -fsSL "$manifest_base/$name.yml")"
    ver="$(sed -n 's/^version:[[:space:]]*//p' <<<"$body" | head -n1 | tr -d '\r')"
    url="$(grep -oE 'https://storage\.googleapis\.com/antigravity-public/antigravity-hub/[^[:space:]]+' <<<"$body" | head -n1 | tr -d '\r')"
    if [[ -z "$ver" || -z "$url" ]]; then
      echo "error: failed to parse $name.yml manifest" >&2
      return 1
    fi
    seg="$(cut -d/ -f6 <<<"$url")"
    if [[ "$seg" != "${ver}-"* ]]; then
      echo "error: unexpected release segment '$seg' for version '$ver' in $url" >&2
      return 1
    fi
    bid="${seg#"${ver}-"}"
    if [[ ! "$bid" =~ ^[0-9]+$ ]]; then
      echo "error: unexpected buildId '$bid' in $url" >&2
      return 1
    fi
    printf '%s %s\n' "$ver" "$bid"
  }

  local linux_ver linux_bid mac_ver mac_bid
  read -r linux_ver linux_bid < <(read_hub_manifest latest-x64-linux)
  read -r mac_ver mac_bid < <(read_hub_manifest latest-arm64-mac)

  # All platforms share one version-buildId. If one platform is still rolling out,
  # skip cleanly so the next scheduled run picks it up without failing CI.
  if [[ "$linux_ver-$linux_bid" != "$mac_ver-$mac_bid" ]]; then
    echo "antigravity-hub: Linux ($linux_ver-$linux_bid) and macOS ($mac_ver-$mac_bid) releases differ, skipping for now"
    return 0
  fi

  local cur_ver="" cur_bid=""
  if [[ -f "$sources_file" ]]; then
    cur_ver="$(jq -r '.version // ""' "$sources_file")"
    cur_bid="$(jq -r '.buildId // ""' "$sources_file")"
  fi

  if [[ "$cur_ver" == "$linux_ver" && "$cur_bid" == "$linux_bid" ]]; then
    echo "antigravity-hub: already up to date at $linux_ver ($linux_bid)"
    return 0
  fi

  declare -A platform_paths=(
    [x86_64-linux]="linux-x64/Antigravity.tar.gz"
    [aarch64-linux]="linux-arm/Antigravity.tar.gz"
    [aarch64-darwin]="darwin-arm/Antigravity.zip"
  )

  local out
  out="$(jq -n --arg v "$linux_ver" --arg b "$linux_bid" '{version: $v, buildId: $b, platforms: {}}')"

  local sys url hash
  for sys in x86_64-linux aarch64-linux aarch64-darwin; do
    url="$download_base/${linux_ver}-${linux_bid}/${platform_paths[$sys]}"
    if [[ "$url" != "$download_base/"* ]]; then
      echo "error: unexpected download URL: $url" >&2
      return 1
    fi
    hash="$(nix --extra-experimental-features nix-command store prefetch-file --json "$url" | jq -r .hash)"
    out="$(jq --arg sys "$sys" --arg url "$url" --arg hash "$hash" \
      '.platforms[$sys] = {url: $url, hash: $hash}' <<<"$out")"
  done

  local tmp
  tmp="$(mktemp "$sources_file.XXXXXX")"
  jq -S . <<<"$out" >"$tmp"
  mv "$tmp" "$sources_file"

  echo "antigravity-hub: updated ${cur_ver:-none} -> $linux_ver ($linux_bid)"
}

# --- antigravity-cli ----------------------------------------------------------
update_cli() {
  local sources_file="$root/pkgs/antigravity-cli/sources.json"
  local base_url="https://storage.googleapis.com/antigravity-public/antigravity-cli"

  local latest
  latest="$(curl -fsSL "$base_url/latest" | tr -d '[:space:]')"
  if [[ -z "$latest" ]]; then
    echo "error: empty version from $base_url/latest" >&2
    return 1
  fi

  local cur_ver=""
  if [[ -f "$sources_file" ]]; then
    cur_ver="$(jq -r '.version // ""' "$sources_file")"
  fi

  if [[ "$cur_ver" == "$latest" ]]; then
    echo "antigravity-cli: already up to date at $latest"
    return 0
  fi

  local manifest
  manifest="$(curl -fsSL "$base_url/$latest/manifest.json")"

  declare -A platforms=(
    [x86_64-linux.glibc]="linux-x64"
    [x86_64-linux.musl]="linux-x64-musl"
    [aarch64-linux.glibc]="linux-arm"
    [aarch64-linux.musl]="linux-arm-musl"
    [aarch64-darwin.libSystem]="darwin-arm"
  )

  local out
  out="$(jq -n --arg v "$latest" '{version: $v, platforms: {}}')"

  local key entry url raw_sha512 sri
  for key in x86_64-linux.glibc x86_64-linux.musl aarch64-linux.glibc aarch64-linux.musl aarch64-darwin.libSystem; do
    entry="$(jq -e --arg p "${platforms[$key]}" '.platforms[$p]' <<<"$manifest")"
    url="$(jq -r .url <<<"$entry")"
    if [[ "$url" != "$base_url/"* ]]; then
      echo "error: unexpected download URL: $url" >&2
      return 1
    fi
    raw_sha512="$(jq -r .sha512 <<<"$entry")"
    sri="$(nix --extra-experimental-features nix-command hash convert \
      --hash-algo sha512 --to sri "$raw_sha512")"
    out="$(jq --arg sys "${key%.*}" --arg libc "${key#*.}" \
      --arg url "$url" --arg hash "$sri" \
      '.platforms[$sys][$libc] = {url: $url, hash: $hash}' <<<"$out")"
  done

  local tmp
  tmp="$(mktemp "$sources_file.XXXXXX")"
  jq -S . <<<"$out" >"$tmp"
  mv "$tmp" "$sources_file"

  echo "antigravity-cli: updated ${cur_ver:-none} -> $latest"
}

if [[ "$do_hub" == true ]]; then
  update_hub
fi
if [[ "$do_cli" == true ]]; then
  update_cli
fi
