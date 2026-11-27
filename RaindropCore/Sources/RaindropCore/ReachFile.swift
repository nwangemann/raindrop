import Foundation

/// A point in the data files' integer units of 0.00001 degrees.
public struct QuantizedPoint: Hashable, Sendable {
    public static let unitsPerDegree = 100_000

    public var x: Int32
    public var y: Int32

    public init(x: Int32, y: Int32) {
        self.x = x
        self.y = y
    }

    public var coordinate: Coordinate {
        Coordinate(
            latitude: Double(y) / Double(Self.unitsPerDegree),
            longitude: Double(x) / Double(Self.unitsPerDegree)
        )
    }
}

/// A decoded tile or trunk file: a set of river reaches with their downstream
/// links and geometry. The layout is specified in the pipeline's `container.py`.
///
/// Reaches are sorted by id. Every line runs upstream to downstream.
public struct ReachFile: Sendable {
    public enum Kind: UInt8, Sendable {
        case tile = 0
        case trunk = 1
    }

    /// How a journey ends, recorded on the last reach of a network.
    public enum Ending: UInt8, Sendable {
        /// A lake with no outflow, such as the Great Salt Lake.
        case inlandLake = 1
        case ocean = 2
        /// A basin with no outflow and no lake, such as Death Valley.
        case dryBasin = 3
    }

    public enum DecodeError: Error, Equatable {
        case notARaindropFile
        case unsupportedVersion(UInt8)
        case truncated
        case trailingBytes
        case invalid(String)
    }

    public static let supportedVersion: UInt8 = 6
    public static let noDownstream: Int64 = -1

    public let kind: Kind
    /// Source regions with reaches in this file. A tile on a boundary has more than one.
    public let regions: [Int]
    public let ids: [Int64]
    /// Id of the next reach downstream, or `noDownstream`.
    public let downstream: [Int64]
    /// Strahler stream order of each reach.
    public let orders: [UInt8]
    /// The file's order bytes: the order in bits 0-3, a lake flag in bit 4, the ending in bits 5-6,
    /// a reservoir flag in bit 7.
    private let packedOrders: [UInt8]
    public let lengthsM: [Int32]
    /// Position in `regions` of each reach's region. Empty when the file has one region.
    private let regionIndex: [UInt8]

    /// Names used in this file, ready to show ("Missouri River", "Lake Powell").
    public let names: [String]
    /// Position in `names` of each reach's name plus one; 0 for a reach without a name.
    private let nameIndex: [UInt32]
    /// For each reach that ends a network, by position: the name of where it ends, as position in `names` plus one.
    private let endingNameIndex: [Int: UInt32]

    /// Headwater streams that flow into the upstream end of a reach. They have no id.
    public let branchParents: [Int]

    private let points: [QuantizedPoint]
    private let lineStarts: [Int]
    private let branchPoints: [QuantizedPoint]
    private let branchStarts: [Int]

    public var count: Int { ids.count }
    public var branchCount: Int { branchParents.count }

    /// Position of a reach id, or nil.
    public func index(of id: Int64) -> Int? {
        var low = 0
        var high = ids.count
        while low < high {
            let mid = (low + high) / 2
            if ids[mid] < id { low = mid + 1 } else { high = mid }
        }
        return low < ids.count && ids[low] == id ? low : nil
    }

    /// The source region a reach belongs to; its trunk file continues the reach.
    public func region(of index: Int) -> Int? {
        regionIndex.isEmpty ? regions.first : regions[Int(regionIndex[index])]
    }

    /// True if the reach runs through a lake or reservoir.
    public func isInLake(_ index: Int) -> Bool {
        packedOrders[index] & 0x10 != 0
    }

    /// How the journey ends, if this is the last reach of a network and the ending is known.
    public func ending(_ index: Int) -> Ending? {
        Ending(rawValue: (packedOrders[index] >> 5) & 0x03)
    }

    /// True if the reach runs through a lake that is known to be a reservoir.
    public func isInReservoir(_ index: Int) -> Bool {
        packedOrders[index] & 0x90 == 0x90
    }

    /// The reach's name, if it has one. A reach in a lake carries the lake's name.
    public func name(_ index: Int) -> String? {
        nameIndex[index] == 0 ? nil : names[Int(nameIndex[index]) - 1]
    }

    /// The name of the sea the journey ends in, if this reach ends a network at a named sea.
    public func endingName(_ index: Int) -> String? {
        endingNameIndex[index].map { names[Int($0) - 1] }
    }

    public func line(_ index: Int) -> ArraySlice<QuantizedPoint> {
        points[lineStarts[index]..<lineStarts[index + 1]]
    }

    public func branchLine(_ branch: Int) -> ArraySlice<QuantizedPoint> {
        branchPoints[branchStarts[branch]..<branchStarts[branch + 1]]
    }

