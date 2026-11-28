import SwiftUI
import WSCore

struct Timings: View {
    @ObservedObject var model: Model
    private static let arrows = ["left": "←", "right": "→", "up": "↑", "down": "↓"]

    private func bar(_ item: SwitchTimeline, scale: Double) -> some View {
        Canvas { context, size in
            func fill(_ from: Int, _ to: Int, _ y: Double, _ color: Color) {
                let rect = CGRect(x: Double(from) * scale, y: y, width: max(1, Double(to - from) * scale), height: 7)
                context.fill(Path(rect), with: .color(color))
            }
            let motion = item.motion ?? item.riftStart ?? item.queued
            fill(0, item.queued, 2, .gray)
            fill(item.queued, motion, 2, .orange)
            if let moved = item.motion { fill(moved, item.handoff ?? item.last, 2, .accentColor.opacity(0.7)) }
            if let from = item.riftStart, let to = item.riftEnd { fill(from, to, 11, .purple) }
            for (time, color) in [(item.confirmed, Color.green), (item.handoff, Color.primary)] {
                if let time { context.fill(Path(CGRect(x: Double(time) * scale, y: 0, width: 2, height: 20)), with: .color(color)) }
            }
        }
        .frame(height: 20)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                ForEach([("launch", Color.gray), ("waiting to move", .orange), ("moving / holding", .accentColor),
                         ("rift-cli", .purple), ("confirmed", .green), ("handoff", .primary)], id: \.0) { entry in
                    HStack(spacing: 4) { Circle().fill(entry.1).frame(width: 8, height: 8); Text(entry.0) }
                }
            }.font(.caption)
            Text("Number: key press to first motion. “merged”: a later press replaced it before Rift was asked.").font(.caption).foregroundStyle(.secondary)
            GeometryReader { geo in
                let longest = max(800, model.switches.map(\.last).max() ?? 0)
                let width = max(100, geo.size.width - 270)
                ScrollView {
                    VStack(spacing: 6) {
                        ForEach(model.switches) { item in
                            HStack(spacing: 8) {
                                Text("\(item.clock.suffix(8)) \(Timings.arrows[item.direction] ?? "")\(item.target.map { " \($0)" } ?? "")").frame(width: 100, alignment: .leading)
                                Text(item.motion.map { "\($0)ms" } ?? "—")
                                    .frame(width: 60, alignment: .trailing).bold()
                                bar(item, scale: width / Double(longest)).frame(width: width)
                                Text(item.problem ?? (item.merged ? "merged" : item.start == .capture ? "captured" : item.start == .old ? "old image" : item.start == .turn ? "turned" : ""))
                                    .foregroundStyle(item.problem == nil ? Color.secondary : .red)
                                    .frame(width: 86, alignment: .leading)
                            }
                            .font(.system(size: 11, design: .monospaced))
                        }
                    }
                }
            }
        }
        .padding(16)
    }
}
