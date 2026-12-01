import SwiftUI
import UIKit

/// Docked on the composer: above the `@bot` panel when it is up, else above the field. A long press
/// picks it up into the floating window; taps and tickles play the pack's reactions.
struct DockedPet: View {
    @EnvironmentObject private var store: PetStore
    /// Where the dock is on screen, for the drop that docks back and for the pick-up.
    let reportDock: (CGRect) -> Void

    @State private var pressing = false
    @State private var dock: CGRect = .zero
    @State private var taps = 0
    @State private var tapWindow = Date.distantPast

    var body: some View {
        let footprint = PetFootprint(pack: store.current, size: PetSize.current)
        PetSprite(pack: store.current, bodyHeight: PetSize.current.bodyHeight)
            .frame(width: footprint.canvas.width, height: footprint.canvas.height, alignment: .bottom)
            .padding(.bottom, 2)
            .contentShape(Rectangle())
            .onTapGesture {
                // Three taps in 1.1 s tickle (dsh-Go §2.5); one taps the side it was hit on.
                if Date().timeIntervalSince(tapWindow) > 1.1 { taps = 0 }
                taps += 1
                tapWindow = Date()
                if taps >= 3 { store.tickle(); taps = 0 } else { store.tapped(left: dock.midX > UIScreen.main.bounds.midX) }
            }
            .onLongPressGesture(minimumDuration: 0.4, pressing: { pressing = $0 }, perform: pickUp)
            .scaleEffect(pressing ? 1.08 : 1)
            .animation(.snappy(duration: 0.18), value: pressing)
            .background(GeometryReader { g in
                Color.clear.preference(key: DockFrameKey.self, value: g.frame(in: .global))
            })
            .onPreferenceChange(DockFrameKey.self) { f in
                dock = f
                reportDock(f)
            }
    }

    private func pickUp() {
        store.dragStarted()
        let footprint = PetFootprint(pack: store.current, size: PetSize.current)
        PetWindow.shared.float(from: CGPoint(x: dock.midX, y: dock.minY + footprint.canvas.height / 2), size: footprint.canvas)
        store.float()
    }
}

struct DockFrameKey: PreferenceKey {
    static var defaultValue: CGRect = .zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) { value = nextValue() }
}

/// Off the composer: its own window over everything, dragged freely; a drop on the composer docks it
/// back, a long press does too.
@MainActor
final class PetWindow: NSObject {
    static let shared = PetWindow()

    private var window: UIWindow?
    private var host: UIHostingController<AnyView>?
    /// The composer's field on screen; a drop inside docks back.
    private(set) var dockFrame: CGRect = .zero
    private var canvas: CGSize = CGSize(width: 60, height: 60)
    private var dragging = false

    var isFloating: Bool { window != nil && window?.isHidden == false }

    func report(dock frame: CGRect) { dockFrame = frame }

    func float(from start: CGPoint, size: CGSize) {
        guard let scene = CallWindow.activeScene else { return }
        canvas = size
        if window == nil || window?.windowScene !== scene {
            let w = UIWindow(windowScene: scene)
            w.windowLevel = .normal + 1
            w.backgroundColor = .clear
            let h = UIHostingController(rootView: AnyView(EmptyView()))
            h.view.backgroundColor = .clear
            let pan = UIPanGestureRecognizer(target: self, action: #selector(dragged(_:)))
            pan.minimumNumberOfTouches = 1
            h.view.addGestureRecognizer(pan)
            let press = UILongPressGestureRecognizer(target: self, action: #selector(longPressed(_:)))
            h.view.addGestureRecognizer(press)
            w.rootViewController = h
            self.window = w
            self.host = h
        }
        guard let window, let host else { return }
        window.overrideUserInterfaceStyle = CallWindow.appStyle(in: scene, besides: window)
        host.rootView = AnyView(FloatingPetView(size: size).environmentObject(PetStore.shared))
        window.frame = CGRect(x: start.x - size.width / 2, y: start.y - size.height / 2, width: size.width, height: size.height)
        window.isHidden = false
        window.alpha = 0
        UIView.animate(withDuration: 0.25, delay: 0) { window.alpha = 1 }
    }

    /// Back onto the composer.
    func dockBack() {
        guard let window else { return }
        UIView.animate(withDuration: 0.2, delay: 0, options: [.curveEaseIn]) { window.alpha = 0 } completion: { _ in
            window.isHidden = true
            window.alpha = 1
        }
        PetStore.shared.dock()
    }

    /// Restores a floating pet at its saved anchor after launch.
    func restore() {
        guard let anchor = PetPrefs.anchor, let scene = CallWindow.activeScene else { return }
        let b = scene.coordinateSpace.bounds
        let store = PetStore.shared
        let size = PetFootprint(pack: store.current, size: PetSize.current).canvas
        float(from: CGPoint(x: anchor.x * b.width, y: anchor.y * b.height), size: size)
    }

    func remember() {
        guard let window, let scene = window.windowScene else { return }
        let b = scene.coordinateSpace.bounds
        PetPrefs.anchor = CGPoint(x: window.center.x / b.width, y: window.center.y / b.height)
    }

    @objc private func dragged(_ pan: UIPanGestureRecognizer) {
        guard let window, let scene = window.windowScene else { return }
        let b = scene.coordinateSpace.bounds
        switch pan.state {
        case .began:
            dragging = true
            PetStore.shared.dragStarted()
        case .changed:
            let move = pan.translation(in: nil)
            window.center = CGPoint(x: window.center.x + move.x, y: window.center.y + move.y)
            pan.setTranslation(.zero, in: nil)
        case .ended, .cancelled:
            dragging = false
            PetStore.shared.dragEnded()
            // Dropped on the composer: back on it.
            if dockFrame != .zero, dockFrame.insetBy(dx: -20, dy: -20).contains(window.center) {
                dockBack()
                return
            }
            let velocity = pan.velocity(in: nil)
            let x = window.center.x + velocity.x * 0.15
            let y = window.center.y + velocity.y * 0.15
            PetPrefs.anchor = CGPoint(x: x / b.width, y: y / b.height)
            let side = canvas
            let insets = scene.windows.first { $0 !== window }?.safeAreaInsets ?? .zero
            let minX = insets.left + 8, maxX = b.width - insets.right - 8 - side.width
            let minY = insets.top + 8, maxY = b.height - insets.bottom - 8 - side.height
            // Snaps to the nearer side, keeping its height.
            let target = CGRect(x: x < b.width / 2 ? minX : maxX, y: min(max(y - side.height / 2, minY), maxY), width: side.width, height: side.height)
            UIView.animate(withDuration: 0.45, delay: 0, usingSpringWithDamping: 0.78, initialSpringVelocity: 0, options: [.allowUserInteraction]) {
                window.frame = target
            }
        default:
            break
        }
    }

    @objc private func longPressed(_ press: UILongPressGestureRecognizer) {
        guard press.state == .began, !dragging else { return }
        Haptics.tap()
        dockBack()
    }
}

/// The pet in the floating window.
struct FloatingPetView: View {
    @EnvironmentObject private var store: PetStore
    let size: CGSize

    var body: some View {
        PetSprite(pack: store.current, bodyHeight: PetSize.current.bodyHeight)
            .frame(width: size.width, height: size.height, alignment: .bottom)
            .contentShape(Rectangle())
    }
}
