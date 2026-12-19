import AppKit
import Combine
import FloatKit
import SwiftUI
import WSCore

private enum PanelWidth {
    static let controls: CGFloat = 292
    static let withTimings: CGFloat = 892
}

private let panelHeight: CGFloat = 640

struct Panel: View {
    @ObservedObject var model: Model
    @ObservedObject var state: FloatState

    private var timings: Bool { state.width == PanelWidth.withTimings }
    /// Press to first motion of the latest switch, shown on the collapsed dot.
    private var latest: Int? { model.switches.first?.motion }

    var body: some View {
        FloatingShell("wsfx", state: state) {
            VStack(spacing: 0) {
                Text(latest.map { "\($0)" } ?? "—").font(.system(size: 16, weight: .bold, design: .rounded))
                Text("ms").font(.system(size: 9)).foregroundStyle(.secondary)
            }
        } buttons: {
            Button { state.width = timings ? PanelWidth.controls : PanelWidth.withTimings } label: {
                Image(systemName: "chart.bar.xaxis")
            }
            .help("Timings")
        } content: {
            // Each column scrolls by itself; the window keeps its height.
            HStack(spacing: 0) {
                ScrollView { Controls(model: model) }
                    .frame(width: PanelWidth.controls)
                if timings {
                    Divider()
                    Timings(model: model).frame(width: 599)
                }
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var window: FloatingController?
    private var looks: AnyCancellable?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let model = Model()
        let timings = CommandLine.arguments.contains("--timings")
        let state = FloatState(width: timings ? PanelWidth.withTimings : PanelWidth.controls, height: panelHeight,
                               collapsed: CommandLine.arguments.contains("--collapsed"))
        let colors = PeekSettings.load().colors
        let tint = colors.background.map { Color(red: $0.red, green: $0.green, blue: $0.blue) } ?? Glass().tint
        // Follows the sliders as they are dragged, before anything is saved.
        looks = model.$numbers.sink { values in
            let value = { (item: NumberSetting) in values[item.key] ?? item.fallback }
            let glass = Glass(tint: tint, opacity: value(.panelOpacity) / 100, blur: Int(value(.panelBlur)),
                              isLight: colors.isLight)
            if glass != state.glass { state.glass = glass }
        }
        window = FloatingController(state: state, rootView: Panel(model: model, state: state))
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
