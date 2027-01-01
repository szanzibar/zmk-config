#!/bin/bash
# Builds every entry of build.yaml in ZMK's own container and puts the firmware in artifacts/.
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")"
WORKSPACE="${ZMK_DIR:-$HOME/zmk-workspace}"
mkdir -p artifacts logs "$WORKSPACE"

in_container() {
    docker run --rm -u "$(id -u):$(id -g)" -e HOME=/tmp \
        -v "$WORKSPACE:/workspace" \
        -v "$PWD/config:/workspace/config:ro" \
        -v "$PWD:/zmk-config:ro" \
        -w /workspace zmkfirmware/zmk-build-arm:4.1 "$@"
}

if ! cmp -s config/west.yml "$WORKSPACE/fetched-west.yml"; then
    echo "Fetching ZMK..."
    [ -d "$WORKSPACE/.west" ] || in_container west init -l config > /dev/null
    in_container west update --narrow --fetch-opt=--depth=1 > logs/fetch.log 2>&1
    cp config/west.yml "$WORKSPACE/fetched-west.yml"
fi

build() {
    local name="$1" board="$2" shield="$3"
    rm -f "artifacts/$name.uf2"
    if in_container sh -c 'west zephyr-export && exec west build "$@"' build \
        -p auto -s zmk/app -d "build/$name" -b "$board" -- \
        -DSHIELD="$shield" -DZMK_CONFIG=/workspace/config -DZMK_EXTRA_MODULES=/zmk-config \
        > "logs/$name.log" 2>&1; then
        cp "$WORKSPACE/build/$name/zephyr/zmk.uf2" "artifacts/$name.uf2"
        echo "Built artifacts/$name.uf2"
    else
        echo "Failed $name, see logs/$name.log"
        grep -E "error:|Error|FATAL|failed" "logs/$name.log" | head -20 || tail -30 "logs/$name.log"
        return 1
    fi
}

targets=$(in_container python3 -c '
import yaml
for build in yaml.safe_load(open("/zmk-config/build.yaml"))["include"]:
    print(build["artifact-name"], build["board"], build["shield"], sep="|")
')

pids=()
while IFS='|' read -r name board shield; do
    build "$name" "$board" "$shield" < /dev/null &
    pids+=($!)
done <<< "$targets"

status=0
for pid in "${pids[@]}"; do
    wait "$pid" || status=1
done
exit $status
