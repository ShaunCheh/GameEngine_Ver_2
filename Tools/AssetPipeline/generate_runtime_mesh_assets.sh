#!/bin/sh
set -eu

PROJECT_ROOT="${1:-$(cd "$(dirname "$0")/../.." && pwd)}"
SWIFTC_BIN="${TOOLCHAIN_DIR:-}/usr/bin/swiftc"
HOST_SDKROOT="$(xcrun --sdk macosx --show-sdk-path)"
IMPORTER_BIN="$(mktemp "${TMPDIR:-/tmp}/obj-mesh-importer.XXXXXX")"

cleanup() {
    rm -f "$IMPORTER_BIN"
}

trap cleanup EXIT

if [ ! -x "$SWIFTC_BIN" ]; then
    SWIFTC_BIN="$(xcrun --find swiftc)"
fi

"$SWIFTC_BIN" \
    -sdk "$HOST_SDKROOT" \
    "$PROJECT_ROOT/GameEngine_Ver_2/Runtime/Assets/MeshRuntimeAsset.swift" \
    "$PROJECT_ROOT/GameEngine_Ver_2/Runtime/Assets/MeshAssetManifest.swift" \
    "$PROJECT_ROOT/Tools/AssetPipeline/ObjMeshImporter.swift" \
    -o "$IMPORTER_BIN"

"$IMPORTER_BIN" \
    --source-root "$PROJECT_ROOT" \
    --input "$PROJECT_ROOT/GameEngine_Ver_2/Assets/LowPolyCar1.obj" \
    --output-dir "$PROJECT_ROOT/GameEngine_Ver_2/Assets/RuntimeMeshes" \
    --manifest "$PROJECT_ROOT/GameEngine_Ver_2/Assets/RuntimeMeshes/mesh_manifest.json" \
    --asset-id low_poly_car_1 \
    --display-name "Low Poly Car 1" \
    --bundle-subdirectory "Assets/RuntimeMeshes"
