# 20260417_145515_stage1_runtime_mesh_asset_pipeline

## 记录范围

- 本文件如实记录 `@.cursor/plans/赛车模型展示_78d0a34c.plan.md` 的“阶段 1：建立构建期资产导入链”实施后，本轮工作区里的实际代码和资源改动。
- 文件名前缀时间戳 `20260417_145515` 来自系统命令 `date +"%Y%m%d_%H%M%S"` 的实际输出。
- 记录内容参考了本轮相关路径的 `git status --short -- ...`、`git diff -- ...`、`git diff --stat -- ...`、当前生成产物源码，以及本轮 `xcodebuild` 构建结果，但没有直接粘贴原始 `git diff`。
- 本阶段只完成“构建期 OBJ -> 运行时 mesh 资产”这条资源入口，没有进入阶段 2 的 `RenderFrameSnapshot` 3D 契约升级，也没有进入阶段 3 的 mesh 渲染或 `CarPreviewEngine` 接线。

## 当前改动概览

```bash
# 文件路径: 工作区状态
# 函数/命令: git status --short -- "GameEngine_Ver_2.xcodeproj/project.pbxproj" "GameEngine_Ver_2/Runtime/Assets" "GameEngine_Ver_2/Assets/RuntimeMeshes" "Tools/AssetPipeline"
# 功能说明: 下面是生成本记录前，与阶段 1 直接相关的当前 changes。
 M GameEngine_Ver_2.xcodeproj/project.pbxproj
?? GameEngine_Ver_2/Assets/RuntimeMeshes/
?? GameEngine_Ver_2/Runtime/Assets/
?? Tools/AssetPipeline/
```

```bash
# 文件路径: 已跟踪文件差异统计
# 函数/命令: git diff --stat -- "GameEngine_Ver_2.xcodeproj/project.pbxproj"
# 功能说明: 当前 `git diff --stat` 只能覆盖已跟踪的工程文件；阶段 1 的大部分新增内容来自当前 changes 里的新目录与新文件。
 GameEngine_Ver_2.xcodeproj/project.pbxproj | 30 ++++++++++++++++++++++++++++++
 1 file changed, 30 insertions(+)
```

## 1. 新增 `Runtime/Assets` 运行时 mesh 资产结构与清单

### 1.1 `MeshRuntimeAsset.swift`

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Assets/MeshRuntimeAsset.swift
// 函数/作用域: 不适用（新文件）
// 修改前功能: 文件不存在；工程里还没有正式的运行时 mesh 资产结构，`LowPolyCar1.obj` 也没有对应的版本化导入结果数据模型。
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Assets/MeshRuntimeAsset.swift
// 函数/作用域: struct MeshRuntimeMaterialSlot / struct MeshRuntimeAsset
// 修改后功能: 定义版本化运行时 mesh 资产结构，包含 vertex/index、materialSlots、submeshes、objects、bounds，并明确 `.mtl` 缺失时必须用默认材质槽兜底。
/// Captures the material slot contract the runtime can rely on before a full
/// material system exists. Missing `.mtl` data intentionally falls back to a
/// default slot so geometry visibility never depends on authored materials.
struct MeshRuntimeMaterialSlot: Codable, Equatable {
    var id: String
    var displayName: String
    var sourceMaterialName: String?
    var usesDefaultMaterial: Bool
    var fallbackBaseColor: MeshColorRGBA
    var fallbackReason: String?
}

...

/// Versioned runtime mesh payload produced by the build-time asset pipeline.
/// Stage 1 focuses on static mesh data for `LowPolyCar1.obj`, but this type is
/// intentionally generic enough to keep serving future vehicles, track props,
/// and LOD-ready mesh variants without runtime OBJ parsing.
struct MeshRuntimeAsset: Codable, Equatable {
    var formatVersion: Int = 1
    var assetID: String
    var displayName: String
    var sourceRelativePath: String
    var sourceMaterialLibraryName: String?
    var generatedBy: String
    var generatedAt: String
    var vertices: [MeshRuntimeVertex]
    var indices: [UInt32]
    var materialSlots: [MeshRuntimeMaterialSlot]
    var submeshes: [MeshRuntimeSubmesh]
    var objects: [MeshRuntimeObject]
    var bounds: MeshBounds
}
```

### 1.2 `MeshAssetManifest.swift`

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Assets/MeshAssetManifest.swift
// 函数/作用域: 不适用（新文件）
// 修改前功能: 文件不存在；工程里没有描述 bundle 内 mesh 资产入口的清单结构。
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Assets/MeshAssetManifest.swift
// 函数/作用域: struct MeshAssetManifestEntry / struct MeshAssetManifest
// 修改后功能: 定义运行时 mesh 资产清单，记录 assetID、bundle 子目录、对象列表和 bounds，为后续资源查找与扩展打下稳定入口。
/// Manifest entry point for bundle-shipped runtime mesh assets. The manifest is
/// the stable lookup seam that later stages can keep using even when the asset
/// catalog expands from one preview car to multiple vehicles, tracks, and
/// streamed environment meshes.
struct MeshAssetManifestEntry: Codable, Equatable {
    var assetID: String
    var displayName: String
    var sourceRelativePath: String
    var resourceBasename: String
    var resourceExtension: String
    var preferredSubdirectory: String?
    var objectIDs: [String]
    var bounds: MeshBounds
}
```

