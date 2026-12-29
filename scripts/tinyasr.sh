#!/bin/bash
# Prepares the native tinyasr library and model files under .build/vendor/tinyasr.
set -euo pipefail
cd "$(dirname "$0")/.."

root="$PWD/.build/vendor/tinyasr"
commit="c2e03f26442ab2e4b9e14c3919a85eede2f86d84"
packs=(${TINYASR_PACKS:-en-es-it-pt hi-mr-ur})
base="https://huggingface.co/TelegramMessenger/TinyASR/resolve/main/models"

if [[ -d "${CARGO_HOME:-$HOME/.cargo}/bin" ]]; then
  export PATH="${CARGO_HOME:-$HOME/.cargo}/bin:$PATH"
fi

source_dir() {
  [[ -f "$root/src/Cargo.toml" ]] && return
  echo "Fetching tinyasr source…"
  rm -rf "$root/src"
  git clone --quiet --depth 1 --filter=blob:none --sparse \
    https://github.com/dkaraush/tinyasr.git "$root/src"
  git -C "$root/src" sparse-checkout set src include
  if [[ "$(git -C "$root/src" rev-parse HEAD)" != "$commit" ]]; then
    git -C "$root/src" fetch --quiet --depth 1 origin "$commit"
    git -C "$root/src" checkout --quiet "$commit"
  fi
  rm -rf "$root/src/.git"
}

rust_triple() {
  case "$1" in
    arm64 | aarch64) echo "aarch64-apple-darwin" ;;
    x86_64) echo "x86_64-apple-darwin" ;;
    *) echo "$1" ;;
  esac
}

build_lib() {
  local triple
  triple="$(rust_triple "$1")"
  local out="$root/lib/$triple/libtinyasr.a"
  source_dir
  if ! command -v cargo >/dev/null 2>&1; then
    echo "Rust toolchain not found. Install it from https://rustup.rs and rerun." >&2
    exit 1
  fi
  if [[ ! -f "$out" || -n "$(find "$root/src/src" "$root/src/Cargo.toml" -newer "$out" -print -quit 2>/dev/null)" ]]; then
    if command -v rustup >/dev/null 2>&1; then
      rustup target add "$triple" >/dev/null 2>&1 || true
    fi
    echo "Building tinyasr for $triple…"
    (cd "$root/src" && cargo build --release --features c-api --target "$triple")
    mkdir -p "$(dirname "$out")"
    cp "$root/src/target/$triple/release/libtinyasr.a" "$out"
  fi
}

fetch_models() {
  mkdir -p "$root/models"
  local files=("silero_vad.onnx.gz")
  local pack
  for pack in "${packs[@]}"; do files+=("$pack.tzf.gz"); done
  local file plain
  for file in "${files[@]}"; do
    plain="${file%.gz}"
    if [[ ! -s "$root/models/$plain" ]]; then
      echo "Downloading $plain…"
      curl -sSL --fail "$base/$file" -o "$root/models/$file"
      gunzip -f "$root/models/$file"
    fi
    [[ -s "$root/models/$plain" ]] || { echo "Missing tinyasr model $plain" >&2; exit 1; }
  done
}

case "${1:-}" in
  lib) build_lib "${2:-$(uname -m)-apple-darwin}" ;;
  models) fetch_models ;;
  packs) echo "${packs[*]}" ;;
  *)
    echo "Usage: $0 {lib [target-triple]|models|packs}" >&2
    exit 2
    ;;
esac
