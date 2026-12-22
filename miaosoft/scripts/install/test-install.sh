#!/bin/bash
# Runs install.sh with a mocked uname and checks the per-OS install path.
set -eu

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"

fail() {
    echo "FAIL: $1" >&2
    if [ -n "${tmp:-}" ] && [ -f "$tmp/log" ]; then cat "$tmp/log" >&2; fi
    exit 1
}

root="$(mktemp -d)"
trap 'rm -rf "$root"' EXIT

for os in Darwin Linux; do
    case "$os" in
        Darwin) expect="llama-cpp-macos" ;;
        *)      expect="llama-cpp-linux" ;;
    esac
    tmp="$root/$os"
    mkdir -p "$tmp/src" "$tmp/uname"
    cp "$SCRIPT_DIR/install.sh" "$tmp/src/"
    echo "20261222-deadbeef" > "$tmp/src/VERSION"
    echo "binary" > "$tmp/src/llama-cli"
    printf '#!/bin/sh\necho %s\n' "$os" > "$tmp/uname/uname"
    chmod +x "$tmp/uname/uname"

    PATH="$tmp/uname:$PATH" bash "$tmp/src/install.sh" --prefix="$tmp/prefix" --gpu_vendor=apple > "$tmp/log" 2>&1 \
        || fail "$os: install.sh failed"

    target="$tmp/prefix/engine/$expect/apple/20261222-deadbeef"
    [ -f "$target/llama-cli" ] || fail "$os: $target/llama-cli missing"
    [ ! -e "$target/install.sh" ] || fail "$os: install.sh must not be copied"
    grep -qxF "ISTATION_ENGINE_LLAMA_CLI_STARTUP=\"$target/llama-cli\"" "$tmp/prefix/env/llama/apple/20261222-deadbeef" \
        || fail "$os: env file wrong"
    echo "PASS: $os -> $target"
done