变更说明：

- 这一组新文件把“运行时应该消费什么格式的 mesh 资产”先固定了下来。
- 当前格式先使用 `Codable + JSON`，目的是优先把阶段 1 的资产入口打通；后续如果切二进制格式，也可以继续复用这组语义模型。

## 2. 新增 `MeshAssetCatalog.swift`，打通 bundle 内的 manifest 和资产定位

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Assets/MeshAssetCatalog.swift
// 函数/作用域: 不适用（新文件）
// 修改前功能: 文件不存在；运行时没有正式的 manifest / asset bundle 定位入口。
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Assets/MeshAssetCatalog.swift
// 函数/作用域: struct MeshAssetCatalog / func loadAsset(id:)
// 修改后功能: 新增运行时资源目录解析层，可从 bundle 中读取 `mesh_manifest.json`，再按 manifest 记录解码具体 mesh 资产。
/// Resolves build-generated mesh assets from the app bundle. Stage 1 only needs
/// lookup and decode, but the catalog intentionally becomes the future seam for
/// async loading, cache ownership, and multi-asset expansion.
struct MeshAssetCatalog {
    private enum Resource {
        static let manifestBasename = "mesh_manifest"
        static let manifestExtension = "json"
        static let preferredSubdirectory = "Assets/RuntimeMeshes"
    }

    let bundle: Bundle
    let manifest: MeshAssetManifest

    init(bundle: Bundle = .main) throws {
        self.bundle = bundle
        self.manifest = try MeshAssetCatalog.loadManifest(from: bundle)
    }

    func loadAsset(id assetID: String) throws -> MeshRuntimeAsset {
        guard let entry = manifest.entry(id: assetID) else {
            throw MeshAssetCatalogError.assetNotFound(assetID)
        }
        ...
    }
}
```

变更说明：

- 当前项目原本没有任何 `Bundle.main.url(...)` 相关资源定位逻辑；这一步把“以后 renderer / engine 从哪里拿导入后的 mesh 资产”先建立出来。
- 目前 catalog 只负责同步查找和解码，但注释里已经明确它是未来异步加载和缓存的扩展点。

## 3. 新增 `ObjMeshImporter.swift`，真正实现构建期 OBJ 导入器

修改前：

```swift
// 文件路径: Tools/AssetPipeline/ObjMeshImporter.swift
// 函数/作用域: 不适用（新文件）
// 修改前功能: 文件不存在；项目中没有任何构建期 OBJ 导入能力，`LowPolyCar1.obj` 仍然只是磁盘上的创作源文件。
```

修改后：

```swift
// 文件路径: Tools/AssetPipeline/ObjMeshImporter.swift
// 函数/作用域: enum ObjMeshImporter / static func run(options:) / static func importOBJ(...)
// 修改后功能: 新增构建期 OBJ 导入器，负责读取 `LowPolyCar1.obj`、三角化面数据、保留 object/submesh 层级，并生成运行时 mesh 资产和 manifest 条目。
/// Build-time OBJ importer for the first racing asset pipeline milestone.
/// Stage 1 keeps the importer focused on static meshes, but the generated
/// format and manifest are intentionally versioned so later stages can extend
/// them to more vehicles, track props, and richer material systems.
private enum ObjMeshImporter {
    static func run(options: ImportOptions) throws {
        let fileManager = FileManager.default
        try fileManager.createDirectory(at: options.outputDirectory, withIntermediateDirectories: true)

        let result = try importOBJ(
            from: options.inputOBJ,
            sourceRoot: options.sourceRoot,
            preferredBundleSubdirectory: options.bundleSubdirectory,
            assetID: options.assetID,
            displayName: options.displayName
        )

        let assetFilename = "\(options.assetID).meshasset.json"
        let assetURL = options.outputDirectory.appendingPathComponent(assetFilename)
        try writeJSON(result.asset, to: assetURL)
        try updateManifest(
            at: options.manifestURL,
            with: result.manifestEntry
        )
    }
}
```

```swift
// 文件路径: Tools/AssetPipeline/ObjMeshImporter.swift
// 函数/作用域: static func importOBJ(...)
// 修改后功能: 在导入实现中解析 `v/vt/vn/f/o/usemtl`，按 object + material 生成 submesh，并对四边形 / n-gon 使用扇形三角化。
    private static func importOBJ(
        from inputURL: URL,
        sourceRoot: URL,
        preferredBundleSubdirectory: String?,
        assetID: String,
        displayName: String
    ) throws -> ImportResult {
        guard let fileContents = try? String(contentsOf: inputURL, encoding: .utf8) else {
            throw ObjMeshImporterError.unreadableOBJ(inputURL)
        }

        let inputDirectory = inputURL.deletingLastPathComponent()
        let sourceMaterialLibraryName = referencedMaterialLibrary(in: fileContents)
        let materialLibraryExists = sourceMaterialLibraryName.map {
            FileManager.default.fileExists(atPath: inputDirectory.appendingPathComponent($0).path)
        } ?? false

        ...

        for (zeroBasedIndex, rawLine) in fileContents.components(separatedBy: .newlines).enumerated() {
            ...
            switch keyword {
            case "o":
                ...
            case "usemtl":
                ...
            case "f":
                ...
                try appendFace(...)
            default:
                break
            }
        }
        ...
    }
