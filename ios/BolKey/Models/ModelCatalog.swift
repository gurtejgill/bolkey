import Foundation

enum ModelEngine: String, Codable {
    case nemoCTC = "nemo_ctc"
    case whisper = "whisper"
}

struct ModelFileSpec: Hashable, Codable {
    let name: String
    let url: URL
    let sizeBytes: Int64
}

struct ModelSpec: Identifiable, Hashable {
    let id: String
    let name: String
    let subtitle: String
    let badge: String
    let group: String
    let engine: ModelEngine
    let modes: Set<DictationMode>
    let whisperLanguage: String
    let license: String
    let files: [ModelFileSpec]

    var totalBytes: Int64 {
        files.reduce(0) { $0 + $1.sizeBytes }
    }

    var sizeLabel: String {
        let mb = Double(totalBytes) / 1_000_000.0
        if mb >= 1000.0 {
            return String(format: "%.1f GB", mb / 1000.0)
        }
        return "\(Int(mb)) MB"
    }
}

enum ModelCatalog {
    private static let base = "https://huggingface.co/parismitaglobalsolutions/indicconformer-sherpa-onnx/resolve/main"

    static let all: [ModelSpec] = [
        ModelSpec(
            id: "punjabi-indicconformer",
            name: "Punjabi · IndicConformer",
            subtitle: "AI4Bharat 120M · Best accuracy for Eastern Punjabi (Pinglish & Gurmukhi)",
            badge: "Recommended",
            group: "Punjabi / Pinglish",
            engine: .nemoCTC,
            modes: [.pinglish, .punjabiGurmukhi],
            whisperLanguage: "",
            license: "MIT (AI4Bharat)",
            files: [
                ModelFileSpec(name: "model.int8.onnx", url: URL(string: "\(base)/pa/model.int8.onnx")!, sizeBytes: 197_595_548),
                ModelFileSpec(name: "tokens.txt", url: URL(string: "\(base)/tokens.txt")!, sizeBytes: 67_605),
            ]
        ),
        ModelSpec(
            id: "hinglish-swift",
            name: "Hinglish · Swift",
            subtitle: "Oriserve Whisper Base · Fast romanized Hinglish + Indian English",
            badge: "Recommended",
            group: "Hinglish",
            engine: .whisper,
            modes: [.hinglish],
            whisperLanguage: "hi",
            license: "Apache-2.0 (Oriserve)",
            files: [
                ModelFileSpec(name: "encoder.int8.onnx", url: URL(string: "\(base)/hi-hinglish-swift/encoder.int8.onnx")!, sizeBytes: 29_122_029),
                ModelFileSpec(name: "decoder.int8.onnx", url: URL(string: "\(base)/hi-hinglish-swift/decoder.int8.onnx")!, sizeBytes: 130_781_044),
                ModelFileSpec(name: "tokens.txt", url: URL(string: "\(base)/hi-hinglish-swift/tokens.txt")!, sizeBytes: 816_730),
            ]
        ),
        ModelSpec(
            id: "hinglish-apex",
            name: "Hinglish · Apex (Turbo)",
            subtitle: "Oriserve Whisper Large-v3 Turbo · Highest accuracy Hinglish",
            badge: "Best Quality",
            group: "Hinglish",
            engine: .whisper,
            modes: [.hinglish],
            whisperLanguage: "hi",
            license: "Apache-2.0 (Oriserve)",
            files: [
                ModelFileSpec(name: "encoder.int8.onnx", url: URL(string: "\(base)/hi-hinglish-apex/encoder.int8.onnx")!, sizeBytes: 674_716_505),
                ModelFileSpec(name: "decoder.int8.onnx", url: URL(string: "\(base)/hi-hinglish-apex/decoder.int8.onnx")!, sizeBytes: 361_153_351),
                ModelFileSpec(name: "tokens.txt", url: URL(string: "\(base)/hi-hinglish-apex/tokens.txt")!, sizeBytes: 816_730),
            ]
        ),
        ModelSpec(
            id: "english-nemo",
            name: "English · Fast-Conformer",
            subtitle: "NVIDIA NeMo CTC int8 · Ultra-fast offline English",
            badge: "Recommended",
            group: "English",
            engine: .nemoCTC,
            modes: [.english],
            whisperLanguage: "",
            license: "CC-BY-4.0 (NVIDIA)",
            files: [
                ModelFileSpec(name: "model.int8.onnx", url: URL(string: "\(base)/en/model.int8.onnx")!, sizeBytes: 174_610_057),
                ModelFileSpec(name: "tokens.txt", url: URL(string: "\(base)/en/tokens.txt")!, sizeBytes: 11_433),
            ]
        ),
        ModelSpec(
            id: "whisper-multi-swift",
            name: "Multilingual · Whisper Small",
            subtitle: "OpenAI Whisper Small int8 · Code-switched Punjabi + English",
            badge: "All-in-One",
            group: "Multilingual (Code-Switching)",
            engine: .whisper,
            modes: [.pinglish, .punjabiGurmukhi, .english],
            whisperLanguage: "auto",
            license: "Apache-2.0 (OpenAI)",
            files: [
                ModelFileSpec(name: "encoder.int8.onnx", url: URL(string: "\(base)/whisper-multilingual-swift/encoder.int8.onnx")!, sizeBytes: 112_445_386),
                ModelFileSpec(name: "decoder.int8.onnx", url: URL(string: "\(base)/whisper-multilingual-swift/decoder.int8.onnx")!, sizeBytes: 262_434_151),
                ModelFileSpec(name: "tokens.txt", url: URL(string: "\(base)/whisper-multilingual-swift/tokens.txt")!, sizeBytes: 816_730),
            ]
        ),
        ModelSpec(
            id: "whisper-multi-apex",
            name: "Multilingual · Whisper Turbo",
            subtitle: "OpenAI Whisper Large-v3 Turbo · Best code-switched Punjabi + English",
            badge: "Pro",
            group: "Multilingual (Code-Switching)",
            engine: .whisper,
            modes: [.pinglish, .punjabiGurmukhi, .english],
            whisperLanguage: "auto",
            license: "MIT (OpenAI)",
            files: [
                ModelFileSpec(name: "encoder.int8.onnx", url: URL(string: "\(base)/whisper-multilingual-apex/encoder.int8.onnx")!, sizeBytes: 674_716_477),
                ModelFileSpec(name: "decoder.int8.onnx", url: URL(string: "\(base)/whisper-multilingual-apex/decoder.int8.onnx")!, sizeBytes: 361_152_887),
                ModelFileSpec(name: "tokens.txt", url: URL(string: "\(base)/whisper-multilingual-apex/tokens.txt")!, sizeBytes: 816_730),
            ]
        ),
    ]

    static func byId(_ id: String) -> ModelSpec? {
        all.first { $0.id == id }
    }

    static func compatible(with mode: DictationMode) -> [ModelSpec] {
        all.filter { $0.modes.contains(mode) }
    }
}
