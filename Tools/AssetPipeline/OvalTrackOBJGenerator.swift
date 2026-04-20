import Foundation

private enum OvalTrackOBJGeneratorError: LocalizedError {
    case missingArgument(String)
    case invalidValue(String)
    case unknownArgument(String)

    var errorDescription: String? {
        switch self {
        case .missingArgument(let name):
            return "Missing required argument: \(name)"
        case .invalidValue(let message):
            return "Invalid generator value: \(message)"
        case .unknownArgument(let argument):
            return "Unknown argument: \(argument)"
        }
    }
}

private struct GeneratorOptions {
    var outputURL: URL
    var objectName: String
    var preset: String

    init(arguments: [String]) throws {
        var outputURL: URL?
        var objectName = "stadium_oval_track"
        var preset = "stadium_oval"

        var index = 1
        while index < arguments.count {
            let argument = arguments[index]
            switch argument {
            case "--output":
                index += 1
                outputURL = URL(fileURLWithPath: try Self.value(after: argument, at: index, in: arguments))
            case "--object-name":
                index += 1
                objectName = try Self.value(after: argument, at: index, in: arguments)
            case "--preset":
                index += 1
                preset = try Self.value(after: argument, at: index, in: arguments)
            default:
                throw OvalTrackOBJGeneratorError.unknownArgument(argument)
            }

            index += 1
        }

        guard let outputURL else {
            throw OvalTrackOBJGeneratorError.missingArgument("--output")
        }
        guard !objectName.isEmpty else {
            throw OvalTrackOBJGeneratorError.invalidValue("Object name must not be empty.")
        }

        self.outputURL = outputURL.standardizedFileURL
        self.objectName = objectName
        self.preset = preset
    }

    private static func value(after argument: String, at index: Int, in arguments: [String]) throws -> String {
        guard index < arguments.count else {
            throw OvalTrackOBJGeneratorError.missingArgument(argument)
        }
        return arguments[index]
    }
}

private struct TrackPoint2D {
    var x: Float
    var z: Float

    static func + (lhs: TrackPoint2D, rhs: TrackPoint2D) -> TrackPoint2D {
        TrackPoint2D(x: lhs.x + rhs.x, z: lhs.z + rhs.z)
    }

    static func - (lhs: TrackPoint2D, rhs: TrackPoint2D) -> TrackPoint2D {
        TrackPoint2D(x: lhs.x - rhs.x, z: lhs.z - rhs.z)
    }

    static func * (lhs: TrackPoint2D, rhs: Float) -> TrackPoint2D {
        TrackPoint2D(x: lhs.x * rhs, z: lhs.z * rhs)
    }
}

private struct TrackPoint3D {
    var x: Float
    var y: Float
    var z: Float
}

private struct TrackSample {
    var center: TrackPoint2D
    var outward: TrackPoint2D
}

private enum OvalTrackOBJGenerator {
    static func run(options: GeneratorOptions) throws {
        let specification = try resolveSpecification(preset: options.preset)
        let objectName = sanitizedObjectName(options.objectName)
        let objContents = buildOBJ(
            specification: specification,
            objectName: objectName
        )

        let outputDirectory = options.outputURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
        try objContents.write(to: options.outputURL, atomically: true, encoding: .utf8)
    }

    private static func resolveSpecification(preset: String) throws -> OvalTrackSpecification {
        switch preset {
        case "stadium_oval":
            return .stadiumOval
        default:
            throw OvalTrackOBJGeneratorError.invalidValue("Unsupported preset '\(preset)'.")
        }
    }