    public init(data: Data) throws {
        var reader = ByteReader(data)
        guard try reader.bytes(4) == [0x52, 0x44, 0x52, 0x50] else { throw DecodeError.notARaindropFile }  // "RDRP"
        let version = try reader.byte()
        guard version == Self.supportedVersion else { throw DecodeError.unsupportedVersion(version) }
        guard let kind = Kind(rawValue: try reader.byte()) else { throw DecodeError.invalid("kind") }
        self.kind = kind

        let regionCount = Int(try reader.byte())
        regions = try (0..<regionCount).map { _ in Int(try reader.uint16()) }
        let originX = Int64(try reader.int32())
        let originY = Int64(try reader.int32())

        let count = try reader.count()
        var ids = [Int64]()
        ids.reserveCapacity(count)
        var previous: Int64 = 0
        for _ in 0..<count {
            previous += Int64(truncatingIfNeeded: try reader.varint())
            ids.append(previous)
        }
        self.ids = ids

        var downstream = [Int64]()
        downstream.reserveCapacity(count)
        for index in 0..<count {
            let link = try reader.varint()
            downstream.append(link == 0 ? Self.noDownstream : ids[index] + ByteReader.unzigzag(link - 1))
        }
        self.downstream = downstream

        packedOrders = try reader.bytes(count)
        orders = packedOrders.map { $0 & 0x0F }
        regionIndex = regionCount > 1 ? try reader.bytes(count) : []
        guard regionIndex.allSatisfy({ Int($0) < regionCount }) else { throw DecodeError.invalid("region index") }
        lengthsM = try (0..<count).map { _ in Int32(clamping: try reader.varint()) }

        let nameCount = try reader.count()
        names = try (0..<nameCount).map { _ in
            guard let name = String(bytes: try reader.bytes(try reader.count()), encoding: .utf8) else {
                throw DecodeError.invalid("name")
            }
            return name
        }
        nameIndex = try (0..<count).map { _ in
            let position = try reader.varint()
            guard position <= UInt64(nameCount) else { throw DecodeError.invalid("name index") }
            return UInt32(position)
        }
        var endingNames: [Int: UInt32] = [:]
        for index in 0..<count where packedOrders[index] & 0x60 != 0 {
            let position = try reader.varint()
            guard position <= UInt64(nameCount) else { throw DecodeError.invalid("name index") }
            if position > 0 { endingNames[index] = UInt32(position) }
        }
        endingNameIndex = endingNames

        (points, lineStarts) = try Self.readLines(&reader, count: count, originX: originX, originY: originY)

        let branchCount = try reader.count()
        var parents = [Int]()
        parents.reserveCapacity(branchCount)
        var branchPoints = [QuantizedPoint]()
        var branchStarts = [0]
        for _ in 0..<branchCount {
            let parent = try reader.count()
            guard parent < count else { throw DecodeError.invalid("branch parent") }
            parents.append(parent)
            try Self.readLine(&reader, into: &branchPoints, originX: originX, originY: originY)
            branchStarts.append(branchPoints.count)
        }
        branchParents = parents
        self.branchPoints = branchPoints
        self.branchStarts = branchStarts

        guard reader.isAtEnd else { throw DecodeError.trailingBytes }
    }

    private static func readLines(
        _ reader: inout ByteReader, count: Int, originX: Int64, originY: Int64
    ) throws -> ([QuantizedPoint], [Int]) {
        var points = [QuantizedPoint]()
        var starts = [0]
        starts.reserveCapacity(count + 1)
        for _ in 0..<count {
            try readLine(&reader, into: &points, originX: originX, originY: originY)
            starts.append(points.count)
        }
        return (points, starts)
    }

    private static func readLine(
        _ reader: inout ByteReader, into points: inout [QuantizedPoint], originX: Int64, originY: Int64
    ) throws {
        let vertexCount = try reader.count()
        var x = originX
        var y = originY
        for _ in 0..<vertexCount {
            x += ByteReader.unzigzag(try reader.varint())
            y += ByteReader.unzigzag(try reader.varint())
            guard let px = Int32(exactly: x), let py = Int32(exactly: y) else {
                throw DecodeError.invalid("coordinate out of range")
            }
            points.append(QuantizedPoint(x: px, y: py))
        }
    }
}

/// Sequential reader over the file's little-endian integers and LEB128 varints.
struct ByteReader {
    private let bytes: [UInt8]
    private var position = 0

    init(_ data: Data) {
        bytes = [UInt8](data)
    }

    var isAtEnd: Bool { position == bytes.count }

    static func unzigzag(_ value: UInt64) -> Int64 {
        Int64(bitPattern: value >> 1) ^ -Int64(bitPattern: value & 1)
    }

    mutating func byte() throws -> UInt8 {
        guard position < bytes.count else { throw ReachFile.DecodeError.truncated }
        defer { position += 1 }
        return bytes[position]
    }

    mutating func bytes(_ count: Int) throws -> [UInt8] {
        guard count >= 0, position + count <= bytes.count else { throw ReachFile.DecodeError.truncated }
        defer { position += count }
        return Array(bytes[position..<position + count])
    }

    mutating func uint16() throws -> UInt16 {
        let raw = try bytes(2)
        return UInt16(raw[0]) | UInt16(raw[1]) << 8
    }

    mutating func int32() throws -> Int32 {
        let raw = try bytes(4)
        return Int32(bitPattern: UInt32(raw[0]) | UInt32(raw[1]) << 8 | UInt32(raw[2]) << 16 | UInt32(raw[3]) << 24)
    }

    mutating func varint() throws -> UInt64 {
        var value: UInt64 = 0
        var shift: UInt64 = 0
        while true {
            let next = try byte()
            guard shift < 64 else { throw ReachFile.DecodeError.invalid("varint too long") }
            value |= UInt64(next & 0x7F) << shift
            if next < 0x80 { return value }
            shift += 7
        }
    }

    /// A varint used as a count or position. Bounded by the bytes left, since
    /// every counted item takes at least one byte; this stops a corrupt file
    /// from asking for a huge allocation.
    mutating func count() throws -> Int {
        let value = try varint()
        guard value <= UInt64(bytes.count) else { throw ReachFile.DecodeError.invalid("count") }
        return Int(value)
    }
}
