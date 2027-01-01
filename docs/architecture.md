# How AxisZero OS works

[Package.swift](../Package.swift) defines one Swift executable. SwiftUI presents the workspace. The rules for planning, parsing and validating changes live in [Sources/Core](../Sources/Core).

```mermaid
flowchart TD
  A[Keyboard or voice] --> B[Agent HR]
  B --> C[Local command]
  B --> D[Configured model]
  C --> E[Preview]
  D --> E
  E --> F[User confirmation]
  F --> G[Local workspace]
  F --> H[Selected Apple calendar]
```

This diagram follows a proposed task or calendar change. Speech transcription and model requests can leave the Mac before a save. See [sharing and permissions](../PRIVACY.md).

## Follow a request

| Area | Entry points | Checks |
| --- | --- | --- |
| Startup and persistence | [App](../Sources/App.swift), [Store](../Sources/Store.swift), [Workspace](../Sources/Core/Workspace.swift) | [Setup](../Tests/SetupChecks.swift) |
| Commands and hiring | [Agent HR](../Sources/AgentHR.swift), [local commands](../Sources/Core/LocalCommand.swift), [picker](../Sources/SpecialistPicker.swift) | [Hiring](../Tests/HiringChecks.swift) |
| Meeting notes and task review | [Specialist job](../Sources/SpecialistJob.swift), [tasks](../Sources/PersonalView.swift) | [Specialists](../Tests/SpecialistChecks.swift) |
| Briefings and calendar | [Daily review](../Sources/DailyReview.swift), [Calendar reader](../Sources/CalendarReader.swift) | [Calendar blocks](../Tests/CalendarBlockChecks.swift) |
| Notes and recovery | [Brain](../Sources/Core/Brain.swift), [backups](../Sources/Core/BrainBackup.swift) | [Brain](../Tests/BrainChecks.swift) |
| Model access | [Connections](../Sources/Connections.swift), [API](../Sources/Core/ModelAPI.swift), [Keychain](../Sources/Keychain.swift) | [Providers](../Tests/ProviderChecks.swift) |
| Voice | [Mac audio](../Sources/Voice), [session](../Sources/Core/VoiceSession.swift) | [Voice](../Tests/VoiceChecks.swift), [Mac voice](../Tests/NativeVoiceChecks.swift) |
| Packs | [Focus Blocks](../Sources/Core/FocusPack.swift), [sales](../Sources/Core/SalesPack.swift) | [Focus Blocks](../Tests/FocusPackChecks.swift), [sales](../Tests/SalesChecks.swift) |

[Build and test](development.md) · [Storage formats](storage.md) · [All guides](README.md)
