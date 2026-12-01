import SwiftUI

/// A desktop pet, in dsh-Go's pack format (`docs/design/pets.md` §3 there): a folder with
/// `pack.json` and one PNG sheet per animation, each sheet a grid of cells.
/// State and reaction names follow Clawd on Desk, as the format does.
struct PetPack: Identifiable {
    struct Frame: Codable, Equatable {
        let i: Int
        let ms: Int
    }

    struct Box: Codable, Equatable {
        let x: Double, y: Double, w: Double, h: Double
        var cg: CGRect { CGRect(x: x, y: y, width: w, height: h) }
    }

    /// One animation: cells of `sheet`, cropped to `box` (art pixels), shown in `frames` order.
    struct Animation: Equatable {
        /// Its key in `animations`; filled when parsed.
        let name: String
        let sheet: String
        let frameW: Int
        let frameH: Int
        let cols: Int
        let box: Box
        let frames: [Frame]
        var loop: Bool = true

        var durationMS: Int { frames.reduce(0) { $0 + $1.ms } }

        /// Cell `index`'s place on the sheet, in sheet pixels.
        func sourceRect(_ index: Int) -> CGRect {
            CGRect(x: (index % cols) * frameW, y: (index / cols) * frameH, width: frameW, height: frameH)
        }

        /// The cell showing at `t` ms into the animation.
        func cell(at t: Int) -> (i: Int, since: Int, until: Int) {
            guard !frames.isEmpty else { return (0, 0, 0) }
            if loop {
                var rest = max(0, t) % max(1, durationMS)
                for f in frames {
                    if rest < f.ms { return (f.i, t - rest, t - rest + f.ms) }
                    rest -= f.ms
                }
            } else {
                var elapsed = 0
                for f in frames {
                    elapsed += f.ms
                    if t < elapsed { return (f.i, t - (elapsed - f.ms), elapsed) }
                }
            }
            let last = frames[frames.count - 1]
            return (last.i, t - last.ms, t)
        }
    }

    struct Tier: Codable {
        let min: Int
        let anim: String
    }

    struct Idle: Codable {
        let anim: String
        var ms: Int = 0
        var weight: Double = 1
    }

    struct Every: Codable {
        var mean: Int = 120_000
        var min: Int = 45_000
        var max: Int = 300_000
    }

    struct IdlePool: Codable {
        var everyMs: Every = Every()
        var anims: [Idle] = []
    }

    struct Bonus: Codable {
        var anims: [String]
        var chance: Double
        var playMs: Int?
    }

    struct Timings: Codable {
        var minDisplay: [String: Int] = [:]
        var autoReturn: [String: Int] = [:]
        var playMs: [String: Int] = [:]
        var wakeMs: Int?
    }

    struct Roam: Codable {
        var anim: String?
        var faces: String?
    }

    struct Sleep: Codable {
        var afterMs: Int?
    }

    struct HitBoxes: Codable {
        var `default`: Box?
        var wide: Box?
        var sleeping: Box?
        var byAnim: [String: Box]?
        var wideAnims: [String]?
        var sleepingAnims: [String]?
    }

    // MARK: parsed

    let schema: Int
    var id: String
    var name: String
    var author: String?
    var license: String?
    var source: String?
    var pixelArt: Bool
    var scale: Int
    let canvas: Box
    let anchorX: Double
    let baseline: Double
    let contentBox: Box
    var animations: [String: Animation]
    var states: [String: [String]]
    var tiers: [String: [Tier]]
    var minDisplay: [String: Int]
    var autoReturn: [String: Int]
    var playMs: [String: Int]
    var reactions: [String: [String]]
    var roamAnim: String?
    var roamFacing: String
    var sleepAfterMS: Int
    var wakeMs: Int?
    var hitBoxes: [String: Box]
    var hitBoxByAnim: [String: Box]
    var idlePool: [Idle]
    var idleEvery: Every
    var bonus: [String: Bonus]
    /// Where the sheets are; nil until loaded.
    var folder: URL?

