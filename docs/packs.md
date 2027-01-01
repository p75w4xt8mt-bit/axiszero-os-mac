# Try a free pack

The built-in **Pack library** includes one free pack. [Focus Blocks](../Examples/Focus%20Blocks.json) changes Daily Planner’s default work period from 30 to 45 minutes. You can try it offline without downloading a file.

1. From Today, choose **Pack library**, ask “What packs are available?” or [use the voice guide](#install-a-pack-by-voice). Agent HR shows Focus Blocks and its effect on your planner. If your installed copy is newer or has different settings at the same version, you’ll see your installed settings.
2. Review the proposed settings and choose **Try sample**. With 9:30 occupied, the check should find 10:00 AM. Cancel to leave everything unchanged.
3. Choose **Install and hire** for a new planner or **Install pack** for an existing one. Choose **Run sample**. The regular fictional schedule has 9:30 free, so the draft starts then and lasts 45 minutes.
4. A repeat uses the same planner. Review a newer version with **Try sample** and **Update pack**. An update keeps a paused planner paused. Use **Remove pack** to keep the planner and restore the default. Use **Undo hire** to remove both.

## Install a pack by voice

1. With AxisZero Voice enabled, start a conversation. Wait for **Listening** and say “Install a pack.” The steps are the same in Standard and Enhanced voice. You can also ask “What packs are available?”
2. Agent HR opens the library and describes Focus Blocks, the proposed change and whether the planner will stay paused. If you opened the library manually, choose **Guide by voice** and confirm.
3. Wait for **Listening for a pack command**. Say “Try sample”, “Run the sample”, “Repeat” or “Cancel”. The guide recognizes English commands. The check runs locally. Unknown commands cannot approve or change a pack.
4. After a passing sample, the microphone stops. Review the result and click the confirmation button to save. **Cancel** leaves the workspace unchanged. While guidance is active, AxisZero Voice reads the successful confirmation aloud.

If the guide misses a command, it shows up to 60 characters of what it heard on screen. You can speak again or click **Try sample**. The text clears on the next command or when guidance ends. AxisZero keeps it out of chat and the saved workspace.

Standard voice processes audio and reads the guide on this Mac. Enhanced voice uses ElevenLabs and credits. Spoken guidance includes validated settings such as the version and duration. AxisZero handles recognized pack commands locally and keeps the file out of chat. Use **End conversation** or Command-period to stop listening, or **End guide** to silence the final confirmation. The on-screen controls still work if audio fails.

## Import a downloaded pack

Use **Import file…** (Command-O) or drop a local JSON file onto Agent HR. For voice assistance, say “Import a pack” in a conversation, select the file and choose **Open and listen**. Imported packs use the same review, sample and approval steps.

## Pack compatibility

**Focus Blocks** accepts a local UTF-8 JSON file of at most 4,096 bytes. The example defines the complete set of fields. Only format 1, app `0.3`, ID `focus-blocks`, role `Daily Planner` and action `schedule` are supported. Choose an integer version from 1 to 999 and a duration of 15–90 minutes in five-minute steps. The sample must match `expectedStart` in minutes after midnight. Unknown fields, scripts and unsupported actions cannot be installed. Changing settings requires a higher version or removing the current pack first.

The `app` value is part of the Focus Blocks file format. Keep it at `0.3` when using this example with AxisZero OS 0.4.

## What ships with the app

Focus Blocks is the only bundled pack. The [sales pack reader](../Sources/Core/SalesPack.swift) and [synthetic tests](../Tests/SalesChecks.swift) show how the app validates a different kind of pack. The test data is a development example. No commercial pack is included.

[All guides](README.md) · [Project home](../README.md)