    private static func buildOBJ(
        specification: OvalTrackSpecification,
        objectName: String
    ) -> String {
        let samples = stadiumSamples(for: specification)
        precondition(samples.count >= 3, "The oval track generator requires at least three samples.")

        let topY: Float = 0
        let bottomY = -max(specification.surfaceThickness, 0.05)

        var positions: [TrackPoint3D] = []
        positions.reserveCapacity(samples.count * 4)

        func addPosition(_ point: TrackPoint3D) -> Int {
            positions.append(point)
            return positions.count
        }

        var outerTop: [Int] = []
        var innerTop: [Int] = []
        var outerBottom: [Int] = []
        var innerBottom: [Int] = []

        outerTop.reserveCapacity(samples.count)
        innerTop.reserveCapacity(samples.count)
        outerBottom.reserveCapacity(samples.count)
        innerBottom.reserveCapacity(samples.count)

        for sample in samples {
            let outerPoint = sample.center + (sample.outward * specification.halfTrackWidth)
            let innerPoint = sample.center - (sample.outward * specification.halfTrackWidth)

            outerTop.append(addPosition(TrackPoint3D(x: outerPoint.x, y: topY, z: outerPoint.z)))
            innerTop.append(addPosition(TrackPoint3D(x: innerPoint.x, y: topY, z: innerPoint.z)))
            outerBottom.append(addPosition(TrackPoint3D(x: outerPoint.x, y: bottomY, z: outerPoint.z)))
            innerBottom.append(addPosition(TrackPoint3D(x: innerPoint.x, y: bottomY, z: innerPoint.z)))
        }

        var normals: [TrackPoint3D] = []
        normals.reserveCapacity(samples.count * 2 + 2)

        func addNormal(_ point: TrackPoint3D) -> Int {
            normals.append(normalized(point))
            return normals.count
        }

        let topNormal = addNormal(TrackPoint3D(x: 0, y: 1, z: 0))
        let bottomNormal = addNormal(TrackPoint3D(x: 0, y: -1, z: 0))
        let outerNormals = samples.map {
            addNormal(TrackPoint3D(x: $0.outward.x, y: 0, z: $0.outward.z))
        }
        let innerNormals = samples.map {
            addNormal(TrackPoint3D(x: -$0.outward.x, y: 0, z: -$0.outward.z))
        }

        var lines: [String] = []
        lines.append("# Generated by Tools/AssetPipeline/OvalTrackOBJGenerator.swift")
        lines.append("# preset=stadium_oval")
        lines.append("# straightLength=\(format(specification.straightLength)) turnRadius=\(format(specification.turnRadius)) trackWidth=\(format(specification.trackWidth))")
        lines.append("o \(objectName)")

        for position in positions {
            lines.append("v \(format(position.x)) \(format(position.y)) \(format(position.z))")
        }
        for normal in normals {
            lines.append("vn \(format(normal.x)) \(format(normal.y)) \(format(normal.z))")
        }

        var currentMaterial: String?
        func appendMaterial(_ materialName: String) {
            guard currentMaterial != materialName else {
                return
            }
            currentMaterial = materialName
            lines.append("usemtl \(materialName)")
        }

        func appendTriangle(
            _ first: (Int, Int),
            _ second: (Int, Int),
            _ third: (Int, Int)
        ) {
            lines.append(
                "f \(first.0)//\(first.1) \(second.0)//\(second.1) \(third.0)//\(third.1)"
            )
        }

        func appendQuad(
            materialName: String,
            _ first: (Int, Int),
            _ second: (Int, Int),
            _ third: (Int, Int),
            _ fourth: (Int, Int)
        ) {
            appendMaterial(materialName)
            appendTriangle(first, second, third)
            appendTriangle(first, third, fourth)
        }

        for index in samples.indices {
            let nextIndex = (index + 1) % samples.count

            appendQuad(
                materialName: "track_surface",
                (outerTop[index], topNormal),
                (innerTop[index], topNormal),
                (innerTop[nextIndex], topNormal),
                (outerTop[nextIndex], topNormal)
            )

            appendQuad(
                materialName: "track_underside",
                (outerBottom[index], bottomNormal),
                (outerBottom[nextIndex], bottomNormal),
                (innerBottom[nextIndex], bottomNormal),
                (innerBottom[index], bottomNormal)
            )

            appendQuad(
                materialName: "track_outer_wall",
                (outerTop[index], outerNormals[index]),
                (outerTop[nextIndex], outerNormals[nextIndex]),
                (outerBottom[nextIndex], outerNormals[nextIndex]),
                (outerBottom[index], outerNormals[index])
            )

            appendQuad(
                materialName: "track_inner_wall",
                (innerTop[index], innerNormals[index]),
                (innerBottom[index], innerNormals[index]),
                (innerBottom[nextIndex], innerNormals[nextIndex]),
                (innerTop[nextIndex], innerNormals[nextIndex])
            )
        }

        lines.append("")
        return lines.joined(separator: "\n")
    }