```

```swift
// 文件路径: Tools/AssetPipeline/ObjMeshImporter.swift
// 函数/作用域: static func ensureMaterialSlot(...)
// 修改后功能: 对缺失 `LowPolyCars.mtl` 的情况生成默认材质槽，并把 fallback 原因写入导入产物，保证后续几何显示不依赖 `.mtl`。
    private static func ensureMaterialSlot(
        for materialName: String?,
        sourceMaterialLibraryName: String?,
        materialLibraryExists: Bool,
        materialSlotsByKey: inout [String: MaterialSlotBuilder],
        materialSlotOrder: inout [String]
    ) -> MaterialSlotBuilder {
        ...
        if let materialName {
            if let sourceMaterialLibraryName, !materialLibraryExists {
                fallbackReason = "Referenced material library '\\(sourceMaterialLibraryName)' was not found beside the OBJ; using the engine default material for '\\(materialName)'."
            } else {
                fallbackReason = "Stage 1 preserves the authored material slot '\\(materialName)' but still uses the engine default material until the material pipeline is implemented."
            }
        } else {
            fallbackReason = "OBJ geometry did not declare a material; using the engine default material."
        }
        ...
    }
```

变更说明：

- 这一步是阶段 1 的核心，不是简单写个格式定义。
- 导入器已经按计划要求保留了 `car2` 和四个 `whell.*` 对象分组，并把多边形面转成三角形。
- `.mtl` 缺失没有阻塞导入，而是被真实写进了导入产物的 `fallbackReason`。

## 4. 新增 `generate_runtime_mesh_assets.sh`，提供 Xcode build phase 可调用的导入包装脚本

修改前：

```bash
# 文件路径: Tools/AssetPipeline/generate_runtime_mesh_assets.sh
# 函数/命令: 不适用（新文件）
# 修改前功能: 文件不存在；即便有导入器，也没有正式的构建包装脚本把它接入 Xcode。
```

修改后：

```bash
# 文件路径: Tools/AssetPipeline/generate_runtime_mesh_assets.sh
# 函数/命令: generate_runtime_mesh_assets.sh
# 修改后功能: 使用 `swiftc` 临时编译导入器，再把 `LowPolyCar1.obj` 导出为 `Assets/RuntimeMeshes` 下的运行时资产与 manifest。
#!/bin/sh
set -eu

PROJECT_ROOT="${1:-$(cd "$(dirname "$0")/../.." && pwd)}"
SWIFTC_BIN="${TOOLCHAIN_DIR:-}/usr/bin/swiftc"
IMPORTER_BIN="$(mktemp "${TMPDIR:-/tmp}/obj-mesh-importer.XXXXXX")"

