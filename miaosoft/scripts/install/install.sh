#!/bin/bash
set -e

# ============================================================
#  llama.cpp linux/macOS install script
#  reads version from VERSION file in the same directory
#  copies all files/folders from the script directory to $PREFIX/engine/llama-cpp-{linux,macos}/{gpu_vendor}/{version}
#  writes env vars to
#    $PREFIX/env/llama/{gpu_vendor}/VERSION   (version number)
#    $PREFIX/env/llama/{gpu_vendor}/{version}  (env variables)
# ============================================================

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"

# ----------------------------------------------------------
#  read version from VERSION file
# ----------------------------------------------------------
if [ ! -f "$SCRIPT_DIR/VERSION" ]; then
    echo "error: VERSION file not found in $SCRIPT_DIR"
    exit 1
fi
VERSION=$(cat "$SCRIPT_DIR/VERSION" | tr -d '[:space:]')
if [ -z "$VERSION" ]; then
    echo "error: VERSION file is empty"
    exit 1
fi

# ----------------------------------------------------------
#  parse arguments
# ----------------------------------------------------------
PREFIX=""
GPU_VENDOR=""

while [ $# -gt 0 ]; do
    case "$1" in
        --prefix=*)  PREFIX="${1#*=}" ;;
        --prefix)    PREFIX="$2"; shift ;;
        --gpu_vendor=*) GPU_VENDOR="${1#*=}" ;;
        --gpu_vendor)   GPU_VENDOR="$2"; shift ;;
        --help|-h)
            cat << 'HELP'
===============================================================
  llama.cpp Linux/macOS Install Script
===============================================================

  Reads version from VERSION file in script directory.
  Copies all files and folders from this directory to the engine folder.

  USAGE:
    ./install.sh --prefix=PATH --gpu_vendor=VENDOR

  OPTIONS:
    --prefix=PATH           Installation root directory (required)
    --gpu_vendor=VENDOR     GPU vendor name for GPU selection (required)

  FILES INSTALLED TO:
    {PREFIX}/engine/llama-cpp-{linux,macos}/{gpu_vendor}/{version}/

  ENVIRONMENT VARIABLES WRITTEN TO {PREFIX}/env/llama/{gpu_vendor}:
    {PREFIX}/env/llama/{gpu_vendor}/VERSION      (version number)
    {PREFIX}/env/llama/{gpu_vendor}/{version}     (env variables)

  EXAMPLES:
    ./install.sh --prefix=/opt/istation --gpu_vendor=nvidia
    ./install.sh --prefix=/opt/istation --gpu_vendor=apple   (macOS)
    ./install.sh --help
===============================================================
HELP
            exit 0
            ;;
        *)
            echo "unknown option: $1"
            echo "try ./install.sh --help"
            exit 1
            ;;
    esac
    shift
done

# ----------------------------------------------------------
#  validate required arguments
# ----------------------------------------------------------
if [ -z "$PREFIX" ]; then
    echo "error: --prefix is required"
    echo "try ./install.sh --help"
    exit 1
fi
if [ -z "$GPU_VENDOR" ]; then
    echo "error: --gpu_vendor is required"
    echo "try ./install.sh --help"
    exit 1
fi

ISTATION_HOME="$PREFIX"
ENGINE_DIR="$ISTATION_HOME/engine"

# macOS installs under llama-cpp-macos, everything else under llama-cpp-linux
case "$(uname -s)" in
    Darwin) ENGINE_NAME="llama-cpp-macos" ;;
    *)      ENGINE_NAME="llama-cpp-linux" ;;
esac

# ----------------------------------------------------------
#  write env variables
# ----------------------------------------------------------
TARGET_DIR="$ENGINE_DIR/$ENGINE_NAME/$GPU_VENDOR/$VERSION"
STARTUP_CLI="$TARGET_DIR/llama-cli"
STARTUP_SERVER="$TARGET_DIR/llama-server"

GPU_VENDOR_DIR="$ISTATION_HOME/env/llama/$GPU_VENDOR"
mkdir -p "$GPU_VENDOR_DIR"

# VERSION file: version number only
echo "$VERSION" > "$GPU_VENDOR_DIR/VERSION"
echo "[write] $GPU_VENDOR_DIR/VERSION"

# {version} file: env variables
ENV_FILE="$GPU_VENDOR_DIR/$VERSION"

set_env() {
    local key="$1"
    local value="$2"
    echo "[setenv] $key=$value"
    if [ -f "$ENV_FILE" ]; then
        # drop any existing line for this key by rewriting the file.
        # grep + cat (instead of `sed -i`) avoids "Operation not permitted"
        # warnings on mounted/NTFS/drvfs filesystems where sed cannot restore
        # file permissions in place; writing back with cat keeps the original
        # inode and permissions. `|| true` guards set -e when grep has no match.
        local tmp
        tmp=$(mktemp)
        grep -v "^$key=" "$ENV_FILE" > "$tmp" || true
        cat "$tmp" > "$ENV_FILE"
        rm -f "$tmp"
    fi
    echo "$key=\"$value\"" >> "$ENV_FILE"
}

set_env ISTATION_HOME "$ISTATION_HOME"
set_env ISTATION_ENGINE_LLAMA_CLI_STARTUP "$STARTUP_CLI"
set_env ISTATION_ENGINE_LLAMA_SERVER_STARTUP "$STARTUP_SERVER"

# ----------------------------------------------------------
#  create target directory and copy files and folders
# ----------------------------------------------------------
if [ ! -d "$TARGET_DIR" ]; then
    echo "[mkdir] $TARGET_DIR"
    mkdir -p "$TARGET_DIR"
fi

echo "[src] $SCRIPT_DIR"
echo "[dst] $TARGET_DIR"
echo ""

FILE_COUNT=0
DIR_COUNT=0
for f in "$SCRIPT_DIR"/*; do
    [ -e "$f" ] || continue
    fname=$(basename "$f")
    # skip the install scripts and VERSION
    case "$fname" in
        install.sh|install.bat|test-install.sh|VERSION) continue ;;
    esac
    if [ -d "$f" ]; then
        DIR_COUNT=$((DIR_COUNT + 1))
        echo "[copy] $fname/"
        cp -rf "$f" "$TARGET_DIR/"
    else
        FILE_COUNT=$((FILE_COUNT + 1))
        echo "[copy] $fname"
        cp -f "$f" "$TARGET_DIR/"
    fi
done

echo ""
echo "done, $FILE_COUNT files and $DIR_COUNT folders copied."
