import SwiftUI

/// 「极夜终端」(terminal-noir): the theme the user asked for, from the dsh-Go theme pack of the
/// same id. The pack describes more than colours — a coordinate grid behind everything, bevelled
/// corners instead of round ones, one hairline outline on every surface, all-monospace type, and a
/// prompt in front of each turn. This file carries that half; the colours are in Assets.xcassets,
/// read through `Palette`.
enum Noir {
    /// The grid's spacing, points. The pack draws a 24pt grid at 5% ink.
    static let grid = 24.0
    static let gridOpacity = 0.05
    /// A corner cut, as a share of the shorter side (`cornerScale` 0.5 of the usual radius).
    static let bevel = 6.0
    static let hairline = 1.0
    /// 每句话前面的提示符：用户是 `you $`，助手是 `dsh >`。
    static let userPrompt = "you $"
    static let assistantPrompt = "dsh >"
    /// 空状态的那一块。
    static let emptyGlyph = ">_"

    /// 等宽，全局：环境里的 fontDesign 让 `.font(.body)` 这类不带 design 的调用也跟着变。
    static func type(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }
}

/// The coordinate grid behind a page: hairlines every `Noir.grid` points, in the theme's ink at 5%.
/// Drawn once per page and never hit-tested, so it costs nothing while scrolling.
struct NoirGrid: View {
    /// 浅色底上 5% 几乎看不见，主题的预览图里网格是清楚的，所以按外观分两档。
    @Environment(\.colorScheme) private var scheme

    private var opacity: Double { scheme == .dark ? Noir.gridOpacity : 0.10 }

    var body: some View {
        Canvas { context, size in
            var path = Path()
            var x = 0.0
            while x <= size.width {
                path.move(to: CGPoint(x: x, y: 0))
                path.addLine(to: CGPoint(x: x, y: size.height))
                x += Noir.grid
            }
            var y = 0.0
            while y <= size.height {
                path.move(to: CGPoint(x: 0, y: y))
                path.addLine(to: CGPoint(x: size.width, y: y))
                y += Noir.grid
            }
            context.stroke(path, with: .color(Palette.spot), lineWidth: 0.5)
        }
        .opacity(opacity)
        .allowsHitTesting(false)
    }
}

/// A rectangle with its corners cut at 45°, the pack's `cornerStyle: bevel`.
struct Bevel: Shape {
    var cut: CGFloat = Noir.bevel

    func path(in rect: CGRect) -> Path {
        let c = min(cut, min(rect.width, rect.height) / 2)
        var p = Path()
        p.move(to: CGPoint(x: rect.minX + c, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX - c, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + c))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - c))
        p.addLine(to: CGPoint(x: rect.maxX - c, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX + c, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY - c))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.minY + c))
        p.closeSubpath()
        return p
    }
}

extension View {
    /// 一块描边的面：填充 + 一圈 hairline，切角。the pack's `surfaces.preset: outlined`.
    func noirSurface(_ fill: Color = Palette.field, cut: CGFloat = Noir.bevel) -> some View {
        background {
            Bevel(cut: cut).fill(fill)
        }
        .overlay {
            Bevel(cut: cut).stroke(Palette.stroke, style: StrokeStyle(lineWidth: Noir.hairline))
        }
    }

    /// 只在外面描一圈，不改填充：气泡、卡片这类自己带底的地方。
    func noirOutline(_ color: Color = Palette.stroke, cut: CGFloat = Noir.bevel) -> some View {
        overlay { Bevel(cut: cut).stroke(color, style: StrokeStyle(lineWidth: Noir.hairline)) }
    }

    /// The grid behind a page, above its background and below its content.
    func noirBackdrop() -> some View {
        background { NoirGrid() }
    }
}

/// 提示符：`you $` / `dsh >`，小一号、次要色，跟在气泡或回复的开头。
struct NoirPrompt: View {
    var text: String

    var body: some View {
        Text(text)
            .font(Noir.type(11, weight: .medium))
            .foregroundStyle(Palette.secondary)
    }
}
