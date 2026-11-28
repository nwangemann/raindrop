import Foundation
import Testing

@testable import RaindropCore

private let denver = Coordinate(latitude: 39.7392, longitude: -104.9903)
private let midAtlantic = Coordinate(latitude: 30, longitude: -40)

@MainActor
private func makeModel(_ fetcher: StubFetcher) -> JourneyModel {
    JourneyModel(source: CachedReachFileSource(fetcher: fetcher, cacheRoot: temporaryCacheRoot()))
}

@MainActor
@Test func startsIdle() {
    let model = makeModel(StubFetcher())
    guard case .idle = model.state else {
        Issue.record("expected idle, got \(model.state)")
        return
    }
    #expect(model.state.origin == nil)
}

@MainActor
@Test func loadsTheDenverJourney() async throws {
    let model = makeModel(StubFetcher())
    await model.load(at: denver)
    guard case .loaded(let traced) = model.state else {
        Issue.record("expected loaded, got \(model.state)")
        return
    }
    #expect(traced.path.count == 864)
    #expect(traced.journey.origin == denver)
    #expect(traced.journey.terminus == .ocean(name: "Gulf of Mexico"))
    #expect(traced.journey.terminus.summary == "Ends in the Gulf of Mexico")
    #expect(traced.journey.stages.last?.reaches.upperBound == traced.path.count)
    #expect(model.state.origin == denver)
}

@MainActor
@Test func showsLoadingWhileFilesDownload() async throws {
    let fetcher = StubFetcher()
    await fetcher.setDelay(.milliseconds(200))
    let model = makeModel(fetcher)
    model.drop(at: denver)
    // The task has not finished its first download yet.
    try await Task.sleep(for: .milliseconds(50))
    guard case .loading(let origin) = model.state else {
        Issue.record("expected loading, got \(model.state)")
        return
    }
    #expect(origin == denver)
}

@MainActor
@Test func offlineIsAFailureThatRetrySolves() async throws {
    let fetcher = StubFetcher()
    await fetcher.fail(with: .offline)
    let model = makeModel(fetcher)
    await model.load(at: denver)
    guard case .failed(let origin, let failure) = model.state else {
        Issue.record("expected failed, got \(model.state)")
        return
    }
    #expect(origin == denver)
    #expect(failure == .offline)
    #expect(failure.canRetry)

    await fetcher.fail(with: nil)
    model.retry()
    try await waitUntilLoaded(model)
}

@MainActor
private func waitUntilLoaded(_ model: JourneyModel) async throws {
    for _ in 0..<200 {
        if case .loaded = model.state { return }
        try await Task.sleep(for: .milliseconds(10))
    }
    Issue.record("never loaded: \(model.state)")
}

@MainActor
@Test func aPointWithNoDataSaysNoRivers() async {
    let model = makeModel(StubFetcher())
    await model.load(at: midAtlantic)
    guard case .failed(_, let failure) = model.state else {
        Issue.record("expected failed, got \(model.state)")
        return
    }
    #expect(failure == .noRivers)
    #expect(!failure.canRetry)
}

@MainActor
@Test func unreadableDataIsBadData() async {
    let fetcher = StubFetcher()
    await fetcher.serve(Data("oops".utf8), at: "tiles/-105/39.bin")
    let model = makeModel(fetcher)
    await model.load(at: denver)
    guard case .failed(_, let failure) = model.state else {
        Issue.record("expected failed, got \(model.state)")
        return
    }
    #expect(failure == .badData)
}

@MainActor
@Test func resetDuringALoadStaysIdle() async throws {
    let fetcher = StubFetcher()
    await fetcher.setDelay(.milliseconds(50))
    let model = makeModel(fetcher)
    async let loading: Void = model.load(at: denver)
    try await Task.sleep(for: .milliseconds(10))
    model.reset()
    await loading
    guard case .idle = model.state else {
        Issue.record("expected idle after reset, got \(model.state)")
        return
    }
}

@MainActor
@Test func aLaterDropWinsOverAnEarlierSlowOne() async throws {
    let fetcher = StubFetcher()
    await fetcher.setDelay(.milliseconds(50))
    let model = makeModel(fetcher)
    async let first: Void = model.load(at: midAtlantic)
    try await Task.sleep(for: .milliseconds(10))
    await model.load(at: denver)
    await first
    #expect(model.state.origin == denver)
    guard case .loaded = model.state else {
        Issue.record("expected loaded, got \(model.state)")
        return
    }
}