cleanup() {
    rm -f "$IMPORTER_BIN"
}

trap cleanup EXIT

"$SWIFTC_BIN" \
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
```

变更说明：

- 这一步让导入器不只是“能手动跑”的工具，而是真正能被构建系统消费。
- 使用 `swiftc` 而不是脚本式 `swift`，避免 top-level 语句和跨文件共享 schema 时出现不稳定行为。

## 5. `project.pbxproj`：新增 `Generate Runtime Mesh Assets` build phase

修改前：

```text
/* 文件路径: GameEngine_Ver_2.xcodeproj/project.pbxproj */
/* 函数/作用域: PBXNativeTarget.buildPhases / PBXShellScriptBuildPhase */
/* 修改前功能: target 只有 Sources / Frameworks / Resources 三段标准阶段，没有 mesh 资产生成 build phase。 */
buildPhases = (
    28BA88F02F876004004BBBD4 /* Sources */,
    28BA88F12F876004004BBBD4 /* Frameworks */,
    28BA88F22F876004004BBBD4 /* Resources */,
);
```

修改后：

```text
/* 文件路径: GameEngine_Ver_2.xcodeproj/project.pbxproj */
/* 函数/作用域: PBXNativeTarget.buildPhases / PBXShellScriptBuildPhase */
/* 修改后功能: 在 target 构建流程里新增 `Generate Runtime Mesh Assets`，把 OBJ 导入器变成正式的构建期步骤。 */
buildPhases = (
    A1B2C3D42F00100100AA1101 /* Generate Runtime Mesh Assets */,
    28BA88F02F876004004BBBD4 /* Sources */,
    28BA88F12F876004004BBBD4 /* Frameworks */,
    28BA88F22F876004004BBBD4 /* Resources */,
);

...

