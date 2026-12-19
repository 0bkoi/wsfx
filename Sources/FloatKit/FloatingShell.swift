import AppKit
import SwiftUI

/// Moves the window when dragged; a press that does not move is a click.
struct DragArea: NSViewRepresentable {
    var click: () -> Void = {}

    final class Handle: NSView {
        var click: () -> Void = {}
        private var start = CGPoint.zero, origin = CGPoint.zero, moved = false
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) {
            start = NSEvent.mouseLocation
            origin = window?.frame.origin ?? .zero
            moved = false
        }
        override func mouseDragged(with event: NSEvent) {
            let now = NSEvent.mouseLocation
            if hypot(now.x - start.x, now.y - start.y) > 3 { moved = true }
            if moved { window?.setFrameOrigin(CGPoint(x: origin.x + now.x - start.x, y: origin.y + now.y - start.y)) }
        }
        override func mouseUp(with event: NSEvent) { if !moved { click() } }
    }

    func makeNSView(context: Context) -> Handle { Handle() }
    func updateNSView(_ view: Handle, context: Context) { view.click = click }
}

/// A small square, so the whole of it is clickable rather than only the thin glyph.
private struct SquareButton: ButtonStyle {
    private struct Face: View {
        let configuration: Configuration
        @State private var hovered = false

        var body: some View {
            configuration.label
                .frame(width: 26, height: 24)
                .background(RoundedRectangle(cornerRadius: 6)
                    .fill(.primary.opacity(configuration.isPressed ? 0.28 : hovered ? 0.18 : 0.08)))
                .contentShape(Rectangle())
                .onHover { hovered = $0 }
        }
    }

    func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration) }
}

/// A title bar to drag, collapse and close over `content`; collapsed it is a round
/// dot showing `dot`, which a click expands. `buttons` go left of collapse.
public struct FloatingShell<Dot: View, Buttons: View, Content: View>: View {
    @ObservedObject private var state: FloatState
    private let title: String
    private let dot: Dot
    private let buttons: Buttons
    private let content: Content

    public init(_ title: String, state: FloatState, @ViewBuilder dot: () -> Dot,
                @ViewBuilder buttons: () -> Buttons, @ViewBuilder content: () -> Content) {
        self.title = title
        self.state = state
        self.dot = dot()
        self.buttons = buttons()
        self.content = content()
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: state.radius, style: .circular)
        Group {
            if state.collapsed {
                ZStack {
                    dot
                    DragArea { state.collapsed = false }
                }
            } else {
                VStack(spacing: 0) {
                    ZStack {
                        DragArea()
                        Text(title).font(.headline).allowsHitTesting(false)
                        HStack(spacing: 6) {
                            Spacer()
                            buttons
                            Button { state.collapsed = true } label: { Image(systemName: "minus") }.help("Collapse")
                            Button { NSApp.terminate(nil) } label: { Image(systemName: "xmark") }.help("Close")
                        }
                        .buttonStyle(SquareButton())
                        .padding(.horizontal, 8)
                    }
                    .frame(height: 34)
                    Divider()
                    content.frame(maxHeight: .infinity, alignment: .top)
                }
            }
        }
        .frame(width: state.size.width, height: state.size.height, alignment: .top)
        .background(state.glass.tint.opacity(state.glass.opacity))
        .clipShape(shape)
        // A thin edge, brighter at the top, like light catching glass. White would not show
        // on light glass, which gets an even dark one.
        .overlay(shape.strokeBorder(state.glass.isLight
                                        ? AnyShapeStyle(.black.opacity(0.18))
                                        : AnyShapeStyle(LinearGradient(stops: [.init(color: .white.opacity(0.44), location: 0),
                                                           .init(color: .white.opacity(0.16), location: 0.3),
                                                           .init(color: .white.opacity(0.08), location: 1)],
                                                   startPoint: .top, endPoint: .bottom)), lineWidth: 1)
            .allowsHitTesting(false))
    }
}
