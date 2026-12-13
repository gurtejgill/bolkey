import XCTest

final class GurmukhiToPinglishTests: XCTestCase {

    private struct Vector: Decodable {
        let name: String
        let input: String
        let expected: String
    }

    func testSharedPinglishVectors() throws {
        let bundle = Bundle(for: Self.self)
        guard let url = bundle.url(forResource: "pinglish_test_vectors", withExtension: "json") else {
            XCTFail("Missing pinglish_test_vectors.json in test bundle")
            return
        }
        let data = try Data(contentsOf: url)
        let vectors = try JSONDecoder().decode([Vector].self, from: data)
        XCTAssertFalse(vectors.isEmpty)

        for vec in vectors {
            let actual = GurmukhiToPinglish.convert(vec.input)
            XCTAssertEqual(actual, vec.expected, "Failed vector '\(vec.name)' for input '\(vec.input)'")
        }
    }

    func testTranscriptCleanerPinglishAndCommands() {
        let raw = "[MUSIC] ਸਤਿ ਸ੍ਰੀ ਅਕਾਲ ਵੀਰੇ, ਕੀ ਹਾਲ ਹੈ? [BLANK_AUDIO]"
        let out = TranscriptCleaner.process(rawText: raw, mode: .pinglish)
        XCTAssertEqual(out, "Sat sri akal veere, ki haal hai?")

        let cmd = "hello comma um i am ready full stop wrong line scratch that see you soon question mark"
        let cleaned = TranscriptCleaner.process(rawText: cmd, mode: .english, enableVoiceCommands: true)
        XCTAssertEqual(cleaned, "Hello, I am ready. See you soon?")
    }
}
