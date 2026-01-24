#!/bin/bash
set -e

# =============================================================================
# ZMK Local Build Script (Container-based)
# Uses your config/west.yml to initialize the workspace with external modules
# =============================================================================

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ZMK_DIR="${ZMK_DIR:-$HOME/zmk-workspace}"
ZMK_CONFIG_DIR="$SCRIPT_DIR/config"
ARTIFACTS_DIR="$SCRIPT_DIR/artifacts"
LOGS_DIR="$SCRIPT_DIR/logs"
DOCKER_IMAGE="zmkfirmware/zmk-dev-arm:3.5"

# Clear and create logs directory
rm -rf "$LOGS_DIR"
mkdir -p "$LOGS_DIR"

# Define your builds here: "board|shield"
# Testing with stock nice_view first to diagnose garbled display
BUILDS=(
    # "nice_nano_v2|lily58_left nice_view_adapter nice_view"
    # "nice_nano_v2|lily58_right nice_view_adapter nice_view"
    "nice_nano_v2|lily58_left nice_view_adapter nice_epaper"
    "nice_nano_v2|lily58_right nice_view_adapter nice_epaper"
)

# Detect container runtime
CONTAINER_CMD=$(command -v docker || command -v podman) || {
    echo "Error: Neither docker nor podman found."
    exit 1
}

mkdir -p "$ARTIFACTS_DIR"
mkdir -p "$ZMK_DIR"

# Copy config into workspace so west can find it
echo "Syncing config files..."
rsync -a --delete "$ZMK_CONFIG_DIR/" "$ZMK_DIR/config/"

echo "Updating west workspace..."
$CONTAINER_CMD run --rm \
    -v "$ZMK_DIR:/workspace:Z" \
    -w /workspace \
    "$DOCKER_IMAGE" \
    bash -c "west init -l config/ 2>/dev/null || true; west update; west zephyr-export"

# Build each configuration in parallel
build_one() {
    local build="$1"
    IFS='|' read -r board shield <<< "$build"
    local build_name="${shield// /_}-${board}"
    
    echo "🔨 Building: $board with shield: $shield"
    
    $CONTAINER_CMD run --rm \
        -v "$ZMK_DIR:/workspace:Z" \
        -w /workspace \
        -e ZEPHYR_BASE=/workspace/zephyr \
        "$DOCKER_IMAGE" \
        bash -c "west zephyr-export && cd zmk/app && west build -p -d build/$build_name -b $board -- -DSHIELD=\"$shield\" -DZMK_CONFIG=/workspace/config" \
        > "$LOGS_DIR/build_${build_name}.log" 2>&1
    
    local status=$?
    if [ $status -eq 0 ]; then
        cp "$ZMK_DIR/zmk/app/build/$build_name/zephyr/zmk.uf2" "$ARTIFACTS_DIR/${build_name}-zmk.uf2"
        echo "✓ Built: ${build_name}-zmk.uf2"
    else
        echo "❌ Failed: ${build_name}"
        return 1
    fi
}

# Start all builds in parallel
pids=()
for build in "${BUILDS[@]}"; do
    build_one "$build" &
    pids+=($!)
done

# Wait for all builds and track failures
failed_builds=()
for i in "${!pids[@]}"; do
    if ! wait ${pids[$i]}; then
        failed_builds+=("${BUILDS[$i]}")
    fi
done

if [ ${#failed_builds[@]} -gt 0 ]; then
    echo ""
    echo "⚠ Some builds failed:"
    for build in "${failed_builds[@]}"; do
        IFS='|' read -r board shield <<< "$build"
        build_name="${shield// /_}-${board}"
        echo ""
        echo "=== Error output for ${build_name} ==="
        grep -E "(error:|Error|FATAL|failed|parse error)" "$LOGS_DIR/build_${build_name}.log" 2>/dev/null || tail -30 "$LOGS_DIR/build_${build_name}.log"
        echo "=== End error output ==="
    done
    exit 1
fi

echo ""
echo "Done! Artifacts in: $ARTIFACTS_DIR"
ls -la "$ARTIFACTS_DIR"
