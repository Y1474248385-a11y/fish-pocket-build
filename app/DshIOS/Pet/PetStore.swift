import SwiftUI

/// The pet's state, as in dsh-Go's `PetMood`: one of Clawd on Desk's names.
enum PetState: String, CaseIterable {
    case idle, thinking, working, juggling, sweeping, notification, attention, error, carrying, sleeping, waking, roam

    /// Higher wins when several apply; ties go to the most recent.
    var priority: Int {
        switch self {
        case .error: 8
        case .notification: 7
        case .sweeping: 6
        case .attention: 5
        case .carrying, .juggling: 4
        case .working: 3
        case .thinking: 2
        case .idle, .roam: 1
        case .sleeping: 0
        case .waking: 2
        }
    }

    /// Plays once and folds back; the rest last as long as their cause does.
    var oneOff: Bool {
        switch self {
        case .attention, .error, .carrying, .waking, .roam: true
        default: false
        }
    }
}

/// Preferences, all in UserDefaults.
enum PetPrefs {
    static let enabledKey = "pet.enabled"
    static let packKey = "pet.pack"
    static let sizeKey = "pet.size"
    static let quietKey = "pet.quiet"
    static let anchorKey = "pet.anchor"
    /// nil: on the composer. A point: floating, where it was left (share of the scene).
    static var anchor: CGPoint? {
        get {
            guard let s = UserDefaults.standard.string(forKey: anchorKey) else { return nil }
            let p = s.split(separator: ",").compactMap { Double($0) }
            return p.count == 2 ? CGPoint(x: p[0], y: p[1]) : nil
        }
        set { UserDefaults.standard.set(newValue.map { "\($0.x),\($0.y)" }, forKey: anchorKey) }
    }
    static var packID: String? {
        get { UserDefaults.standard.string(forKey: packKey) }
        set { UserDefaults.standard.set(newValue, forKey: packKey) }
    }
}

/// Size by body height (dsh-Go §2.10), so two packs look alike.
enum PetSize: String, CaseIterable, Identifiable {
    case small, standard, large, custom
    var id: String { rawValue }
    static let customKey = "pet.customHeight"
    var title: LocalizedStringKey {
        switch self {
        case .small: "小"
        case .standard: "标准"
        case .large: "大"
        case .custom: "自定义"
        }
    }
    /// Body height in points.
    var bodyHeight: Double {
        switch self {
        case .small: 22
        case .standard: 30
        case .large: 40
        case .custom: UserDefaults.standard.double(forKey: Self.customKey).clamped(to: 15...90)
        }
    }
    static var current: PetSize {
        PetSize(rawValue: UserDefaults.standard.string(forKey: PetPrefs.sizeKey) ?? "") ?? .standard
    }
}

extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self { min(max(self, range.lowerBound), range.upperBound) }
}

/// Everything the pet needs, in one place: the packs, the current state and the size.
@MainActor
final class PetStore: ObservableObject {
    static let shared = PetStore()

    @Published var packs: [PetPack] = []
    @Published var imported: [PetPack] = []
    @Published var state: PetState = .idle
    /// How many sessions are busy, for the tiers (1, 2, 3+).
    @Published var tier: Int = 0
    @Published var reaction: String?
    /// `true` once the composer reported its frame this pass; the floating window reads it.
    @Published var floating = PetPrefs.anchor != nil

    private var reactionUntil = Date.distantPast
    private var stateSince = Date()
    private var lastTouch = Date()

    init() {
        packs = PetPack.builtIn
        imported = (try? PetPack.loadImported()) ?? []
        if packs.isEmpty {
            // The folder reference is `Packs` in the bundle; if that fails, try the bundle root's
            // known pack ids directly.
            packs = ["deepy-whale", "whale-girl", "pink-fish"].compactMap { PetPack.load(Bundle.main.bundleURL.appendingPathComponent("Packs/\($0)")) }
        }
    }

    var all: [PetPack] { packs + imported }
    /// Never empty: a pack that fails to load falls back to a drawn placeholder.
    var current: PetPack {
        all.first { $0.id == PetPrefs.packID } ?? all.first ?? .placeholder
    }
    var quiet: Bool { UserDefaults.standard.bool(forKey: PetPrefs.quietKey) }
    var enabled: Bool { UserDefaults.standard.object(forKey: PetPrefs.enabledKey) as? Bool ?? true }

    /// The animation playing now, and how long it has.
    var now: (animation: PetPack.Animation, since: Date) {
        if let reaction, let a = current.reaction(reaction), Date() < reactionUntil {
            return (a, stateSince)
        }
        reaction = nil
        let idleName = current.states["idle"]?.first
        let a = current.animation(for: state.rawValue, tier: tier)
            ?? idleName.flatMap { current.animations[$0] }
            ?? current.animations.values.first
            ?? PetPack.placeholderAnimation
        return (a, stateSince)
    }

    // MARK: input

    /// Called as sessions change: `busy` how many run, `waiting` whether one waits on the user,
    /// `compacting` whether a compaction runs, `subAgents` how many sub-agents run.
    func update(busy: Int, waiting: Bool, compacting: Bool, subAgents: Int, failed: Bool, done: Bool) {
        let next: PetState
        if failed { next = .error }
        else if waiting { next = .notification }
        else if compacting { next = .sweeping }
        else if subAgents > 0 { next = .juggling }
        else if busy > 0 { next = thinkingOrWorking(busy: busy) }
        else if done { next = .attention }
        else { next = .idle }
        tier = max(busy, subAgents)
        transition(next)
    }

    /// Thinking while only reasoning; working once a tool runs. Kept from the last state.
    private func thinkingOrWorking(busy: Int) -> PetState {
        state == .thinking ? .thinking : .working
    }

    func transition(_ next: PetState) {
        guard next != state else { return }
        // A one-off plays at least minDisplay; a lower state does not cut it short.
        if state.oneOff, Date().timeIntervalSince(stateSince) < Double(minDisplay(state)) / 1000, next.priority < state.priority { return }
        state = next
        stateSince = Date()
    }

    func minDisplay(_ s: PetState) -> Int { current.minDisplay[s.rawValue] ?? 1000 }

    /// A tap: the pack's reaction, by side.
    func tapped(left: Bool) {
        touch()
        guard state != .notification, state != .sleeping else { return }
        react(left ? "tapLeft" : "tapRight")
    }

    func tickle() { touch(); react("tickle") }
    func dragStarted() { touch(); reaction = "drag"; reactionUntil = .distantFuture }
    func dragEnded() { reactionUntil = .distantPast; reaction = nil }

    private func react(_ key: String) {
        guard current.reactionOutOf(key) != nil else { return }
        reaction = key
        let anim = current.reactionOutOf(key)!
        reactionUntil = Date().addingTimeInterval(Double(current.playOf(anim.name)) / 1000)
        stateSince = Date()
    }

    func touch() { lastTouch = Date(); if state == .sleeping { transition(.waking) } }

    /// Picks the pet up off the composer.
    func float() {
        floating = true
        PetPrefs.anchor = PetPrefs.anchor ?? CGPoint(x: 0.9, y: 0.5)
    }

    /// Back onto the composer.
    func dock() {
        floating = false
        PetPrefs.anchor = nil
    }
}
