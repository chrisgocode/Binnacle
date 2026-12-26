import Foundation

/// Short alert sounds, made from sine waves so there are no sound files to carry.
enum Chime: CaseIterable {
    case soft
    case attention
    case warning
    case go

    private struct Note {
        var pitch: Double
        var start: Double
        var length: Double
    }

    private var notes: [Note] {
        switch self {
        case .soft: [.init(pitch: 660, start: 0, length: 0.45)]
        case .attention: [.init(pitch: 880, start: 0, length: 0.3), .init(pitch: 660, start: 0.18, length: 0.5)]
        case .warning:
            [
                .init(pitch: 988, start: 0, length: 0.16), .init(pitch: 988, start: 0.2, length: 0.16),
                .init(pitch: 988, start: 0.4, length: 0.3),
            ]
        case .go: [.init(pitch: 587, start: 0, length: 0.3), .init(pitch: 880, start: 0.16, length: 0.5)]
        }
    }

    private static let sampleRate = 44_100.0

    /// From -1 to 1.
    var samples: [Double] {
        let end = notes.map { $0.start + $0.length }.max() ?? 0
        return (0..<Int(end * Self.sampleRate)).map { index in
            let time = Double(index) / Self.sampleRate
            return notes.reduce(0) { sum, note in
                let elapsed = time - note.start
                guard elapsed >= 0, elapsed < note.length else { return sum }
                // A quick rise and a slow fall, like a struck bell, with one overtone for warmth.
                let envelope = min(1, elapsed / 0.006) * pow(1 - elapsed / note.length, 2)
                let wave = sin(2 * .pi * note.pitch * elapsed) + 0.25 * sin(4 * .pi * note.pitch * elapsed)
                return sum + 0.4 * envelope * wave
            }
        }
    }

    /// The sound as a 16-bit mono WAV file.
    var wave: Data {
        let samples = samples
        let byteCount = UInt32(samples.count * 2)
        var data = Data()
        func add<Value: FixedWidthInteger>(_ value: Value) {
            withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
        }
        data.append(contentsOf: "RIFF".utf8)
        add(36 + byteCount)
        data.append(contentsOf: "WAVEfmt ".utf8)
        add(UInt32(16))
        add(UInt16(1))
        add(UInt16(1))
        add(UInt32(Self.sampleRate))
        add(UInt32(Self.sampleRate) * 2)
        add(UInt16(2))
        add(UInt16(16))
        data.append(contentsOf: "data".utf8)
        add(byteCount)
        for sample in samples { add(Int16(max(-1, min(1, sample)) * 32_767)) }
        return data
    }
}
