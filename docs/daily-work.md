# Use your own tasks offline

## Plan my day with a guide

On first launch, choose **Plan my day with a guide**. It opens **My tasks** and **What can I do?**

1. Choose **Set up Brain…** to set working hours and a focus time, or skip it.
2. Scroll down inside the panel to **Try a command** and choose the quote example. It fills the request field and submits nothing. Replace “Friday at 2 PM” with “today”, choose **Ask**, check **Planned day** and save.
3. For a focus block, hire Daily Planner through **Specialists**, then open **Morning briefing**. Close an open briefing before hiring. Calendar access is optional.

**What can I do?** stays available in Agent HR. Search it and choose an example to fill the request field.

## Quick capture and brain dump

**Remember a preference.** “Remember that I prefer mornings” opens a note draft. Choose **Review focus preference…** and save if you want to change planning. Saving the note alone leaves the schedule unchanged.

- **Quick capture.** Type or say “Add a task to review the quote Friday at 2 PM”. AxisZero opens the task editor with a proposed title and date. Nothing saves until you do. It reads one trailing English day (today, tomorrow or a weekday) with an optional time such as “2 PM”, “noon” or “midnight”. Anything less clear stays in the title for you to correct. Matching titles need your review. No calendar event is created.
- **Brain dump.** Choose **Brain dump** in My tasks or type “Brain dump”. Put one task on each line, up to 12 lines offline, then select what to keep. With a model connected you can turn on **Use my model to organize text and suggest priorities**, which sends that text to your provider and can cost money. It does not require a specialist hire. **Save as note…** is a separate choice; nothing enters Brain otherwise.


## Hire and use a specialist

Choose **Specialists** (Command-J), or say or type “I need some help with meeting notes.” Review its access and example. Hiring is local. Confirm on screen, then choose **Run**. You can pause or remove one role while keeping your other hires and saved tasks. Back up your workspace before upgrading. Extra hires use format 5, which older builds refuse.

| Specialist | Try it |
|---|---|
| Daily Planner | Try “Plan my morning” and review a suggested focus block. |
| Meeting Notes Assistant | Enter one task per line offline or send notes to your model to extract proposed actions. Check owners and dates, select tasks and review before saving. “Move the first one to Friday” changes the planned day in the preview. Resolve matching titles and verify the final count before adding tasks. |
| Email Assistant | Paste a message and instructions. Review the summary, edit the reply and copy it. The app has no inbox access and cannot send mail. |
| Research Assistant | Supply two sources. Review the comparison, matching passages and unanswered questions. Verify the conclusions yourself. No web search. |

Examples work without a model. For custom AI work, the specialist sends only the displayed inputs and job instructions to the selected provider. Provider limits and charges apply. No other specialist or Agent HR history is included. With Enhanced voice, dictation and speech use ElevenLabs credits. With Standard voice they stay on this Mac. A spoken hire opens a review. It cannot approve itself.

## Correct a meeting task by voice

With AxisZero Voice enabled, open **Meeting Notes Assistant** and review the proposed actions. Scroll below the last task if needed.

1. Choose **Dictate a date change**. Wait for **Listening**, say “Move the first one to Friday,” then choose **Done talking**. Keep AxisZero in front until the transcript appears.
2. Check the words and choose **Preview date change**. Check **Work on** for the new date. The deadline and selection stay as they were. Use the date picker for a specific date or a task beyond the first five.
3. Select the tasks to keep. With Enhanced voice, optional **Voice preview** shows the counts before sending them to ElevenLabs for playback. With Standard voice, **Read aloud on this Mac** plays them locally. The counts omit task names and owners.
4. Choose **Review tasks**, then **Add tasks** to save or **Cancel** to keep editing. The built-in fictional example is for practice and cannot save tasks.

## Work with tasks

- **Add from another app.** After setup, enable **Quick capture from any app** in **My tasks** or the **File** menu. With AxisZero running, press **Option-Shift-Command-N**. Review and save the task, or press Escape. If an editor or voice session is active, finish it first. If another app owns the shortcut, use **Add task** or free the shortcut and try again.
- **Keep the right commitments.** Add an optional owner on one line, up to 120 characters. This is a label. It sends no invitation. When adding tasks, titles that differ only in case or spacing count as matches. Check the open task or earlier selection, then choose **Keep both**, **Keep all**, **Skip**, or edit the title. Meeting Notes and Brain dump show the actual number to add before confirmation.
- **Remember why.** Save a decision in **Brain** first. Add or edit a task, expand **Link a Brain note**, find the title and choose the note. Review it and save the task. Open **Edit** and **Linked Brain note** to read it later. Renaming the note preserves the link. Deleting it leaves the task intact. Choose **Unlink note** and save to remove the reference. Only the note ID goes into the task. Sharing with an AI provider remains a separate choice.

Choose **Start with my tasks** on first launch or **My tasks** in Today. No account, pack or microphone is required.

1. Choose **Add task** (Command-N). Give it a title and priority. The planned day defaults to today. You can turn it off, choose a due day separately or add an estimate in minutes.
2. Use the pencil to edit, the circle to complete or reopen, and the trash button to remove. **Undo** restores the most recent removal while you stay in this view. Open tasks appear overdue first, then by priority and due date.
3. Choose **Brain** (Shift-Command-M), then **What you remember**. Set working hours and preferred focus time, then add priorities and project notes. Use **Save** (Command-Return). Clear one field and save, or choose **Clear all…** and confirm **Clear all preferences**. This clears the project notes field and preferences. Separate Markdown notes and tasks remain.

Tasks and preferences are saved locally in plain JSON and notes in Markdown. AxisZero does not automatically give them to a model or voice service. Live drafts use the text you submit and the installed focus length.

