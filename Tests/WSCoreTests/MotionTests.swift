import CoreGraphics
import Testing
@testable import WSCore

private let slide = Motion(from: .zero, to: CGPoint(x: 1000, y: 0), duration: 0.26, curve: [0.45, 0, 0.25, 1])

@Test func curveStartsAndEndsAtRest() {
    #expect(abs(slide.position(at: 0).x) < 0.01)
    #expect(abs(slide.position(at: 0.26).x - 1000) < 0.01)
    #expect(abs(slide.velocity(at: 0).x) < 50)
    #expect(slide.velocity(at: 0.26) == .zero)
}

@Test(arguments: [CGPoint(x: 2000, y: 0), CGPoint(x: 0, y: 0), CGPoint(x: 1000, y: 800)])
func turnKeepsPositionAndVelocity(target: CGPoint) {
    // Early enough that the remaining distance never forces the speed limit.
    let t = 0.08
    let from = slide.position(at: t), speed = slide.velocity(at: t)
    let turn = Motion(from: from, to: target, duration: 0.208, velocity: speed)
    let h = 0.00001
    let start = turn.position(at: 0), next = turn.position(at: h)
    #expect(start == from)
    #expect(abs((next.x - start.x) / h - speed.x) < abs(speed.x) * 0.01)
    #expect(abs((next.y - start.y) / h - speed.y) < 10)
    #expect(abs(turn.position(at: 0.208).x - target.x) < 0.01)
    #expect(abs(turn.position(at: 0.208).y - target.y) < 0.01)
}

@Test func fastApproachDoesNotOvershoot() {
    let turn = Motion(from: .zero, to: CGPoint(x: 50, y: 0), duration: 0.2, velocity: CGPoint(x: 9000, y: 0))
    #expect(turn.samples().allSatisfy { $0.x >= 0 && $0.x <= 50.01 })
}

@Test func lateTurnWithFastStartingCurveAnswersAtOnce() {
    let curve = [0.1, 1, 0, 1]
    let first = Motion(from: .zero, to: CGPoint(x: 1000, y: 0), duration: 0.7, curve: curve)
    // Pressed again in the tail, where the camera has all but stopped.
    let turn = Motion.turn(from: first.position(at: 0.3), to: CGPoint(x: 2000, y: 0), duration: 0.7,
                           velocity: first.velocity(at: 0.3), curve: curve)
    let distance = 2000 - turn.from.x
    #expect(abs(turn.position(at: 0).x - turn.from.x) < 0.01)
    #expect(turn.position(at: 0.06).x - turn.from.x > distance * 0.5)
}

@Test func turnWithSlowStartingCurveKeepsVelocity() {
    let speed = slide.velocity(at: 0.08)
    let turn = Motion.turn(from: slide.position(at: 0.08), to: CGPoint(x: 2000, y: 0), duration: 0.26,
                           velocity: speed, curve: [0.45, 0, 0.25, 1])
    #expect(abs(turn.velocity(at: 0).x - speed.x) < speed.x * 0.05)
}
