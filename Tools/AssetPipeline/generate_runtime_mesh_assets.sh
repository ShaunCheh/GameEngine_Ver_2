#!/bin/sh
set -eu

PROJECT_ROOT="${1:-$(cd "$(dirname "$0")/../.." && pwd)}"
HOST_SDKROOT="$(xcrun --sdk macosx --show-sdk-path)"
HOST_SWIFTC_BIN="$(xcrun --sdk macosx --find swiftc)"
GENERATED_ASSET_WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/runtime-mesh-assets.XXXXXX")"
IMPORTER_BIN="$GENERATED_ASSET_WORK_DIR/obj-mesh-importer"
TRACK_GENERATOR_BIN="$GENERATED_ASSET_WORK_DIR/oval-track-obj-generator"
GENERATED_TRACK_OBJ="$GENERATED_ASSET_WORK_DIR/stadium_oval_track.obj"
RUNTIME_MESH_OUTPUT_DIR="$PROJECT_ROOT/GameEngine_Ver_2/Assets/RuntimeMeshes"
MESH_MANIFEST_PATH="$RUNTIME_MESH_OUTPUT_DIR/mesh_manifest.json"

cleanup() {
    rm -rf "$GENERATED_ASSET_WORK_DIR"
}

trap cleanup EXIT

compile_host_tool() {
    output_bin="$1"
    shift

    SDKROOT="$HOST_SDKROOT" \
    "$HOST_SWIFTC_BIN" \
        -sdk "$HOST_SDKROOT" \
        "$@" \
        -o "$output_bin"
}

import_mesh_asset() {
    input_obj="$1"
    asset_id="$2"
    display_name="$3"
    source_relative_path_override="${4:-}"

    if [ -n "$source_relative_path_override" ]; then
        "$IMPORTER_BIN" \
            --source-root "$PROJECT_ROOT" \
            --input "$input_obj" \
            --output-dir "$RUNTIME_MESH_OUTPUT_DIR" \
            --manifest "$MESH_MANIFEST_PATH" \
            --asset-id "$asset_id" \
            --display-name "$display_name" \
            --bundle-subdirectory "Assets/RuntimeMeshes" \
            --source-relative-path "$source_relative_path_override"
        return
    fi

    "$IMPORTER_BIN" \
        --source-root "$PROJECT_ROOT" \
        --input "$input_obj" \
        --output-dir "$RUNTIME_MESH_OUTPUT_DIR" \
        --manifest "$MESH_MANIFEST_PATH" \
        --asset-id "$asset_id" \
        --display-name "$display_name" \
        --bundle-subdirectory "Assets/RuntimeMeshes"
}

compile_host_tool \
    "$TRACK_GENERATOR_BIN" \
    "$PROJECT_ROOT/GameEngine_Ver_2/Shared/Racing/OvalTrackSpecification.swift" \
    "$PROJECT_ROOT/Tools/AssetPipeline/OvalTrackOBJGenerator.swift"

compile_host_tool \
    "$IMPORTER_BIN" \
    "$PROJECT_ROOT/GameEngine_Ver_2/Runtime/Assets/MeshRuntimeAsset.swift" \
    "$PROJECT_ROOT/GameEngine_Ver_2/Runtime/Assets/MeshAssetManifest.swift" \
    "$PROJECT_ROOT/Tools/AssetPipeline/ObjMeshImporter.swift"

"$TRACK_GENERATOR_BIN" \
    --output "$GENERATED_TRACK_OBJ" \
    --preset "stadium_oval" \
    --object-name "stadium_oval_track"

import_mesh_asset \
    "$PROJECT_ROOT/GameEngine_Ver_2/Assets/LowPolyCar1.obj" \
    "low_poly_car_1" \
    "Low Poly Car 1"

import_mesh_asset \
    "$GENERATED_TRACK_OBJ" \
    "stadium_oval_track" \
    "Stadium Oval Track" \
    "Tools/AssetPipeline/generated/stadium_oval_track.obj"
