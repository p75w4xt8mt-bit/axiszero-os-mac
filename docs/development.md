# Build on your Mac

## What you need

- An Apple silicon Mac running macOS 14 or later with Swift 6.4 and the macOS 27 SDK. We tested macOS 27.2.1 with Swift 6.4 and the macOS 27 SDK. Use Xcode 27. Swift 6.3.3 fails to type-check the voice command parser.
- Apple Command Line Tools or Xcode. If the tools are missing, run `xcode-select --install` in Terminal and follow the Mac prompts. The tools may require a download.
- A fresh, extracted project folder containing `Makefile` and `Package.swift`. Quit any earlier AxisZero build first. All full builds under the same Mac account use the same [saved workspace](storage.md). Back it up before trying another version.

The local build and offline sample require no paid Apple membership, API key, AI subscription, microphone or calendar. An optional coding assistant may have its own charges and data policy.

## With a coding assistant

Open the extracted folder in Codex or Claude Code. Paste this request.

```text
Build AxisZero OS from the folder I opened. Read docs/development.md and inspect the Makefile first. Check for Apple silicon, Swift 6.4 and the macOS SDK. If tools are missing or another AxisZero copy is running, explain what I need to do and stop. Do not inspect my personal workspace or credentials.

Run make check app as my normal user. Verify the bundled Focus Blocks.json matches Examples/Focus Blocks.json. If a check or build fails, stop and give me the first error. Do not change source code, install packages, change security settings, sign in or use paid services.

On success, open dist/AxisZero OS.app. Leave setup, data access and hire approval to me. Show me where to click for the offline sample. Do not publish, make an installer or connect a model.
```

## By hand

Open Terminal in the extracted folder. Run these lines in order. Stop at the first error.

```sh
make check app
cmp "Examples/Focus Blocks.json" "dist/AxisZero OS.app/Contents/Resources/Focus Blocks.json"
open "dist/AxisZero OS.app"
```

The app stays in `dist`. You can reopen it from Finder. If macOS blocks launch, keep the security settings in place and check the source and build output. A locally built app is for use on that Mac. Share reviewed source with its license instead of forwarding the app.

## Test in isolation

Run `make first-use` and open `dist/AxisZero First Use.app` for a separate sandbox. Use fictional data. Try the [first task](getting-started.md#see-a-task-in-your-briefing), save a note, back up the workspace, then reopen the sandbox. Check that the task and note are still there. This target cannot test connected services or voice. See [privacy](../PRIVACY.md).

## Verify the package

- `make check` compiles the test executable and runs it locally. A failing check stops the build.
- `make app` builds an arm64 release bundle, applies a local signature, verifies it and compares the bundled pack to the example.
- `make preview verify-install` creates a local disk image and verifies its contents on a disposable copy. Distribution signing and notarization are separate maintainer operations.
- For the published download, put the disk image and `SHA256SUMS` in one folder. Run `shasum -a 256 AxisZero-OS-0.4-5.dmg` there and compare the full digest to the matching entry. If they differ, stop.

## What happens after a pull request?

1. **Mac build and tests** runs the checks and builds the app on a hosted Mac. A first-time contributor may need to wait for workflow approval. To reproduce a failure, run `make check app` with Xcode 27.
2. **AxisZero intake** checks the submission and routes it for review. It runs separately and can take longer. A green intake check means the pass finished. Read the labels and comments for any remaining questions.
3. Push corrections to the same branch. If the base changed, bring your branch up to date before merging.

A maintainer reviews changes to the app. Only simple spacing corrections in a guide can merge automatically. For security concerns, follow [private reporting instructions](../SECURITY.md).

## Verification limits

The source checks use fictional records and simulated provider replies. They exercise the connection routes, key handling, voice state, scheduling, file formats and recovery. A provider listing a model does not guarantee a successful generation. Check your model ID and account permissions before use.

Earlier supervised Mac runs covered ChatGPT sign-in and planning, one Kimi request via a custom endpoint, Apple Calendar, both voice modes and keyboard and VoiceOver checks. These results describe the paths tested on one Mac. Other API services, broad accessibility coverage, physical network disconnection, older Macs and unaided first use still need independent verification.

Standard voice requires compatible on-device recognition. Background speech can be mistaken for commands. Use **Talk** to review words first. The app targets macOS 14 and retains [installTap](https://developer.apple.com/documentation/avfaudio/avaudionode/installtap(onbus:buffersize:format:block:)) for compatibility with older systems.

[All guides](README.md) · [Project home](../README.md)
