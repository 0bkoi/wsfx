import SwiftUI
import WSCore

struct CurveEditor: View {
    @ObservedObject var model: Model
    private let low = -0.25, high = 1.35

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let point = { (x: Double, y: Double) in
                CGPoint(x: x * size.width, y: (high - y) / (high - low) * size.height)
            }
            let c = model.curve
            ZStack {
                Path { p in
                    for y in [0.0, 1.0] { p.move(to: point(0, y)); p.addLine(to: point(1, y)) }
                }.stroke(.secondary.opacity(0.4), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                Path { p in
                    p.move(to: point(0, 0)); p.addLine(to: point(c[0], c[1]))
                    p.move(to: point(1, 1)); p.addLine(to: point(c[2], c[3]))
                }.stroke(.secondary, lineWidth: 1)
                Path { p in
                    p.move(to: point(0, 0))
                    for i in 1...80 { let x = Double(i) / 80; p.addLine(to: point(x, Motion.progress(x, c))) }
                }.stroke(Color.accentColor, lineWidth: 2.5)
                ForEach(0..<2, id: \.self) { handle in
                    Circle().fill(Color.accentColor).frame(width: 14, height: 14)
                        .position(point(c[handle * 2], c[handle * 2 + 1]))
                        .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("curve"))
                            .onChanged { drag in
                                model.curve[handle * 2] = min(1, max(0, drag.location.x / size.width))
                                model.curve[handle * 2 + 1] = min(high, max(low, high - drag.location.y / size.height * (high - low)))
                            }
                            .onEnded { _ in model.saveCurve() })
                }
            }.coordinateSpace(name: "curve")
        }
        .frame(width: 260, height: 170)
        .background(RoundedRectangle(cornerRadius: 8).fill(.quaternary.opacity(0.5)))
    }
}