## Plan and review your day

Both routines are available in **My tasks** all day. They work offline.

- **Morning briefing** (Shift-Command-B) shows overdue work, up to three priorities and time remaining within your work hours. Add busy periods manually for today. They clear when you quit or the day changes. With Daily Planner active, the first suggestion uses your task estimate, otherwise the installed Focus Blocks length or a 30-minute default. The suggestion alone creates no event.
- **Evening review** (Shift-Command-E) shows what you finished today and what remains. Leave tasks in place, move selected work to tomorrow or mark it complete. Review the changes before confirming. Moving a task preserves its original deadline. Cancel leaves your list unchanged.

## Optional calendars and voice

In Morning briefing, **Times unchecked** means calendar conflicts may be missing. Choose **Use my calendars** to review the permission request or **Skip** to keep planning manually. After **Continue**, allow Full Access in macOS and select the calendars to check. AxisZero checks busy periods on those calendars. **Refresh** checks again. If permission or a selected calendar disappears, the briefing discards the previous calendar results. Your manual busy periods remain available.

To book a suggestion, select **Preview calendar block**. Check the title, time zone, duration and destination. Choose **Back** to cancel or **Add to Calendar** to create one event. AxisZero checks the suggestion, conflicts, access and destination again. Check Calendar if the result is uncertain. AxisZero records each submitted start time as an empty folder in `~/Library/Application Support/AxisZero OS/Focus Block Claims` and blocks retries for that start even after a failed or deleted event. Edit or remove events in Calendar.

Choose **Reminders** in My tasks or ask “Remind me to review my day every Friday at 4 PM.” Check the fields, including AM or PM, and the next run before saving. You can change, pause, skip or remove a reminder. Each target has one daily or weekly reminder in local time. A missed run appears once when you return to My tasks. Prompts never run jobs in the background.

To get alerts after quitting, switch on **Mac notifications** in **Reminders** and allow notifications on this Mac. Open **My tasks** to see which reminder is due. Alerts omit names and task details. Daily and weekly alerts repeat even if you left **Example** open. After skipping a future run, AxisZero schedules individual dates for that reminder until you reopen it after the skipped time. This queue holds 10–60 occurrences per skipped reminder, depending on your active reminders. Reopen after the skipped date to resume regular repetition. While AxisZero waits for macOS, respond to the notification prompt for this app. If notifications are off in System Settings, choose **Open Notification Settings**, select **AxisZero OS** and turn on **Allow notifications**. If macOS couldn’t enable alerts for this copy, turn the switch off and on to retry. In-app reminders still work. Turn the switch off before removing the app.

Calendar selection persists in app preferences. **Disconnect calendars** clears that selection. To revoke system permission too, use System Settings under Privacy & Security, then Calendars.

In My tasks, type “Brief me on my day” or “Review my day” and choose **Ask**, or say the command with voice. A recognized daily command opens the local screen. With Standard voice, other words stay in the request field for you to review. With Enhanced voice, ElevenLabs transcribes the audio and unrecognized speech in a conversation can reach your connected chat model.

A recognized specialist request opens a preview, stops listening and shows the matching words. If the role is wrong, choose another on screen or close the preview. A separate sentence matching a role request can open the preview even if the transcript includes another sentence. Conflicting roles stop the turn. This check depends on transcription and sentence breaks. With Enhanced voice, ElevenLabs still receives the audio and reads the role name using credits, excluding the transcript. In a room with other voices, choose **Talk**, then **Done talking** and check the transcript before choosing **Ask**.

Opening a daily routine is silent. Titles, notes and event details stay out of the spoken counts. Personal summaries cannot be replayed with **Repeat**. Task changes still require confirmation on screen.

## Try the offline example

**Use a fresh workspace for this exercise.** Removing the planner or resetting the sample also clears its installed preset in My tasks. Back up existing work before practicing removal.

`AxisZero OS.app` runs offline in Sample mode. Agent HR uses predictable local replies and a fictional schedule. You approve each hire, and the app saves your workspace on this Mac. Sample mode is a permanent feature.

1. Choose **Set up my workspace**. Use Tab to move between names. Save with Return. Blank fields use “My workspace” and “Nova”. Choose **Connect later**.
2. In Today, choose **Example**, then type “Plan my morning” and press Return, or use the matching shortcut. You can also type “Install a pack” to open the built-in pack library.
3. Review what Daily Planner can read and draft. Choose **Decline**, ask again and select **Confirm hire**.
4. Today suggests 9:30 AM for the quote. Nothing is booked or sent. Quit and reopen to see both names and the hire.
5. Ask again and choose **Confirm again** to reuse the same role. **Run sample** drafts locally. **Pause** blocks new runs until **Resume**. Choose **Undo hire** and confirm removal to clear the role across restarts.

**Edit setup** (Command-comma) reopens the form. Back keeps a draft. Cancel (Escape) or **Skip to Sample mode** opens Today without applying edits. Use **Resume setup** for pending names. If an edit cannot be saved, retry **Save** or choose **Discard unsaved edits** to close the sheet. Previously saved drafts remain. In the offline example, **Reset sample** clears the conversation, hire and pack settings after confirmation. Tasks, notes, preferences, names and setup progress stay intact.

| Planner action | Shortcut |
| --- | --- |
| Decline or cancel the preview and return to the request field | Escape |
| Test an unverified sample | Shift-Command-T |
| Approve the verified hire or pack shown on screen | Command-Return |
| Run the installed planner in Sample mode | Shift-Command-R |
| Open the removal confirmation | Shift-Command-U |

[All guides](README.md) · [Project home](../README.md)
