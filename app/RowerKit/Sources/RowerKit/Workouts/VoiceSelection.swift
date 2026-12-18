import Foundation

/// Quality of an installed speech voice; mirrors `AVSpeechSynthesisVoiceQuality` without the
/// framework dependency.
public enum VoiceQuality: Int, Sendable, Comparable {
    case standard, enhanced, premium

    public static func < (lhs: VoiceQuality, rhs: VoiceQuality) -> Bool { lhs.rawValue < rhs.rawValue }
}

public struct VoiceCandidate: Sendable, Equatable {
    public let id: String
    /// BCP 47 code such as "en-US".
    public let language: String
    public let quality: VoiceQuality

    public init(id: String, language: String, quality: VoiceQuality) {
        self.id = id
        self.language = language
        self.quality = quality
    }
}

public enum VoiceSelection {
    /// The best installed premium or enhanced voice for `language`, or `nil` if there is none;
    /// the caller then uses the system's default voice for the language. Standard voices are
    /// never picked: the installed list contains novelty voices (e.g. "Albert", "Bubbles") of
    /// standard quality, so the first one in system order may sound odd. `language` is a code
    /// like "en" or "en-US". A voice whose region matches the one asked for wins over the same
    /// quality in another region; remaining ties keep the system's order.
    public static func best(for language: String, in voices: [VoiceCandidate]) -> VoiceCandidate? {
        let wanted = language.replacingOccurrences(of: "_", with: "-").lowercased()
        let base = wanted.split(separator: "-").first.map(String.init) ?? wanted
        var best: (voice: VoiceCandidate, score: Int)?
        for voice in voices {
            let code = voice.language.replacingOccurrences(of: "_", with: "-").lowercased()
            guard voice.quality > .standard,
                  code.split(separator: "-").first.map(String.init) == base else { continue }
            let score = voice.quality.rawValue * 2 + (code == wanted ? 1 : 0)
            if score > (best?.score ?? -1) { best = (voice, score) }
        }
        return best?.voice
    }
}
