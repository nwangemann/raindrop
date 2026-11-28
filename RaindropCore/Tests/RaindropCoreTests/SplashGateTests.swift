import Testing

@testable import RaindropCore

@Test func theSplashWaitsForTheMap() {
    var gate = SplashGate(minimum: 0.6, maximum: 4)
    #expect(!gate.shouldDismiss(at: 1.5))
    gate.mapReady(at: 1.5)
    #expect(gate.dismissAt == 1.5)
    #expect(gate.shouldDismiss(at: 1.5))
}

@Test func aMapThatIsReadyAtOnceStillShowsTheSplashBriefly() {
    var gate = SplashGate(minimum: 0.6, maximum: 4)
    gate.mapReady(at: 0.05)
    #expect(!gate.shouldDismiss(at: 0.3))
    #expect(gate.dismissAt == 0.6)
}

@Test func aMapThatNeverReportsDoesNotTrapTheUser() {
    let gate = SplashGate(minimum: 0.6, maximum: 4)
    #expect(!gate.shouldDismiss(at: 3.9))
    #expect(gate.shouldDismiss(at: 4))
}

@Test func onlyTheFirstReportCountsAndLateOnesChangeNothing() {
    var gate = SplashGate(minimum: 0.6, maximum: 4)
    gate.mapReady(at: 1)
    gate.mapReady(at: 3)
    #expect(gate.dismissAt == 1)
    var late = SplashGate(minimum: 0.6, maximum: 4)
    late.mapReady(at: 9)
    #expect(late.dismissAt == 4)
}
