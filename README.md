# AxisZero OS

**Plan your day by voice or keyboard. Keep your tasks and notes on your Mac.**

Free public beta · Version 0.4 (build 5) · Apple silicon · macOS 14 or later

[Download for Mac](https://dukeonai.com/#axiszero) · [First steps](docs/getting-started.md) · [Watch setup in 3 minutes](https://dukeonai.com/axiszero/instructions.html#walkthrough) · [Watch the demo](https://dukeonai.com/axiszero/AxisZero-Launch.mp4) · [Release notes](CHANGELOG.md)

![Today in AxisZero OS, with a quote to review and Nova ready to help](docs/images/today.png)

## Your first five minutes

1. Open the disk image, drag **AxisZero OS** into **Applications**, then eject the disk image. Launch the app from Applications.
2. Choose **Plan my day with a guide**. Scroll down to **Try a command** and select the quote example.
3. Replace “Friday at 2 PM” with “today” and choose **Ask**. Check **Planned day** and choose **Save**.
4. Open **Morning briefing** to see your task. You can do all of this without an AI account or calendar access.

## From meeting notes to a plan

| Try this | In AxisZero |
| --- | --- |
| “Open Meeting Notes Assistant.” | [AxisZero Voice](docs/voice.md) recognizes English commands on supported Macs. You can also type. |
| Keep one action item | [Agent HR](docs/daily-work.md#hire-and-use-a-specialist) shows what each specialist can access. Review the proposed tasks and choose which to save. |
| Find the decision behind a task | [AxisZero Brain](docs/brain.md) stores Markdown notes. Search them on your Mac or link a note to a task. |
| Make time for the work | Try the [Focus Blocks pack](docs/packs.md) with Daily Planner. Review a proposed block before adding it to Apple Calendar. |

## Bring your own model

Start locally. For AI requests, [connect ChatGPT, Claude through Claude Code or a compatible API](docs/connections.md). Optional Enhanced voice uses your ElevenLabs account. Providers may charge for usage.

Tasks and notes are readable files on your Mac. Check the [privacy guide](PRIVACY.md) before connecting services. [Back up your workspace](docs/brain.md#back-up-and-restore) before changing builds.

## Build from source

Use an Apple silicon Mac with the Swift 6.4 toolchain from Xcode 27. Quit any other copy of AxisZero OS. In the project directory, run

```sh
make check app
open "dist/AxisZero OS.app"
```

The app uses Apple frameworks and has no third-party Swift dependencies. The [build guide](docs/development.md) covers testing, the separate First Use sandbox and local signing.

[All guides](docs/README.md) · [Architecture](docs/architecture.md) · [Contributing](CONTRIBUTING.md) · [Security](SECURITY.md)

## Feedback

What did you try, and what got in the way? Email **feedbackdukeonai@agentmail.to** with the subject **AxisZero beta feedback | 0.4 (5)**. AI summarizes feedback for human review. Leave out private information, keys and attachments. [Report security concerns privately](SECURITY.md).

## License

The original free code, documentation and Focus Blocks example use the [MIT License](LICENSE). The AxisZero name, branding and icon artwork are separate. The icon may accompany AxisZero only. See [asset permissions](docs/assets.md).

Built by [DukeOnAI](https://dukeonai.com/).
