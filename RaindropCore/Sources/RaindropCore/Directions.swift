import Foundation

/// One line of the journey's directions: what the water does next, and after how far.
public struct Direction: Identifiable, Hashable, Sendable {
    public var id: Int
    /// The stage this line belongs to; for the ending, the last stage.
    public var stageIndex: Int
    /// "Joins the Missouri River", "Enters Lake Powell", "Reaches the Gulf of Mexico".
    public var title: String
    /// Kilometres travelled from the drop before this happens.
    public var afterKm: Double
    /// How long the stage is; nil for the ending.
    public var lengthKm: Double?
    public var isEnding: Bool

    /// "after 412 km · 950 km long"; the first line has only its length, the ending only the distance.
    public func detail(locale: Locale = .current) -> String {
        let after = afterKm > 0 ? "after \(Stage.lengthText(km: afterKm, locale: locale))" : nil
        let length = lengthKm.map { "\(Stage.lengthText(km: $0, locale: locale)) long" }
        return [after, length].compactMap { $0 }.joined(separator: " · ")
    }
}

extension Journey {
    /// The journey as a list of directions: one line per stage, then how it ends.
    public var directions: [Direction] {
        var lines: [Direction] = []
        var travelled = 0.0
        for (index, stage) in stages.enumerated() {
            lines.append(
                Direction(
                    id: index, stageIndex: index, title: title(ofStage: index),
                    afterKm: travelled, lengthKm: stage.lengthKm, isEnding: false
                )
            )
            travelled += stage.lengthKm
        }
        if !stages.isEmpty {
            lines.append(
                Direction(
                    id: stages.count, stageIndex: stages.count - 1, title: terminus.arrival,
                    afterKm: travelled, lengthKm: nil, isEnding: true
                )
            )
        }
        return lines
    }

    private func title(ofStage index: Int) -> String {
        let stage = stages[index]
        let before = index > 0 ? stages[index - 1] : nil
        if stage.kind == .overland {
            let water = stages.indices.contains(index + 1) ? stages[index + 1].phrase : "the nearest water"
            return "Runs over land to \(water)"
        }
        let isLake = stage.kind == .lake || stage.kind == .reservoir
        guard let before else { return "Lands in \(stage.phrase)" }
        if before.kind == .overland { return "Starts down \(stage.phrase)" }
        if isLake { return "Enters \(stage.phrase)" }
        if before.kind == .lake || before.kind == .reservoir { return "Flows out into \(stage.phrase)" }
        return "Joins \(stage.phrase)"
    }
}

extension Terminus {
    /// The last line of the directions: "Reaches the Gulf of Mexico".
    public var arrival: String {
        switch self {
        case .ocean(let name?): "Reaches \(Stage.withArticle(name))"
        case .ocean(nil): "Reaches the sea"
        case .inlandBasin(let name?): "Stays in \(Stage.withArticle(name)), which has no outlet"
        case .inlandBasin(nil): "Ends in a dry basin with no outlet"
        case .unknown: "The mapped water ends here"
        }
    }
}
