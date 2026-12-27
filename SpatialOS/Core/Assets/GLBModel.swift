import Foundation
import simd

/// A mesh imported from a Sketchfab glTF binary (.glb), already scaled to metres and flattened to
/// one draw colour per material. Only positions, normals and colours are read: no animations,
/// skinning or textures, so models stay light enough to draw twice per frame.
struct GLBModel {
    struct Material {
        var color: SIMD3<Float>
    }

    var name: String
    /// Interleaved-ready vertex list in the same layout the renderer uses.
    var vertices: [SceneVertex]
    /// Centre and size of the model as loaded, for placing it without guesswork.
    var bounds: (center: SIMD3<Float>, size: SIMD3<Float>)
    var source: String

    /// Appends the model transformed into place. `scale` converts the model's units to metres.
    func append(into mesh: inout SceneMesh, at origin: SIMD3<Float>, scale: Float = 1,
                rotation: simd_quatf = simd_quatf(angle: 0, axis: SIMD3(0, 1, 0))) {
        let offset = origin - bounds.center * scale
        mesh.appendRaw(vertices.map { v in
            var copy = v
            let point = SIMD3<Float>(v.position.x, v.position.y, v.position.z)
            let direction = SIMD3<Float>(v.normal.x, v.normal.y, v.normal.z)
            copy.position = SIMD4(rotation.act(point * scale) + offset, v.position.w)
            copy.normal = SIMD4(rotation.act(direction), v.normal.w)
            return copy
        })
    }
}

/// Minimal glTF reader. Handles the single-scene, unindexed/indexed triangle meshes that Sketchfab
/// exports when "glTF (glb)" is chosen.
enum GLBParser {
    enum Failure: LocalizedError {
        case notGLB, unsupported(String), malformed
        var errorDescription: String? {
            switch self {
            case .notGLB: return "This file is not a .glb model."
            case .unsupported(let what): return "This model uses \(what), which is not supported."
            case .malformed: return "The model file is damaged."
            }
        }
    }