    /// Parsed leniently, as the app does: unknown fields are ignored, missing ones fall back.
    static func parse(_ data: Data) throws -> PetPack {
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw ParseError.schema }
        return try parse(json)
    }

    enum ParseError: Error, LocalizedError {
        case schema, id, canvas, animation(String), statesIdle
        var errorDescription: String? {
            switch self {
            case .schema: "pack.json 的 schema 不是 1"
            case .id: "pack.json 缺 id"
            case .canvas: "pack.json 缺 canvas"
            case .animation(let n): "pack.json 的动画 \(n) 不完整"
            case .statesIdle: "pack.json 缺 states.idle"
            }
        }
    }

    static func parse(_ j: [String: Any]) throws -> PetPack {
        func map(_ v: Any?) -> [String: Any] { v as? [String: Any] ?? [:] }
        func list(_ v: Any?) -> [Any] { v as? [Any] ?? [] }
        func num(_ v: Any?) -> Double? { (v as? NSNumber)?.doubleValue }
        func str(_ v: Any?) -> String? { v as? String }
        func rect(_ v: Any?) -> Box? {
            guard let m = v as? [String: Any], let x = num(m["x"]), let y = num(m["y"]), let w = num(m["w"]), let h = num(m["h"]) else { return nil }
            return Box(x: x, y: y, w: w, h: h)
        }
        func int(_ v: Any?) -> Int? { num(v).map { Int($0.rounded()) } }

        guard num(j["schema"]) == 1 else { throw ParseError.schema }
        guard let id = str(j["id"]), !id.isEmpty else { throw ParseError.id }
        let c = map(j["canvas"])
        guard let cw = num(c["w"]), let ch = num(c["h"]), cw > 0, ch > 0 else { throw ParseError.canvas }
        guard let contentBox = rect(j["contentBox"]) else { throw ParseError.canvas }

        var animations: [String: Animation] = [:]
        for (key, raw) in map(j["animations"]) {
            let a = map(raw)
            guard let sheet = str(a["sheet"]), let fw = int(a["frameW"]), let fh = int(a["frameH"]),
                  let cols = int(a["cols"]), let box = rect(a["box"]) else { throw ParseError.animation(key) }
            let frames: [Frame] = list(a["frames"]).compactMap { f in
                let m = map(f)
                guard let i = int(m["i"]), let ms = int(m["ms"]), i >= 0, ms > 0 else { return nil }
                return Frame(i: i, ms: ms)
            }
            guard fw > 0, fh > 0, cols > 0, !frames.isEmpty else { throw ParseError.animation(key) }
            animations[key] = Animation(name: key, sheet: sheet, frameW: fw, frameH: fh, cols: cols, box: box, frames: frames, loop: a["loop"] as? Bool ?? true)
        }
        guard !animations.isEmpty else { throw ParseError.animation("*") }
        /// `tickle2` → `tickle` when the digits are 2 or more; nil for a plain name or a `1` suffix.
        func numberedBase(_ key: String) -> String? {
            let digits = key.reversed().prefix(while: \.isNumber)
            guard let n = Int(String(digits)), n >= 2 else { return nil }
            let base = String(key.dropLast(digits.count))
            return base.isEmpty ? nil : base
        }
        func known(_ name: Any?, _ where: String) throws -> String {
            guard let n = name as? String, animations[n] != nil else { throw ParseError.animation("\(`where`) → \(name ?? "")") }
            return n
        }

        // `tickle2`, `tickle3`… fold into `tickle`: older apps read only the base name.
        var reactions: [String: [String]] = [:]
        for (key, value) in map(j["reactions"]) {
            let names = try (value is [Any] ? list(value) : [value]).map { try known($0, "reactions.\(key)") }
            if !names.isEmpty { reactions[key] = names }
        }
        // Numbered keys (`tickle2`, `tickle3`) join their base name; from 2 on, as the format says.
        for key in reactions.keys.sorted() {
            guard let base = numberedBase(key), let extra = reactions[key] else { continue }
            reactions[base, default: []] += extra
            reactions.removeValue(forKey: key)
        }

        var states: [String: [String]] = [:]
        for (key, value) in map(j["states"]) {
            let names = try list(value).map { try known($0, "states.\(key)") }
            if !names.isEmpty { states[key] = names }
        }
        guard states["idle"] != nil else { throw ParseError.statesIdle }

        var tiers: [String: [Tier]] = [:]
        for (key, value) in map(j["tiers"]) {
            let ts = try list(value).map { t -> Tier in let m = map(t); return Tier(min: int(m["min"]) ?? 1, anim: try known(m["anim"], "tiers.\(key)")) }
            if !ts.isEmpty { tiers[key] = ts.sorted { $0.min > $1.min } }
        }

        let timings = map(j["timings"])
        func ms(_ raw: Any?) -> [String: Int] {
            var out: [String: Int] = [:]
            for (k, v) in map(raw) { if let n = num(v), n > 0 { out[k] = Int(n.rounded()) } }
            return out
        }
        let roam = map(j["roam"])
        let sleep = map(j["sleep"])
        let hits = map(j["hitBoxes"])
        var hitBoxes: [String: Box] = [:]
        for k in ["default", "wide", "sleeping"] { if let b = rect(hits[k]) { hitBoxes[k] = b } }
        var hitBoxByAnim: [String: Box] = [:]
        for n in (hits["wideAnims"] as? [String] ?? []) { hitBoxByAnim[n] = hitBoxes["wide"] }
        for n in (hits["sleepingAnims"] as? [String] ?? []) { hitBoxByAnim[n] = hitBoxes["sleeping"] }
        for (n, b) in map(hits["byAnim"]) { if let r = rect(b) { hitBoxByAnim[n] = r } }

        let pool = j["idlePool"]
        let poolMap = map(pool)
        let poolList = pool is [Any] ? list(pool) : list(poolMap["anims"])
        let idlePool = poolList.compactMap { item -> Idle? in
            let m = map(item)
            guard let anim = try? known(m["anim"], "idlePool") else { return nil }
            return Idle(anim: anim, ms: int(m["ms"]) ?? 0, weight: min(max(num(m["weight"]) ?? 1, 0), 1000))
        }
        let every = map(poolMap["everyMs"])
        var bonus: [String: Bonus] = [:]
        for (key, value) in map(j["bonus"]) {
            let m = map(value)
            let anims = try list(m["anims"]).map { try known($0, "bonus.\(key)") }
            let chance = min(max(num(m["chance"]) ?? 0, 0), 1)
            if !anims.isEmpty, chance > 0 { bonus[key] = Bonus(anims: anims, chance: chance, playMs: int(m["playMs"])) }
        }
        let anchor = map(j["anchor"])

        return PetPack(
            schema: 1, id: id,
            name: str(j["name"]) ?? id, author: str(j["author"]), license: str(j["license"]), source: str(j["source"]),
            pixelArt: j["pixelArt"] as? Bool ?? true,
            scale: max(1, int(j["scale"]) ?? 1),
            canvas: Box(x: 0, y: 0, w: cw, h: ch),
            anchorX: num(anchor["x"]) ?? cw / 2,
            baseline: num(anchor["baseline"]) ?? ch,
            contentBox: contentBox,
            animations: animations, states: states, tiers: tiers,
            minDisplay: ms(timings["minDisplay"]), autoReturn: ms(timings["autoReturn"]), playMs: ms(timings["playMs"]),
            reactions: reactions,
            roamAnim: roam["anim"] == nil ? nil : try known(roam["anim"], "roam"),
            roamFacing: str(roam["faces"]) ?? str(roam["facing"]) ?? "front",
            sleepAfterMS: int(sleep["afterMs"]) ?? 60_000,
            wakeMs: int(timings["wakeMs"]),
            hitBoxes: hitBoxes, hitBoxByAnim: hitBoxByAnim,
            idlePool: idlePool,
            idleEvery: Every(mean: int(every["mean"]) ?? 120_000, min: int(every["min"]) ?? 45_000, max: int(every["max"]) ?? 300_000),
            bonus: bonus
        )
    }

    // MARK: queries

    /// The animation for `state` at `tier` (how many sessions are busy): its tier, else its first, else idle's.
    func animation(for state: String, tier: Int = 0) -> Animation? {
        if tier > 0, let ts = tiers[state] {
            for t in ts where tier >= t.min { return animations[t.anim] }
        }
        if let first = states[state]?.first { return animations[first] }
        return animations[states["idle"]?.first ?? ""]
    }

    /// The hit box while `anim` plays, art pixels.
    func hitBox(for anim: String) -> Box { hitBoxByAnim[anim] ?? hitBoxes["default"] ?? contentBox }

    /// One reaction's fixed animation (drag, a lone tap).
    func reaction(_ key: String) -> Animation? {
        guard let first = reactions[key]?.first else { return nil }
        return animations[first]
    }

    /// One reaction's animation for this play, picked among its variants.
    func reactionOutOf(_ key: String) -> Animation? {
        guard let names = reactions[key], !names.isEmpty else { return nil }
        return animations[names.count == 1 ? names[0] : names[Int.random(in: 0..<names.count)]]
    }

    /// Idle's extras: `idlePool`, else idle's other animations.
    var idles: [Idle] {
        if !idlePool.isEmpty { return idlePool }
        return (states["idle"] ?? []).dropFirst().map { Idle(anim: $0, ms: playMs[$0] ?? (animations[$0]?.durationMS ?? 0) * 2) }
    }

    /// `state`'s occasional alternative: its `bonus`, else its other animations at one in three.
    func bonusOf(_ state: String) -> Bonus? {
        if let b = bonus[state] { return b }
        if state == "idle" { return nil }
        let names = (states[state] ?? []).dropFirst().map { $0 }
        return names.isEmpty ? nil : Bonus(anims: names, chance: 1.0 / 3, playMs: nil)
    }

    /// How long a one-off play of `anim` lasts.
    func playOf(_ anim: String) -> Int { playMs[anim] ?? (animations[anim]?.durationMS ?? 0) }

    var wakeDuration: Int {
        if let wakeMs { return wakeMs }
        let l = animations[states["waking"]?.first ?? ""]?.durationMS ?? 0
        return l > 0 ? l : 1500
    }
}

