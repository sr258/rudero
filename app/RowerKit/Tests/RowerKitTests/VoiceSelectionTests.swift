import Testing
@testable import RowerKit

struct VoiceSelectionTests {
    private let voices = [
        VoiceCandidate(id: "de", language: "de-DE", quality: .premium),
        VoiceCandidate(id: "en-std", language: "en-US", quality: .standard),
        VoiceCandidate(id: "en-enh", language: "en-GB", quality: .enhanced),
        VoiceCandidate(id: "en-prem", language: "en-AU", quality: .premium),
    ]

    @Test func prefersPremiumThenEnhanced() {
        #expect(VoiceSelection.best(for: "en", in: voices)?.id == "en-prem")
        #expect(VoiceSelection.best(for: "en", in: Array(voices.dropLast()))?.id == "en-enh")
    }

    /// Standard voices are left to the system default (novelty voices are standard quality).
    @Test func standardOnlyGivesNil() {
        #expect(VoiceSelection.best(for: "en", in: [voices[1]]) == nil)
        let novelty = VoiceCandidate(id: "albert", language: "en-US", quality: .standard)
        #expect(VoiceSelection.best(for: "en-US", in: [novelty, voices[2]])?.id == "en-enh")
    }

    @Test func onlyMatchingLanguage() {
        #expect(VoiceSelection.best(for: "de", in: voices)?.id == "de")
        #expect(VoiceSelection.best(for: "de-AT", in: voices)?.id == "de")
        #expect(VoiceSelection.best(for: "fr", in: voices) == nil)
        #expect(VoiceSelection.best(for: "en", in: []) == nil)
    }

    @Test func exactRegionBreaksQualityTies() {
        let list = [
            VoiceCandidate(id: "au", language: "en-AU", quality: .enhanced),
            VoiceCandidate(id: "gb", language: "en_GB", quality: .enhanced),
        ]
        #expect(VoiceSelection.best(for: "en-GB", in: list)?.id == "gb")
        #expect(VoiceSelection.best(for: "en", in: list)?.id == "au")
        let better = [list[1], VoiceCandidate(id: "us-prem", language: "en-US", quality: .premium)]
        #expect(VoiceSelection.best(for: "en-GB", in: better)?.id == "us-prem")
    }
}