@Test func failuresAreClassifiedAndWorded() {
    #expect(JourneyFailure(ReachFileFetchError.offline) == .offline)
    #expect(JourneyFailure(ReachFileFetchError.server(status: 500)) == .server)
    #expect(JourneyFailure(TraceError.noRiverData) == .noRivers)
    #expect(JourneyFailure(TraceError.reachNotFound(1)) == .badData)
    #expect(JourneyFailure(MissingReachFile(path: "trunk/1.bin")) == .badData)
    #expect(JourneyFailure(ReachFile.DecodeError.truncated) == .badData)
    for failure in [JourneyFailure.offline, .server, .noRivers, .badData] {
        #expect(!failure.title.isEmpty)
        #expect(!failure.message.isEmpty)
    }
}

@Test func endingsAreWorded() {
    #expect(Terminus.ocean(name: nil).summary == "Ends in the sea")
    #expect(Terminus.inlandBasin(name: "Great Salt Lake").summary == "Ends in Great Salt Lake, which has no outlet")
    #expect(Terminus.inlandBasin(name: "Salton Sea").summary == "Ends in the Salton Sea, which has no outlet")
    #expect(Terminus.inlandBasin(name: nil).summary == "Ends in a dry basin with no outlet")
    #expect(Terminus.unknown.summary == "The end of this journey isn't mapped")
    #expect(Terminus.ocean(name: "Gulf of Mexico").label == "Gulf of Mexico")
    #expect(Terminus.ocean(name: nil).label == "The sea")
    #expect(Terminus.inlandBasin(name: nil).label == "Dry basin")
}

@Test func stagesReadWellInsideASentence() {
    #expect(Stage(id: 0, name: "Canadian River", kind: .river, lengthKm: 1).phrase == "the Canadian River")
    #expect(Stage(id: 0, name: "Cherry Creek", kind: .stream, lengthKm: 1).phrase == "Cherry Creek")
    let unnamed = Stage(id: 0, name: nil, kind: .stream, lengthKm: 1, context: .tributaryOf("Meramec River"))
    #expect(unnamed.phrase == "a tributary of the Meramec River")
    #expect(Stage.withArticle("Gulf of Mexico") == "the Gulf of Mexico")
    #expect(Stage.withArticle("Hudson Bay") == "Hudson Bay")
}

@MainActor
@Test func aLoadedJourneyStartsAtItsFirstStageAndStepsThroughThem() async throws {
    let model = makeModel(StubFetcher())
    #expect(model.cursor == nil)
    #expect(model.focus == nil)
    model.nextStage()
    #expect(model.cursor == nil)

    await model.load(at: denver)
    let count = try #require(model.cursor?.journey.stages.count)
    #expect(model.cursor?.index == 0)
    #expect(model.cursor?.current?.kind == .overland)
    #expect(model.focus?.current == nil)

    model.previousStage()
    #expect(model.cursor?.index == 0)
    model.nextStage()
    #expect(model.cursor?.index == 1)
    let first = try #require(model.focus?.current)
    #expect(first.lowerBound == 0)
    for _ in 0..<count + 3 { model.nextStage() }
    #expect(model.cursor?.index == count - 1)
    #expect(model.cursor?.current?.name == "Mississippi River")
    #expect(model.focus?.travelled?.upperBound == model.focus?.current?.lowerBound)

    model.restartJourney()
    #expect(model.cursor?.index == 0)

    // A new drop starts again at its first stage; Reset has no stage.
    model.nextStage()
    await model.load(at: denver)
    #expect(model.cursor?.index == 0)
    model.reset()
    #expect(model.cursor == nil)
    #expect(model.focus == nil)
}

@MainActor
@Test func theModelJumpsToAStageFromTheDirections() async throws {
    let model = makeModel(StubFetcher())
    model.showStage(2)
    #expect(model.cursor == nil)
    await model.load(at: denver)
    let directions = try #require(model.cursor?.journey.directions)
    #expect(directions.last?.title == "Reaches the Gulf of Mexico")
    #expect(directions.first?.title.hasPrefix("Runs over land to ") == true)
    let missouri = try #require(directions.first { $0.title == "Joins the Missouri River" })
    model.showStage(missouri.stageIndex)
    #expect(model.cursor?.current?.name == "Missouri River")
    #expect(model.focus?.current != nil)
    model.showStage(try #require(directions.last).stageIndex)
    #expect(model.cursor?.canGoForward == false)
}
