# AxisZero OS privacy and reporting

**AxisZero OS 0.4 · Mac public beta · build 5**

AxisZero runs on your Mac. The app has no DukeOnAI sign-in, telemetry service or automatic feedback upload. You decide whether to use a connected service. Local files are readable and the app does not encrypt them.

## Optional First Use test

The [First Use build](docs/development.md#test-in-isolation) has a separate macOS sandbox. It has no network entitlement. It can save inside its container and open or save files you select. Voice, calendar setup, global capture, Mac notifications and provider connections are unavailable. The regular app’s Sample mode uses the normal workspace and shares its hires and settings. The full build described below has different permissions.

## What the full app keeps

- The [workspace](docs/storage.md) stores names, hires, tasks, reminders, planning preferences, pack settings and any saved pack records. Brain writes separate Markdown notes. Files live under `~/Library/Application Support/AxisZero OS/`. Search is local. Task owners are plain text. A linked task contains a note ID, and linking never grants model access.
- The global shortcut registers one key combination while the app runs. It does not record typing. If enabled, macOS Notification Center stores local reminder schedules and generic alerts that may appear on the lock screen. They contain no task titles, notes or owners. Turn off **Mac notifications** in **Reminders** to remove pending and delivered AxisZero alerts.
- [Backups, repair copies and exports](docs/brain.md) may contain the full text of notes and records. Restore can leave a previous copy and an interrupted restore can leave a recovery journal. Keep the folder intact during recovery. Removing a note does not remove older copies. Cloud folders, Mac backups, shared calendars and clipboard tools can keep independent copies.
- Chat and replay audio live in app memory. Saving a result creates a separate record. Mac preferences remember your shortcut and alert switches, voice choice and last connection type. The microphone and model connection stay inactive on launch. Other settings may include provider URLs, model IDs, calendar identifiers and a ChatGPT host identifier. Saved API keys, ChatGPT tokens and saved account labels use macOS Keychain. **Disconnect ChatGPT** clears active tokens and requests revocation. Labels and other saved accounts’ tokens can remain. See [removal steps](#upgrade-recovery-and-removal).
- Calendar write attempts create a folder named for the proposed start timestamp in `Focus Block Claims` alongside the workspace. This duplicate check can persist after a failed save. It stays outside exported backups.

## When data can leave the Mac

| Choice | Recipient and data |
| --- | --- |
| Connect or check a key | The selected provider receives authentication or key verification requests and applicable model details. ChatGPT uses OpenAI’s browser sign-in, profile and email scopes, a local callback and a persistent installation ID. AxisZero stores the connection on this Mac. A custom endpoint receives your key and requests. Verify its operator and URL first. |
| Check or use Claude Code | The separately installed Claude Code app manages sign-in. AxisZero compares status details in memory, including email and organization when available, before sending. It does not import Claude login tokens. Claude Code sends approved work to its configured provider with tools and session persistence off. Managed policies and provider retention can still apply. Switch to Sample to disconnect in AxisZero. Sign out separately in Claude Code. |
| Ask, plan or run a connected specialist | The selected service receives the job instructions and submitted text. Ask can include three recent exchanges. Planning can include the focus duration. A reviewed **Send once** includes selected notes’ titles and full contents for that job. If you request a pack draft rewrite, the selected API receives the confirmed draft. Avoid sharing third-party information without permission. |
| Standard Mac voice | Speech recognition requires on-device support. If unavailable, type instead. Choosing to submit recognized text to a model sends that text. |
| Enhanced voice | ElevenLabs receives microphone audio for transcription and text for playback. Nearby speech can be captured. Conversation mode can forward recognized turns to the chosen model automatically. Credits may apply. Stop with Command-period. |
| Apple Calendar | Full Access is a broad macOS permission. Morning briefing uses busy times from selected calendars. An approved block writes its title and time to the chosen calendar. Sync and sharing can expose the event to the provider or other people. |

Providers control their own use, retention and fees. Stop cannot recall a request. See [connection removal and uninstall](#upgrade-recovery-and-removal). Remove saved keys and disconnect before quitting. Removing the app alone leaves local data, preferences, backups, external events and subscriptions in place.

## Privacy questions and security notices

Email **dukeonai@agentmail.to** with a short, non-sensitive description and app version. AgentMail receives your email address and message. AI may help sort mail or draft a reply. For a sensitive report, ask for a private transfer method first. Keep credentials, backups, personal data, screenshots, logs and vulnerability details out of initial email and public issues. No response time is guaranteed.

For ordinary beta feedback, use **feedbackdukeonai@agentmail.to**. AgentMail receives your address and message. AI summarizes feedback for human review. Send only a brief description with fictional examples. Leave out personal information and attachments.

## Upgrade, recovery and removal

Before replacing the app, quit AxisZero and copy `~/Library/Application Support/AxisZero OS/workspace.json` and the `Brain` folder beside it to a private location. In Finder use **Go** then **Go to Folder** to reach the directory. Keep the old app and its matching backup together. Open the replacement and check your names, tasks, notes and planner. If the workspace cannot open, preserve the unreadable file separately. Restore a compatible copy and choose **Try again**.

To stop using Claude Code in AxisZero, switch to **Sample** or quit. This leaves your independent Claude Code login intact. To sign out there as well, use `claude auth logout` in Terminal.

To remove saved connections, use **Disconnect ChatGPT** and **Remove key** for each saved provider and ElevenLabs before quitting. For a custom service, enter the original base URL with a matching format and valid model ID to enable removal. The key is tied to the normalized base URL. To retire other ChatGPT sign-ins, revoke each connection through the relevant account’s settings. **Disconnect ChatGPT** acts on the active account only.

For a complete local cleanup, quit the app. In Keychain Access, check the service and account carefully. Removing `com.dukeonai.AxisZero.ChatGPT` for `plan-connections` clears all AxisZero ChatGPT labels and tokens from this Mac. Legacy provider entries use `com.dukeonai.AxisZero.provider` with the provider name or `Endpoint ` followed by the base URL. Remove only the intended entry. Deleting a local copy does not revoke access with a provider.

**Disconnect calendars** clears the calendar selection. Review Calendar, Microphone and Speech Recognition permissions in System Settings under Privacy & Security.

To uninstall, quit and move the app to Trash. Your workspace, Brain notes, backups, preferences and any remaining Keychain items are separate. Keep the workspace and Brain folder for a reinstall or move them to a private backup. Uninstalling does not cancel provider subscriptions.
