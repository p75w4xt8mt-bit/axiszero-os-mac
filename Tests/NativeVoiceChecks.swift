import Foundation

func checkNativeVoice() throws {
    // Cumulative partials replace each other.
    var transcript = MacTranscript()
    transcript.add("Hire", segmentEnded: false)
    transcript.add("Hire a research assistant", segmentEnded: false)
    precondition(transcript.text == "Hire a research assistant")

    // A restart after a pause keeps the earlier sentence; an empty result changes nothing.
    transcript.add("Hire a research assistant.", segmentEnded: true)
    transcript.add("", segmentEnded: false)
    transcript.add("Brief", segmentEnded: false)
    transcript.add("Brief me on my day.", segmentEnded: true)
    precondition(transcript.text == "Hire a research assistant. Brief me on my day.")

    // A system that repeats the whole utterance must not duplicate it.
    transcript.add("Hire a research assistant. Brief me on my day. Thanks", segmentEnded: false)
    precondition(transcript.text == "Hire a research assistant. Brief me on my day. Thanks")

    // Plain errors keep their explanation instead of a generic connection message.
    precondition(VoiceSession.failureMessage(ConnectionFailure("Type instead.")) == "Type instead.")
    precondition(VoiceSession.failureMessage(VoiceFailure.nothingHeard) == VoiceFailure.message(for: VoiceFailure.nothingHeard))
    print("Mac voice transcript and fallback checks passed")
}
