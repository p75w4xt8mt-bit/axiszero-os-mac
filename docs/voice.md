# AxisZero Voice

Open **Connections** (Command-K), choose **Voice**, then pick one. You can do this before signing in to anything.

| Choice | What it does | Needs | Cost |
|---|---|---|---|
| **Off** (default) | Typing only. Nothing listens or speaks. | Nothing | None |
| **Standard · Mac voice** | Dictation, local commands, pack guide and read-aloud on this Mac | Microphone and speech recognition permission; on-device support for your language | None |
| **Enhanced · ElevenLabs** | Dictation, conversation, pack guide and read-aloud through ElevenLabs | A connected model and your ElevenLabs key | ElevenLabs credits, plus any model charges |

**Talk**, then **Done talking** within 30 seconds, puts editable text in the request field. **Start conversation** listens in turns. **Stop**, **End conversation** or Command-period cancels. Switching apps or minimizing stops listening. A conversation allows up to ten turns of up to 30 seconds, and a pause of about 1.2 seconds ends a turn. The microphone is off during playback, so speech cannot interrupt it. Say “Stop listening” during your turn to end a conversation.

## Standard · Mac voice

![Mac voice sound and microphone checks](images/mac-voice.png)

- Recognition is required to run on-device. There is no cloud fallback. If your Mac or language cannot do it, AxisZero says so; typing and read-aloud still work.
- Recognition follows your Mac language, except the pack guide, which uses US English. Built-in commands are English.
- Try “Open Research Assistant.” If your Mac hears “hire” as “hi” or “hide,” use “open” and the role name. You still review the role before hiring.
- A recognized local command opens its preview. Anything else stays in the request field. Nothing goes to a model until you choose **Ask**, which shows the destination.
- Standard stays selected after relaunch. The microphone stays idle until you start it. Choose **Off** to forget the choice. Enhanced remembers your preference and requires reconnecting before use.
- On one Apple silicon Mac, the listener heard the installed voice and confirmed a short dictation matched. A short background-sound trial succeeded. Performance varies with room noise and language.

## Enhanced · ElevenLabs

Choose a [plan appropriate to your use](https://elevenlabs.io/terms-of-use). Commercial use may require a paid plan. Use a [restricted ElevenLabs key](https://elevenlabs.io/docs/api-reference/authentication) with a spending limit and speech permissions. **Check key** requests a [single-use listening token](https://elevenlabs.io/docs/api-reference/tokens/create); it does not test playback. **Read aloud** sends reply text to ElevenLabs. **Repeat** reuses audio in memory. Audio is sent with [background filtering](https://elevenlabs.io/docs/eleven-api/guides/how-to/speech-to-text/realtime/transcripts-and-commit-strategies) requested, but other people or a television can still be transcribed.

Before a conversation, review who receives your audio and text. After each pause AxisZero sends the completed transcript and up to three previous exchanges to the selected model, unless it is a local command. If a partial transcript contains “stop listening”, “end conversation” or “stop conversation”, that turn is dropped.

[All guides](README.md) · [Project home](../README.md)
