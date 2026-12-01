import SwiftUI
import UIKit

/// Draws the current frame of the pack's current animation, cropped from the sheet and scaled by
/// the body height (dsh-Go §2.10, §5): pixel art at a whole number of screen pixels per art pixel,
/// nearest; anything else smooth.
struct PetSprite: View {
    @EnvironmentObject private var store: PetStore
    let pack: PetPack
    /// Body height in points; the pack's contentBox is scaled to it.
    let bodyHeight: Double

    /// Points per art pixel.
    var scale: Double {
        let native = Double(UIScreen.main.scale)
        let art = pack.contentBox.h
        guard art > 0 else { return 1 }
        let k = bodyHeight * native / art
        return (pack.pixelArt ? max(1, k.rounded()) : k) / native
    }

    /// The art's canvas, in points.
    var canvasSize: CGSize { CGSize(width: pack.canvas.w * scale, height: pack.canvas.h * scale) }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: UIAccessibility.isReduceMotionEnabled)) { context in
            Canvas { ctx, _ in
                let now = store.now
                let anim = now.animation
                let t = Int(context.date.timeIntervalSince(now.since) * 1000)
                let cell = anim.cell(at: t)
                guard let image = PetSheet.image(pack, anim.sheet) else { return }
                let src = anim.sourceRect(cell.i)
                let px = Double(image.scale)
                let srcPts = CGRect(x: src.minX / px, y: src.minY / px, width: src.width / px, height: src.height / px)
                let dst = CGRect(x: anim.box.x * scale, y: anim.box.y * scale, width: anim.box.w * scale, height: anim.box.h * scale)
                ctx.drawLayer { layer in
                    layer.interpolationQuality = pack.pixelArt ? .none : .medium
                    layer.draw(Image(image), in: dst, from: srcPts)
                }
            }
            .frame(width: canvasSize.width, height: canvasSize.height)
        }
        .frame(width: canvasSize.width, height: canvasSize.height)
        .accessibilityHidden(true)
    }
}

/// Sheets decoded once per pack and file, as `UIImage`s at their own pixel size.
@MainActor
final class PetSheet {
    private static var cache: [String: UIImage] = [:]

    static func image(_ pack: PetPack, _ sheet: String) -> UIImage? {
        let key = pack.id + "/" + sheet
        if let c = cache[key] { return c }
        guard let url = pack.sheetURL(sheet), let img = UIImage(contentsOfFile: url.path) else { return nil }
        cache[key] = img
        return img
    }

    static func forget(_ pack: PetPack) {
        for k in cache.keys where k.hasPrefix(pack.id + "/") { cache.removeValue(forKey: k) }
    }
}

/// What the pet takes on screen: its idle body at the chosen size.
struct PetFootprint {
    let pack: PetPack
    let size: PetSize
    var scale: Double {
        let native = Double(UIScreen.main.scale)
        let k = size.bodyHeight * native / pack.contentBox.h
        return (pack.pixelArt ? max(1, k.rounded()) : k) / native
    }
    /// The canvas, in points: what the docked view reserves and the window shows.
    var canvas: CGSize { CGSize(width: pack.canvas.w * scale, height: pack.canvas.h * scale) }
}
