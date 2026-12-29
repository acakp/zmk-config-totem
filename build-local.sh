#!/usr/bin/env bash
# Build Totem ZMK firmware locally using the same Docker image and west
# commands as the "Build ZMK firmware" GitHub Action (see build.yaml).
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
IMAGE="${ZMK_DOCKER_IMAGE:-zmkfirmware/zmk-build-arm:stable}"
WORKSPACE="${ZMK_WORKSPACE:-$HOME/zmk-workspace}"
FIRMWARE_DIR="${ZMK_FIRMWARE_DIR:-$REPO_DIR/firmware}"

TARGET=both
UPDATE=0

usage() {
    cat <<'EOF'
Usage: ./build-local.sh [left|right|both] [--update]

Builds Totem ZMK firmware with the zmkfirmware/zmk-build-arm Docker image.
Outputs totem_left.uf2 and totem_right.uf2 into ./firmware/ by default.

Options:
  left|right|both   Which half to build (default: both)
  --update          Re-run 'west update' to refresh ZMK/Zephyr modules
                    (needed after changing config/west.yml)

Environment:
  ZMK_WORKSPACE     West workspace directory (default: ~/zmk-workspace)
  ZMK_FIRMWARE_DIR  Output directory for .uf2 files (default: ./firmware)
  ZMK_DOCKER_IMAGE  Docker image (default: zmkfirmware/zmk-build-arm:stable)
EOF
}

for arg in "$@"; do
    case "$arg" in
        left|right|both) TARGET="$arg" ;;
        --update) UPDATE=1 ;;
        -h|--help) usage; exit 0 ;;
        *) echo "Unknown argument: $arg" >&2; usage >&2; exit 1 ;;
    esac
done

if ! command -v docker >/dev/null 2>&1; then
    echo "docker is required but not installed." >&2
    exit 1
fi

mkdir -p "$WORKSPACE" "$FIRMWARE_DIR"

run_west() {
    docker run --rm \
        -e HOME=/workspace/.home \
        -v "$REPO_DIR/config:/workspace/config:ro" \
        -v "$WORKSPACE:/workspace" \
        -w /workspace \
        "$IMAGE" "$@"
}

# One-time workspace setup, or explicit refresh with --update.
if [ ! -f "$WORKSPACE/.west/config" ]; then
    echo "Initializing west workspace in $WORKSPACE (first run takes a while)..."
    run_west sh -c 'west init -l config && west update --fetch-opt=--filter=tree:0 && west zephyr-export'
elif [ "$UPDATE" -eq 1 ]; then
    echo "Updating west modules..."
    run_west sh -c 'west update --fetch-opt=--filter=tree:0 && west zephyr-export'
fi

build_half() {
    local side="$1"
    local extra_west_args=""
    local output

    if [ "$side" = left ]; then
        # Left half has the ZMK Studio RPC snippet, per build.yaml.
        extra_west_args="-S studio-rpc-usb-uart"
    fi

    echo "Building $side half..."
    run_west sh -c "west zephyr-export && west build -s zmk/app -d build/$side -b xiao_ble//zmk $extra_west_args -- -DZMK_CONFIG=/workspace/config -DSHIELD=totem_$side"

    output="$FIRMWARE_DIR/totem_${side}.uf2"
    cp "$WORKSPACE/build/$side/zephyr/zmk.uf2" "$output"
    echo "Wrote $output"
}

case "$TARGET" in
    left)  build_half left ;;
    right) build_half right ;;
    both)  build_half left; build_half right ;;
esac
