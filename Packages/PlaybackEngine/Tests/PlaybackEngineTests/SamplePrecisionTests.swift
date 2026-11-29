import Foundation
import SFBAudioEngine
import Testing

@testable import PlaybackEngine

/// Аудит Codex S25 №5–6: бейдж bit-perfect горел и там, где движок (Float32)
/// или применённый формат выхода меняли биты.
struct SamplePrecisionTests {
    private let int16 = AudioDeviceController.OutputPrecision(bits: 16, isFloat: false)
    private let int24 = AudioDeviceController.OutputPrecision(bits: 24, isFloat: false)
    private let int32 = AudioDeviceController.OutputPrecision(bits: 32, isFloat: false)
    private let float32 = AudioDeviceController.OutputPrecision(bits: 32, isFloat: true)

    @Test func integerUpTo24BitsSurvivesAWideEnoughOutput() {
        #expect(AudioProbe.SamplePrecision.integer(16).survives(int24))
        #expect(AudioProbe.SamplePrecision.integer(24).survives(int24))
        #expect(AudioProbe.SamplePrecision.integer(24).survives(int32))
        #expect(AudioProbe.SamplePrecision.integer(24).survives(float32))
    }

    @Test func aNarrowerOutputTruncates() {
        #expect(!AudioProbe.SamplePrecision.integer(24).survives(int16))
    }

    @Test func integer32IsRoundedByTheFloat32Engine() {
        #expect(!AudioProbe.SamplePrecision.integer(32).survives(int32))
    }

    @Test func floatSurvivesOnlyAFloat32Output() {
        #expect(AudioProbe.SamplePrecision.float(32).survives(float32))
        #expect(!AudioProbe.SamplePrecision.float(32).survives(int24))
        #expect(!AudioProbe.SamplePrecision.float(64).survives(float32))
    }

    /// Потоки разного вида сверяются каждый: Float32-источник не проходит
    /// через выход, где второй поток — int32.
    @Test func everyOutputStreamMustCarryTheSource() {
        let streams = [float32, int32]
        #expect(!streams.allSatisfy { AudioProbe.SamplePrecision.float(32).survives($0) })
        #expect(streams.allSatisfy { AudioProbe.SamplePrecision.integer(24).survives($0) })
    }

    @Test func float32OutputCarries24IntegerBits() {
        #expect(float32.integerCapacity == 24)
        #expect(int16.integerCapacity == 16)
    }
}

/// Точность, снятая с настоящих файлов фикстур (Tools/make-fixtures.sh).
struct SamplePrecisionFixtureTests {
    @Test func flacReadsAsIntegerOfItsDeclaredDepth() throws {
        let dir = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Fixtures")
        for (name, bits) in [("noise-44100-16.flac", 16), ("noise-192000-24.flac", 24)] {
            let decoder = try AudioDecoder(url: dir.appendingPathComponent(name))
            try decoder.open()
            #expect(AudioProbe.precision(of: decoder) == .integer(bits), "\(name)")
        }
    }
}
