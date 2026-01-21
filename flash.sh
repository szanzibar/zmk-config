#!/bin/bash
set -e

# =============================================================================
# ZMK Flash Script for nice_nano (Async)
# Watches for nice_nano devices and flashes both sides concurrently
# =============================================================================

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ARTIFACTS_DIR="$SCRIPT_DIR/artifacts"

# Get the two most recently modified .uf2 files
RECENT_FILES=($(ls -t "$ARTIFACTS_DIR"/*.uf2 2>/dev/null | head -2))

if [ ${#RECENT_FILES[@]} -lt 2 ]; then
    echo "❌ Error: Need at least 2 .uf2 files in artifacts/"
    exit 1
fi

# Figure out which is left and which is right
for f in "${RECENT_FILES[@]}"; do
    if [[ "$(basename "$f")" == *"right"* ]]; then
        RIGHT_FW="$f"
    elif [[ "$(basename "$f")" == *"left"* ]]; then
        LEFT_FW="$f"
    fi
done

# Validate we found both
if [ -z "$RIGHT_FW" ] || [ -z "$LEFT_FW" ]; then
    echo "❌ Error: Could not find both 'left' and 'right' firmware in the 2 most recent files:"
    echo "   ${RECENT_FILES[0]}"
    echo "   ${RECENT_FILES[1]}"
    exit 1
fi

echo "========================================"
echo "ZMK Flash Script (Async)"
echo "========================================"
echo "Right firmware: $(basename "$RIGHT_FW")"
echo "Left firmware:  $(basename "$LEFT_FW")"
echo "========================================"
echo ""
echo "Connect both keyboards in bootloader mode."
echo "You can connect them at the same time!"
echo ""

# Track state
RIGHT_DONE=false
LEFT_DONE=false
FLASHED_VOLUMES=""

flash_firmware() {
    local volume_path="$1"
    local fw_file="$2"
    local side="$3"
    
    echo "📦 [$side] Flashing to $volume_path..."
    if cp "$fw_file" "$volume_path/" 2>/dev/null; then
        echo "✓ [$side] Done!"
    else
        echo "⚠ [$side] Copy may have failed (device likely rebooted - this is normal)"
    fi
}

# Main loop - watch for devices
while [ "$RIGHT_DONE" = false ] || [ "$LEFT_DONE" = false ]; do
    # Find all NICENANO volumes
    for volume in /Volumes/NICENANO*; do
        [ -d "$volume" ] || continue
        
        # Skip if we've already started flashing this volume
        if echo "$FLASHED_VOLUMES" | grep -q "$volume"; then
            continue
        fi
        
        # Determine which side to flash based on what's left
        if [ "$RIGHT_DONE" = false ]; then
            FLASHED_VOLUMES="$FLASHED_VOLUMES $volume"
            flash_firmware "$volume" "$RIGHT_FW" "RIGHT" &
            RIGHT_DONE=true
            echo "⏳ Waiting for LEFT side..."
        elif [ "$LEFT_DONE" = false ]; then
            FLASHED_VOLUMES="$FLASHED_VOLUMES $volume"
            flash_firmware "$volume" "$LEFT_FW" "LEFT" &
            LEFT_DONE=true
        fi
    done
    
    sleep 0.3
done

# Wait for background jobs to finish
wait

echo ""
echo "========================================"
echo "✅ Both sides flashed successfully!"
echo "========================================"