// MARK: - Loading

extension PetPack {
    /// The three shipped with the app, from the `Packs` folder in the bundle.
    static var builtIn: [PetPack] {
        guard let root = Bundle.main.url(forResource: "Packs", withExtension: nil) else { return [] }
        let ids = (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []
        return ids.sorted().compactMap { id in load(root.appendingPathComponent(id)) }
    }

    /// Where imported packs live.
    static var importedRoot: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return support.appendingPathComponent("pets", isDirectory: true)
    }

    static func loadImported() throws -> [PetPack] {
        let root = importedRoot
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
            .filter { !$0.lastPathComponent.hasPrefix(".") }
            .compactMap { load($0) }
            .sorted { $0.name < $1.name }
    }

    static func load(_ folder: URL) -> PetPack? {
        guard let data = try? Data(contentsOf: folder.appendingPathComponent("pack.json")),
              var pack = try? parse(data) else { return nil }
        pack.folder = folder
        return pack
    }

    /// The folder the sheets are read from: the bundle for the shipped ones, Application Support for
    /// the imported ones.
    func sheetURL(_ sheet: String) -> URL? { folder?.appendingPathComponent(sheet) }

    /// Installs a pack from a zip (dsh-Go's §3.6): `pack.json` at the root or in one folder, only the
    /// manifest and the sheets it names kept. Same id imports again over the old one.
    @discardableResult
    static func install(zipAt url: URL, into root: URL = importedRoot) throws -> PetPack {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        let data = try Data(contentsOf: url)
        guard data.count <= ZipReader.limit else { throw ZipReader.ZipError.tooLarge }
        let entries = try ZipReader.read(data)
        // The manifest: at the root, or in one folder; the candidate must be unique.
        let manifests = entries.filter { $0.name == "pack.json" || $0.name.split(separator: "/").count == 2 && $0.name.hasSuffix("/pack.json") }
        guard manifests.count == 1, let manifest = manifests.first else { throw ImportError.noManifest }
        let prefix = manifest.name == "pack.json" ? "" : String(manifest.name.prefix(manifest.name.count - "pack.json".count))
        var pack = try parse(manifest.data)
        // Keep only the sheets the pack names, each a bare file name next to the manifest.
        var files: [String: Data] = ["pack.json": manifest.data]
        for (_, a) in pack.animations {
            guard !a.sheet.contains("/"), !a.sheet.hasPrefix(".") else { throw ImportError.badSheet }
            guard let e = entries.first(where: { $0.name == prefix + a.sheet }) else { throw ImportError.missingSheet(a.sheet) }
            files[a.sheet] = e.data
        }
        let id = Self.folderID(for: pack.id)
        pack.id = id
        let dest = root.appendingPathComponent(id, isDirectory: true)
        let staging = root.appendingPathComponent(".staging-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: staging) }
        for (name, bytes) in files where name != "pack.json" { try bytes.write(to: staging.appendingPathComponent(name)) }
        // The manifest as it came, with the id swapped for the folder's.
        guard var obj = try JSONSerialization.jsonObject(with: manifest.data) as? [String: Any] else { throw ImportError.noManifest }
        obj["id"] = id
        try JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys]).write(to: staging.appendingPathComponent("pack.json"))
        if FileManager.default.fileExists(atPath: dest.path) { try FileManager.default.removeItem(at: dest) }
        try FileManager.default.moveItem(at: staging, to: dest)
        return load(dest) ?? pack
    }

    /// A pack id that is a legal folder name stays; otherwise a legal one plus the id's hash.
    static func folderID(for id: String) -> String {
        let legal = id.range(of: #"^[a-z0-9-]{1,48}$"#, options: .regularExpression) != nil
        if legal { return id.hasPrefix("user-") ? id : "user-" + id }
        let base = id.lowercased().replacingOccurrences(of: #"[^a-z0-9]+"#, with: "-", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        var h: UInt64 = 1469598103934665603
        for b in id.utf8 { h = (h ^ UInt64(b)) &* 1099511628211 }
        return "user-" + String(base.prefix(20)) + "-" + String(format: "%08x", UInt32(h & 0xffff_ffff))
    }

    static func remove(_ pack: PetPack) {
        guard let folder = pack.folder, folder.path.contains(importedRoot.path) else { return }
        try? FileManager.default.removeItem(at: folder)
    }

    enum ImportError: Error, LocalizedError {
        case noManifest, badSheet, missingSheet(String)
        var errorDescription: String? {
            switch self {
            case .noManifest: "压缩包里没有 pack.json，或者不止一个"
            case .badSheet: "序列帧图的文件名不对"
            case .missingSheet(let n): "压缩包里缺少 \(n)"
            }
        }
    }
}

// MARK: - Fallback

extension PetPack {
    /// Shown when nothing loaded: a single empty frame, so the UI never crashes on a missing pack.
    static let placeholder = PetPack(
        schema: 1, id: "placeholder", name: "宠物", author: nil, license: nil, source: nil,
        pixelArt: true, scale: 1, canvas: Box(x: 0, y: 0, w: 32, h: 32), anchorX: 16, baseline: 32,
        contentBox: Box(x: 4, y: 4, w: 24, h: 24), animations: ["idle": placeholderAnimation],
        states: ["idle": ["idle"]], tiers: [:], minDisplay: [:], autoReturn: [:], playMs: [:],
        reactions: [:], roamAnim: nil, roamFacing: "front", sleepAfterMS: 60_000, wakeMs: nil,
        hitBoxes: [:], hitBoxByAnim: [:], idlePool: [], idleEvery: Every(), bonus: [:], folder: nil
    )
    static let placeholderAnimation = Animation(name: "idle", sheet: "idle.png", frameW: 1, frameH: 1, cols: 1, box: Box(x: 0, y: 0, w: 1, h: 1), frames: [Frame(i: 0, ms: 1000)])
}