    private static func stadiumSamples(for specification: OvalTrackSpecification) -> [TrackSample] {
        let targetEdgeLength = min(max(specification.trackWidth * 0.16, 0.75), 1.25)
        let straightSegments = max(Int(ceil(specification.straightLength / targetEdgeLength)), 12)
        let arcSegments = max(Int(ceil((Float.pi * specification.turnRadius) / targetEdgeLength)), 24)

        var samples: [TrackSample] = []
        samples.reserveCapacity((straightSegments * 2) + (arcSegments * 2))

        for index in 0..<straightSegments {
            let t = Float(index) / Float(straightSegments)
            let x = -specification.halfStraightLength + (t * specification.straightLength)
            samples.append(
                TrackSample(
                    center: TrackPoint2D(x: x, z: -specification.turnRadius),
                    outward: TrackPoint2D(x: 0, z: -1)
                )
            )
        }

        for index in 0..<arcSegments {
            let t = Float(index) / Float(arcSegments)
            let angle = (-Float.pi * 0.5) + (t * Float.pi)
            samples.append(
                TrackSample(
                    center: TrackPoint2D(
                        x: specification.halfStraightLength + (cos(angle) * specification.turnRadius),
                        z: sin(angle) * specification.turnRadius
                    ),
                    outward: TrackPoint2D(x: cos(angle), z: sin(angle))
                )
            )
        }

        for index in 0..<straightSegments {
            let t = Float(index) / Float(straightSegments)
            let x = specification.halfStraightLength - (t * specification.straightLength)
            samples.append(
                TrackSample(
                    center: TrackPoint2D(x: x, z: specification.turnRadius),
                    outward: TrackPoint2D(x: 0, z: 1)
                )
            )
        }

        for index in 0..<arcSegments {
            let t = Float(index) / Float(arcSegments)
            let angle = (Float.pi * 0.5) + (t * Float.pi)
            samples.append(
                TrackSample(
                    center: TrackPoint2D(
                        x: -specification.halfStraightLength + (cos(angle) * specification.turnRadius),
                        z: sin(angle) * specification.turnRadius
                    ),
                    outward: TrackPoint2D(x: cos(angle), z: sin(angle))
                )
            )
        }

        return samples
    }

    private static func normalized(_ point: TrackPoint3D) -> TrackPoint3D {
        let length = sqrt((point.x * point.x) + (point.y * point.y) + (point.z * point.z))
        guard length > 0.0001 else {
            return TrackPoint3D(x: 0, y: 1, z: 0)
        }

        return TrackPoint3D(
            x: point.x / length,
            y: point.y / length,
            z: point.z / length
        )
    }

    private static func sanitizedObjectName(_ rawValue: String) -> String {
        let trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return "stadium_oval_track"
        }
        return trimmed.replacingOccurrences(of: "\n", with: "_")
    }

    private static func format(_ value: Float) -> String {
        String(format: "%.6f", locale: Locale(identifier: "en_US_POSIX"), value)
    }
}

@main
private struct OvalTrackOBJGeneratorMain {
    static func main() {
        do {
            let options = try GeneratorOptions(arguments: CommandLine.arguments)
            try OvalTrackOBJGenerator.run(options: options)
        } catch {
            let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            FileHandle.standardError.write(Data((message + "\n").utf8))
            exit(1)
        }
    }
}
