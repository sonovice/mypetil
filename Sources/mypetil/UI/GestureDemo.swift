import SwiftUI

/// A looping miniature of one mouse gesture: a tiny desktop with three windows and a pointer.
struct GestureDemo: View {
    enum Kind: CaseIterable, Identifiable {
        case split, tab, resize
        var id: Self { self }
    }

    let kind: Kind
    let modifiers: Modifiers
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// One moment of the gesture. Frames are in units of the desktop's size.
    private struct Scene: Equatable {
        /// The window the gesture is about, then the two others.
        var windows: [CGRect]
        var pointer: CGPoint
        var isHeld = false
        /// The dragged window's copy at the pointer or on its landing spot.
        var ghost: CGRect?
        var hasTab = false
        var pause = 0.7
    }

    private static let left = CGRect(x: 0, y: 0, width: 0.5, height: 1)
    private static let rightTop = CGRect(x: 0.5, y: 0, width: 0.5, height: 0.5)
    private static let rightBottom = CGRect(x: 0.5, y: 0.5, width: 0.5, height: 0.5)
    private static let topHalf = CGRect(x: 0, y: 0, width: 1, height: 0.5)
    private static let bottomHalf = CGRect(x: 0, y: 0.5, width: 1, height: 0.5)

    private var scenes: [Scene] {
        let rest = Scene(windows: [Self.left, Self.rightTop, Self.rightBottom], pointer: CGPoint(x: 0.25, y: 0.45))
        var held = rest
        held.isHeld = true
        switch kind {
        case .split:
            var travelling = held
            travelling.pointer = CGPoint(x: 0.42, y: 0.6)
            travelling.ghost = CGRect(x: 0.2, y: 0.3, width: 0.42, height: 0.7)
            var over = held
            over.pointer = CGPoint(x: 0.92, y: 0.75)
            over.windows = [Self.left, Self.topHalf, CGRect(x: 0, y: 0.5, width: 0.5, height: 0.5)]
            over.ghost = CGRect(x: 0.5, y: 0.5, width: 0.5, height: 0.5)
            over.pause = 1.2
            var dropped = over
            dropped.isHeld = false
            dropped.windows[0] = over.ghost!
            dropped.ghost = nil
            dropped.pause = 1.6
            return [rest, held, travelling, over, dropped]
        case .tab:
            var travelling = held
            travelling.pointer = CGPoint(x: 0.45, y: 0.35)
            travelling.ghost = CGRect(x: 0.22, y: 0.1, width: 0.42, height: 0.7)
            var over = held
            over.pointer = CGPoint(x: 0.75, y: 0.27)
            over.windows = [Self.left, Self.topHalf, Self.bottomHalf]
            over.ghost = Self.topHalf
            over.pause = 1.2
            var dropped = over
            dropped.isHeld = false
            dropped.windows[0] = Self.topHalf
            dropped.ghost = nil
            dropped.hasTab = true
            dropped.pause = 1.6
            return [rest, held, travelling, over, dropped]
        case .resize:
            var start = rest
            start.pointer = CGPoint(x: 0.42, y: 0.5)
            var grabbed = start
            grabbed.isHeld = true
            var wide = grabbed
            wide.pointer.x = 0.6
            wide.windows = [CGRect(x: 0, y: 0, width: 0.68, height: 1), CGRect(x: 0.68, y: 0, width: 0.32, height: 0.5),
                            CGRect(x: 0.68, y: 0.5, width: 0.32, height: 0.5)]
            wide.pause = 0.9
            var narrow = grabbed
            narrow.pointer.x = 0.27
            narrow.windows = [CGRect(x: 0, y: 0, width: 0.35, height: 1), CGRect(x: 0.35, y: 0, width: 0.65, height: 0.5),
                              CGRect(x: 0.35, y: 0.5, width: 0.65, height: 0.5)]
            narrow.pause = 0.9
            var done = narrow
            done.isHeld = false
            done.pause = 1.2
            return [start, grabbed, wide, narrow, done]
        }
    }

    var body: some View {
        VStack(spacing: 10) {
            if reduceMotion {
                // The moment that explains the gesture best.
                desktop(scenes[3])
            } else {
                PhaseAnimator(scenes) { desktop($0) } animation: { .smooth(duration: 0.45).delay($0.pause) }
            }
        }
    }

    private func desktop(_ scene: Scene) -> some View {
        VStack(spacing: 10) {
            GeometryReader { geo in
                ZStack(alignment: .topLeading) {
                    window(.gray, scene.windows[1], in: geo.size, hasTab: scene.hasTab)
                    window(.gray, scene.windows[2], in: geo.size)
                    if !scene.hasTab {
                        window(.accentColor, scene.windows[0], in: geo.size)
                            .opacity(scene.ghost == nil ? 1 : (scene.windows[1] == Self.rightTop ? 0.35 : 0))
                    }
                    if let ghost = scene.ghost {
                        window(.accentColor, ghost, in: geo.size).opacity(0.85)
                    }
                    Image(systemName: "cursorarrow")
                        .font(.system(size: 17))
                        .foregroundStyle(.white, .black)
                        .shadow(color: .black.opacity(0.5), radius: 1.5, y: 1)
                        .scaleEffect(scene.isHeld ? 0.85 : 1)
                        .position(x: scene.pointer.x * geo.size.width + 5, y: scene.pointer.y * geo.size.height + 8)
                }
            }
            .padding(5)
            .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .aspectRatio(1.5, contentMode: .fit)
            HStack(spacing: 4) {
                ForEach(Array(modifiers.symbols.map(String.init).enumerated()), id: \.offset) { KeyCap($1, isLit: scene.isHeld) }
                MouseGlyph(button: kind == .resize ? .right : .left, isPressed: scene.isHeld)
            }
        }
        .accessibilityHidden(true)
    }

    private func window(_ color: Color, _ unit: CGRect, in size: CGSize, hasTab: Bool = false) -> some View {
        let frame = CGRect(x: unit.minX * size.width, y: unit.minY * size.height,
                           width: unit.width * size.width, height: unit.height * size.height).insetBy(dx: 1.5, dy: 1.5)
        return RoundedRectangle(cornerRadius: 5, style: .continuous)
            .fill(color.opacity(color == .gray ? 0.45 : 0.9))
            .overlay(alignment: .top) {
                if hasTab {
                    HStack(spacing: 2) {
                        RoundedRectangle(cornerRadius: 2.5).fill(.white.opacity(0.35))
                        RoundedRectangle(cornerRadius: 2.5).fill(Color.accentColor)
                    }
                    .frame(height: 8)
                    .padding(3)
                }
            }
            .frame(width: frame.width, height: frame.height)
            .offset(x: frame.minX, y: frame.minY)
    }
}

/// A mouse with one highlighted button.
private struct MouseGlyph: View {
    enum Button { case left, right }
    let button: Button
    let isPressed: Bool

    var body: some View {
        let shape = Capsule()
        shape
            .strokeBorder(.secondary, lineWidth: 1.5)
            .overlay(alignment: button == .left ? .topLeading : .topTrailing) {
                Rectangle()
                    .fill(isPressed ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.secondary.opacity(0.4)))
                    .frame(width: 8, height: 10)
            }
            .clipShape(shape)
            .frame(width: 16, height: 23)
    }
}