    static func parse(_ data: Data, name: String, source: String) throws -> GLBModel {
        guard data.count > 20, data.prefix(4) == Data("glTF".utf8) else { throw Failure.notGLB }
        var jsonLength = 0, jsonType = 0, offset = 12
        data.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return }
            var cursor = offset
            while cursor + 8 <= raw.count {
                let length = Int(base.load(fromByteOffset: cursor, as: UInt32.self))
                let type = Int(base.load(fromByteOffset: cursor + 4, as: UInt32.self))
                if type == 0x4E4F534A {
                    jsonLength = length
                    jsonType = cursor + 8
                    break
                }
                cursor += 8 + ((length + 3) & ~3)
            }
            offset = cursor
        }
        guard jsonLength > 0, jsonType + jsonLength <= data.count,
              let json = try? JSONSerialization.jsonObject(with: data.subdata(in: jsonType ..< jsonType + jsonLength)) as? [String: Any]
        else { throw Failure.malformed }
        let binOffset = jsonType + ((jsonLength + 3) & ~3) + 8
        guard binOffset <= data.count else { throw Failure.malformed }
        return try build(json, bin: data.subdata(in: binOffset ..< data.count), name: name, source: source)
    }

    private static func build(_ json: [String: Any], bin: Data, name: String, source: String) throws -> GLBModel {
        guard let buffers = json["buffers"] as? [[String: Any]], buffers.count == 1 else {
            throw Failure.unsupported("separate texture or buffer files; export as .glb so everything is in one file")
        }
        guard json["animations"] == nil else {
            throw Failure.unsupported("animations; a still version is needed for this renderer")
        }
        let views = json["bufferViews"] as? [[String: Any]] ?? []
        let accessors = json["accessors"] as? [[String: Any]] ?? []
        let meshes = json["meshes"] as? [[String: Any]] ?? []
        let nodes = json["nodes"] as? [[String: Any]] ?? []
        let materials = (json["materials"] as? [[String: Any]] ?? []).map { material in
            let pbr = material["pbrMetallicRoughness"] as? [String: Any]
            let base = (pbr?["baseColorFactor"] as? [Double]) ?? [0.8, 0.8, 0.8, 1]
            return GLBModel.Material(color: SIMD3(Float(base[0]), Float(base[1]), Float(base[2])))
        }

        func accessor(_ index: Int) -> (values: [Float], count: Int, components: Int) {
            guard index < accessors.count, let viewIndex = accessors[index]["bufferView"] as? Int,
                  viewIndex < views.count, let count = accessors[index]["count"] as? Int,
                  let type = accessors[index]["type"] as? String else { return ([], 0, 0) }
            let components = ["SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4][type] ?? 1
            let view = views[viewIndex]
            let stride = view["byteStride"] as? Int ?? components * 4
            let start = (view["byteOffset"] as? Int ?? 0) + (accessors[index]["byteOffset"] as? Int ?? 0)
            var values: [Float] = []
            values.reserveCapacity(count * components)
            bin.withUnsafeBytes { raw in
                guard let base = raw.baseAddress else { return }
                for i in 0..<count {
                    let at = start + i * stride
                    guard at + components * 4 <= raw.count else { return }
                    for c in 0..<components {
                        values.append(Float(base.load(fromByteOffset: at + c * 4, as: Float.self)))
                    }
                }
            }
            return (values, count, components)
        }

        var vertices: [SceneVertex] = []
        var low = SIMD3<Float>(repeating: .greatestFiniteMagnitude)
        var high = SIMD3<Float>(repeating: -.greatestFiniteMagnitude)
        var triangleCount = 0

        func add(mesh: Int, material: Int, transform: simd_float4x4) {
            guard mesh < meshes.count, let primitives = meshes[mesh]["primitives"] as? [[String: Any]] else { return }
            for primitive in primitives {
                guard primitive["mode"] as? Int ?? 4 == 4, let attributes = primitive["attributes"] as? [String: Any],
                      let positionIndex = attributes["POSITION"] as? Int else { continue }
                let positions = accessor(positionIndex)
                let normals = (attributes["NORMAL"] as? Int).map(accessor)
                let indices = (primitive["indices"] as? Int).map(accessor)
                let chosen = material >= 0 && material < materials.count ? materials[material].color
                    : SIMD3<Float>(0.75, 0.75, 0.78)
                let order = indices?.values.map { Int($0) } ?? Array(0..<positions.count)
                for k in stride(from: 0, to: order.count - 2, by: 3) {
                    for corner in order[k..<k + 3] where corner < positions.count {
                        let p = transform * SIMD4(positions.values[corner * 3], positions.values[corner * 3 + 1],
                                                  positions.values[corner * 3 + 2], 1)
                        var n = SIMD3<Float>(0, 1, 0)
                        if let normals, corner * 3 + 2 < normals.values.count {
                            n = SIMD3(normals.values[corner * 3], normals.values[corner * 3 + 1],
                                      normals.values[corner * 3 + 2])
                        }
                        vertices.append(SceneVertex(position: SIMD4(p.x, p.y, p.z, SceneMaterial.lit.rawValue),
                                                    normal: SIMD4(simd_normalize(n), 0),
                                                    color: SIMD4(chosen, 1)))
                        low = simd_min(low, SIMD3(p.x, p.y, p.z))
                        high = simd_max(high, SIMD3(p.x, p.y, p.z))
                    }
                    triangleCount += 1
                }
            }
        }

        for node in nodes {
            guard let mesh = node["mesh"] as? Int else { continue }
            add(mesh: mesh, material: -1, transform: matrix(node))
        }
        guard triangleCount > 0 else { throw Failure.unsupported("no triangle geometry") }
        let center = (low + high) / 2
        return GLBModel(name: name, vertices: vertices, bounds: (center, high - low), source: source)
    }

    /// Translation, rotation and scale of a node, as a matrix.
    private static func matrix(_ node: [String: Any]) -> simd_float4x4 {
        if let m = node["matrix"] as? [Double], m.count == 16 {
            return simd_float4x4(columns: (SIMD4(Float(m[0]), Float(m[1]), Float(m[2]), Float(m[3])),
                                           SIMD4(Float(m[4]), Float(m[5]), Float(m[6]), Float(m[7])),
                                           SIMD4(Float(m[8]), Float(m[9]), Float(m[10]), Float(m[11])),
                                           SIMD4(Float(m[12]), Float(m[13]), Float(m[14]), Float(m[15]))))
        }
        let t = node["translation"] as? [Double] ?? [0, 0, 0]
        let s = node["scale"] as? [Double] ?? [1, 1, 1]
        let r = node["rotation"] as? [Double] ?? [0, 0, 0, 1]
        return simd_float4x4.translation(SIMD3(Float(t[0]), Float(t[1]), Float(t[2])))
            * simd_float4x4(simd_quatf(ix: Float(r[0]), iy: Float(r[1]), iz: Float(r[2]), r: Float(r[3])))
            * simd_float4x4(diagonal: SIMD4(Float(s[0]), Float(s[1]), Float(s[2]), 1))
    }
}

/// Models shipped with the app, parsed once on first use.
@MainActor
final class ModelLibrary {
    private var loaded: [String: GLBModel] = [:]

    func model(named name: String) -> GLBModel? {
        if let found = loaded[name] { return found }
        guard let url = Bundle.main.url(forResource: name, withExtension: "glb", subdirectory: "Models")
            ?? Bundle.main.url(forResource: name, withExtension: "glb"),
              let data = try? Data(contentsOf: url, options: .mappedIfSafe),
              let model = try? GLBParser.parse(data, name: name, source: "Sketchfab")
        else { return nil }
        loaded[name] = model
        return model
    }
}
