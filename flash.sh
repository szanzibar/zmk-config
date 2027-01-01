#!/bin/bash
# Flashes the right half, then the left one. `./flash.sh settings_reset` clears both halves instead.
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")"
DEVICE=/dev/disk/by-label/NICENANO

connected() {
    [ -e "$DEVICE" ] || [ -d /Volumes/NICENANO ]
}

# Prints where the bootloader's drive is mounted, and mounts it first on Linux.
volume() {
    if [ -e "$DEVICE" ]; then
        findmnt -rno TARGET -S "$(readlink -f "$DEVICE")" ||
            { udisksctl mount -b "$DEVICE" >&2 && findmnt -rno TARGET -S "$(readlink -f "$DEVICE")"; }
    else
        ls -d /Volumes/NICENANO 2> /dev/null
    fi
}

for half in right left; do
    firmware="artifacts/${1:-lily58_$half}.uf2"
    [ -f "$firmware" ] || { echo "$firmware is missing, run ./build-local.sh first"; exit 1; }

    echo "Connect only the $half half and double-tap its reset button."
    until target=$(volume); do sleep 0.5; done

    echo "Flashing $firmware..."
    # The half restarts as soon as it has the whole file, which can make the copy report an error.
    { cp -X "$firmware" "$target/" 2> /dev/null || cp "$firmware" "$target/"; sync; } 2> /dev/null || true

    for _ in $(seq 30); do
        connected || break
        sleep 0.5
    done
    if connected; then
        echo "The $half half did not restart, so it was not flashed. Double-tap reset and run this again."
        exit 1
    fi
    echo "The $half half is done."
done