A1B2C3D42F00100100AA1101 /* Generate Runtime Mesh Assets */ = {
    isa = PBXShellScriptBuildPhase;
    inputPaths = (
        "$(PROJECT_DIR)/GameEngine_Ver_2/Assets/LowPolyCar1.obj",
        "$(PROJECT_DIR)/GameEngine_Ver_2/Runtime/Assets/MeshRuntimeAsset.swift",
        "$(PROJECT_DIR)/GameEngine_Ver_2/Runtime/Assets/MeshAssetManifest.swift",
        "$(PROJECT_DIR)/Tools/AssetPipeline/ObjMeshImporter.swift",
        "$(PROJECT_DIR)/Tools/AssetPipeline/generate_runtime_mesh_assets.sh",
    );
    outputPaths = (
        "$(PROJECT_DIR)/GameEngine_Ver_2/Assets/RuntimeMeshes/low_poly_car_1.meshasset.json",
        "$(PROJECT_DIR)/GameEngine_Ver_2/Assets/RuntimeMeshes/mesh_manifest.json",
    );
    shellScript = "sh \"$PROJECT_DIR/Tools/AssetPipeline/generate_runtime_mesh_assets.sh\" \"$PROJECT_DIR\"\\n";
};
```

变更说明：

- 这是本轮唯一的已跟踪文件修改，因此它能直接体现在 `git diff --stat` 里。
- 实际意义是把阶段 1 从“有工具”推进到“构建自动生成产物”。

## 6. 新增导入产物：`mesh_manifest.json` 与 `low_poly_car_1.meshasset.json`

### 6.1 `mesh_manifest.json`

修改前：

```jsonc
// 文件路径: GameEngine_Ver_2/Assets/RuntimeMeshes/mesh_manifest.json
// 函数/作用域: 顶层 JSON 产物
// 修改前功能: 文件不存在；bundle 中还没有供运行时查找 mesh 资产的 manifest。
```

修改后：

```jsonc
// 文件路径: GameEngine_Ver_2/Assets/RuntimeMeshes/mesh_manifest.json
// 函数/作用域: 顶层 JSON 产物
// 修改后功能: 记录 `low_poly_car_1` 的 bundle 子目录、对象列表与 bounds，供运行时通过 `MeshAssetCatalog` 定位资源。
{
  "formatVersion" : 1,
  "generatedAt" : "2026-04-17T06:46:09Z",
  "generatedBy" : "Tools/AssetPipeline/ObjMeshImporter.swift",
  "meshes" : [
    {
      "assetID" : "low_poly_car_1",
      "displayName" : "Low Poly Car 1",
      "objectIDs" : [
        "car2",
        "whell_003",
        "whell_002",
        "whell_001",
        "whell"
      ],
      "preferredSubdirectory" : "Assets/RuntimeMeshes",
      "resourceBasename" : "low_poly_car_1.meshasset",
      "resourceExtension" : "json",
      "sourceRelativePath" : "GameEngine_Ver_2/Assets/LowPolyCar1.obj"
    }
  ]
}
```

### 6.2 `low_poly_car_1.meshasset.json`

修改前：

```jsonc
// 文件路径: GameEngine_Ver_2/Assets/RuntimeMeshes/low_poly_car_1.meshasset.json
// 函数/作用域: 顶层 JSON 产物
// 修改前功能: 文件不存在；`LowPolyCar1.obj` 尚未被导出为运行时 mesh 资产。
```

修改后：

```jsonc
// 文件路径: GameEngine_Ver_2/Assets/RuntimeMeshes/low_poly_car_1.meshasset.json
// 函数/作用域: materialSlots / objects 顶层 JSON 片段
// 修改后功能: 产物里已经保留默认材质兜底信息与对象分组，不再只是裸顶点表。
"materialSlots" : [
  {
    "displayName" : "Material.car2",
    "fallbackBaseColor" : {
      "alpha" : 1,
      "blue" : 0.7,
      "green" : 0.7,
      "red" : 0.7
    },
    "fallbackReason" : "Referenced material library 'LowPolyCars.mtl' was not found beside the OBJ; using the engine default material for 'Material.car2'.",
    "id" : "material_car2",
    "sourceMaterialName" : "Material.car2",
    "usesDefaultMaterial" : true
  }
],
"objects" : [
  {
    "displayName" : "car2",
    "id" : "car2",
    "submeshIDs" : [
      "car2__material_car2"
    ]
  },
  {
    "displayName" : "whell.003",
    "id" : "whell_003",
    "submeshIDs" : [
      "whell_003__material_car2"
    ]
  }
]
```

变更说明：

- manifest 和 meshasset 这两份文件都是 build phase 实际生成出来的，不是手写占位。
- 产物已经真实保留了对象层级、submesh 与材质 fallback 信息，符合阶段 1 计划要求。

## 7. 构建验证结果

`ReadLints` 结果：

```bash
# 文件路径: 新增源码目录
# 函数/命令: ReadLints(paths: Runtime/Assets, Tools/AssetPipeline/ObjMeshImporter.swift)
# 功能说明: 检查阶段 1 新增源码是否引入新的 IDE lint 错误。
No linter errors found.
```

`xcodebuild` 结果：

```bash
# 文件路径: 构建日志输出
# 函数/命令: xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -destination "platform=macOS" build
# 功能说明: 下面的关键日志说明 build phase 已执行，且生成产物被复制进 app bundle。
PhaseScriptExecution Generate Runtime Mesh Assets ...
CpResource .../Contents/Resources/mesh_manifest.json .../GameEngine_Ver_2/Assets/RuntimeMeshes/mesh_manifest.json
CpResource .../Contents/Resources/low_poly_car_1.meshasset.json .../GameEngine_Ver_2/Assets/RuntimeMeshes/low_poly_car_1.meshasset.json
```

变更说明：

- 本轮构建验证已经确认 `Generate Runtime Mesh Assets` 真正参与了 target 构建，而不是只在命令行手动跑通。
- 这一步也验证了同步目录资源会继续进入 app bundle，符合阶段 1 对资源路径的要求。

## 本阶段明确没有做的事

- 没有把 `RenderFrameSnapshot` 升级为 `camera + meshInstances`。
- 没有新增 `CarPreviewEngine` 或替换 `TriangleDemoEngine`。
- 没有把 `SceneMetalRenderer` 从 triangle 路径切到 mesh 渲染。
- 没有让运行时直接渲染 `low_poly_car_1.meshasset.json`。

## 结论

- 阶段 1 的真实结果是：`LowPolyCar1.obj` 已经从创作源文件变成版本化运行时 mesh 资产，并且具备 manifest、bundle 定位路径、默认材质兜底、对象分组保留和构建期自动生成能力。
- 这次改动打通的是资源入口，不是渲染出口；因此它为后续阶段 2 的 scene contract 升级和阶段 3 的 mesh pipeline 接入提供了稳定前提，但还没有让车模上屏。 
