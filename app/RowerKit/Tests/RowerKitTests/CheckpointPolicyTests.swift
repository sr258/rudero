import Testing
import RowerKit

struct CheckpointPolicyTests {
    @Test func firstCheckpointIsAlwaysDue() {
        #expect(CheckpointPolicy.isDue(now: .zero, last: nil, enteredPause: false))
    }

    @Test func dueAfterTenSeconds() {
        #expect(!CheckpointPolicy.isDue(now: .seconds(19.9), last: .seconds(10), enteredPause: false))
        #expect(CheckpointPolicy.isDue(now: .seconds(20), last: .seconds(10), enteredPause: false))
        #expect(CheckpointPolicy.isDue(now: .seconds(35), last: .seconds(10), enteredPause: false))
    }

    @Test func dueWhenPauseEntered() {
        #expect(CheckpointPolicy.isDue(now: .seconds(11), last: .seconds(10), enteredPause: true))
    }
}
