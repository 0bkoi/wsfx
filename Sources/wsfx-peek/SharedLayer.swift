import AppKit
import QuartzCore

/// One layer tree shown in any number of windows. Every view draws the same tree, so what
/// moves or plays in it is on the same frame in all of them, also in a window that was
/// hidden until now. Copies in separate windows, even two `AVPlayerLayer`s of one player,
/// come back showing the frame they were hidden with.
///
/// Private Core Animation classes, `CAContext` and `CALayerHost`; nil if macOS has dropped them.
final class SharedLayer {
    private let context: NSObject
    private let id: UInt32
    private let hostClass: CALayer.Type

    private typealias Make = @convention(c) (AnyClass, Selector, UInt32, NSDictionary) -> Unmanaged<NSObject>?

    init?(_ root: CALayer) {
        let make = NSSelectorFromString("contextWithCGSConnection:options:")
        guard let contextClass = NSClassFromString("CAContext"),
              let hostClass = NSClassFromString("CALayerHost") as? CALayer.Type,
              hostClass.instancesRespond(to: NSSelectorFromString("setContextId:")),
              let method = class_getClassMethod(contextClass, make),
              let connection = WindowServer.mainConnection,
              let context = unsafeBitCast(method_getImplementation(method), to: Make.self)(
                  contextClass, make, UInt32(bitPattern: connection), [:])?.takeUnretainedValue(),
              context.responds(to: NSSelectorFromString("setLayer:")),
              context.responds(to: NSSelectorFromString("contextId")),
              let id = (context.value(forKey: "contextId") as? NSNumber)?.uint32Value, id != 0 else { return nil }
        context.setValue(root, forKey: "layer")
        self.context = context
        self.id = id
        self.hostClass = hostClass
    }

    /// A layer that shows the tree with its origin at the layer's own.
    func makeView() -> CALayer {
        let view = hostClass.init()
        view.anchorPoint = .zero
        view.setValue(NSNumber(value: id), forKey: "contextId")
        return view
    }
}
