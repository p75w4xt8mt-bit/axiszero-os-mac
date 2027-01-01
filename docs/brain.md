# Brain and backups

**Share only what you select.** For a connected specialist, choose **Include Brain notes…** or **Draft with Brain notes…** for Daily Planner. Check the role, provider, request and selected notes before choosing **Send once**. This sends their titles and full contents. Selection expires after that request. Changing a selected note before submission invalidates the review. Deleting a note cannot recall a copy already sent.

In **My tasks**, choose **Brain** (Shift-Command-M) for **What you remember**, **Add note**, **Search** and **Back up**. AxisZero keeps its own Brain folder and does not read an Obsidian vault or any other existing vault.

- **Preferences.** Working hours, focus time, priorities and project notes stay in the workspace file and affect local planning.
- **Notes.** Each note is a Markdown file in `~/Library/Application Support/AxisZero OS/Brain`, up to 256 KiB, with a title of up to 200 characters. A short JSON header records its title, category and date. Categories are about, preferences, projects, people, knowledge, decisions and daily.
- **Search.** Matches words in titles and text on this Mac. It is not semantic search. You can also type “Find notes about the quote”, “What do you remember?”, “Remember that I prefer mornings” or “Forget a note”. Changes need confirmation on screen.
- **Markdown in and out.** Import one `.md` or `.markdown` file at a time after a preview, or export a note to a new file. Export does not overwrite an existing file. Deleting a note does not delete exported copies or backups.

For a morning focus window, choose **What you remember** and set **Focus** to **Morning**. For a meeting decision, use **Add note**, choose **Decisions**, enter a title and text, then choose **Save note**.

![Search for the quote returns the matching decision](images/brain.png)

## Back up and restore

1. Open **My tasks → Brain → Backup and restore** and choose **Back up…**. Save the file in a private place.
2. To recover a workspace, choose **Restore…** and select your trusted JSON backup. Review the counts before confirming.
3. Cancel if you expected a merge. Restore replaces your tasks and notes.

- **Back up and restore.** A backup is one readable JSON file, up to 64 MiB, holding the workspace and all Brain notes. It is **not encrypted** and can contain personal information and saved pack records. It excludes provider keys, sign-ins, app preferences such as calendar selection, audio, system permissions and calendar events. Restoring replaces the current workspace and notes. AxisZero first keeps a recovery copy named `.axiszero-restore-recovery.json` in the app folder, which is also readable and holds only the state before the latest restore. An interrupted restore rolls back the next time the app loads.

**Damaged data.** If the workspace or a note cannot be read, choose **Repair from backup…** on the error screen or in Brain. Use only a trusted backup. Check the replacement counts. Confirmation replaces the entire workspace, including any saved pack records. A readable repair copy preserves the original bytes in the app’s Application Support folder. Keep it private. If the repair cannot safely read the originals, it stops. Keep the folder intact for manual recovery.

[All guides](README.md) · [Project home](../README.md)
