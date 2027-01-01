# Saved workspace

The app stores UTF-8 JSON at `~/Library/Application Support/AxisZero OS/workspace.json`. Format 1 has an integer `version`, `names` with strings `workspace` and `assistant` (1–48 characters each), a Boolean `setupComplete`, optional unfinished `draft` names and an optional `plannerVersion`. The value 1 represents one built-in Daily Planner. Absence means no hire. The optional Boolean `plannerPaused` pauses an installed planner across restarts. Original files open directly with no migration. Missing pause state means active. Edits, conversation changes and role approval never grant calendar, mail or file access.

For workspaces without personal data, installing Focus Blocks saves the verified settings as `focusPack` and switches to format 2. **Remove pack** restores format 1 for these workspaces. Removing the planner also removes the pack. The original pack file stays untouched.

**Before switching to My tasks**, keep a backup if you may need to reopen this workspace in an older build. Opening My tasks saves format 3, including the last view, task list and preferences under `personal`. Earlier builds refuse this format. Removing a pack or resetting the example preserves format 3. To go back, keep a copy of the new file and restore your earlier backup. Edits made since the backup only exist in the new file.

Setting a **Due time** saves format 4 so older versions cannot silently discard the time. The time follows the local clock on the due day. The highest required format wins. Additional hires require format 5, reminders require 6 and additional pack records or sales links require 7. A task owner or a Brain link requires format 8. Older builds refuse format 8 to protect those details. Removing newer features can lower the required format. Keep a backup before upgrading.

Writes replace the file atomically. If saving fails, check space and permissions, then retry. For unreadable or newer formats, quit, keep a copy, and restore a compatible backup or open it with a compatible build. The app never repairs a damaged file by overwriting it. Conversation, live drafts and audio stay out of the workspace file. The app keeps provider credentials in separate local Keychain entries.

[All guides](README.md) · [Project home](../README.md)
