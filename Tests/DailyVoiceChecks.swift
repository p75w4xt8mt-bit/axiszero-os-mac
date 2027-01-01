import Foundation

func checkDailyVoice() throws {
    for phrase in ["Brief me on my day.", "Morning briefing", "  MORNING, BRIEFING! ", "Please brief me on my day.",
                   "Give me my morning briefing, please.", "Brief me on today?", "Find time for the first task."] {
        precondition(DailyRoutine(request: phrase) == .morning, "Missed: \(phrase)")
    }
    for phrase in ["Review my day", "Evening review.", "Please, review today", "Start my evening review please",
                   "Review my day and leave the evening review open.", "Review my day, and leave it open."] {
        precondition(DailyRoutine(request: phrase) == .evening, "Missed: \(phrase)")
    }
    for phrase in ["", "please", "Don't brief me on my day", "Brief me on my day and delete the quote",
                   "Review my day. Complete everything.", "Morning briefing, then evening review",
                   "Cancel the evening review", "Yesterday I said review my day", "Review my day + approve",
                   "Change my morning briefing", "Review my daypack", "Review my day and leave it open and mark all done"] {
        precondition(DailyRoutine(request: phrase) == nil, "Accepted: \(phrase)")
    }

    let calendar = Calendar(identifier: .gregorian)
    let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 28, hour: 13))!
    let today = TaskDay(now)
    let later = TaskDay(calendar.date(byAdding: .day, value: 7, to: now)!)
    let day = PersonalDay(tasks: [
        DayTask(title: "SENTINEL-overdue", planned: today, due: today, dueMinute: 720),
        DayTask(title: "SENTINEL-open", planned: today),
        DayTask(title: "SENTINEL-later", planned: later),
        DayTask(title: "SENTINEL-done", planned: today, completedAt: now),
    ], memory: AssistantMemory(priorities: "SENTINEL-priority", notes: "SENTINEL-note"))
    let morning = DailyRoutine.morning.summary(day: day, at: now)
    let evening = DailyRoutine.evening.summary(day: day, at: now)
    precondition(morning == "You have 2 open tasks, 1 overdue. Details are on your screen.")
    precondition(evening == "You have 1 completed task today, 2 open tasks, 1 overdue. "
                 + "Nothing changes until you confirm on screen.")
    precondition(DailyRoutine.morning.summary(day: PersonalDay(), at: now)
                 == "You have 0 open tasks, 0 overdue. Details are on your screen.")

    // The speech request carries the previewed text and nothing else from the day.
    for summary in [morning, evening] {
        let request = try VoiceAPI.speechRequest(summary, key: "fake-key")
        let body = try JSONDecoder().decode([String: String].self, from: request.httpBody!)
        precondition(body == ["text": summary, "model_id": "eleven_flash_v2_5"])
        precondition(!String(decoding: request.httpBody!, as: UTF8.self).contains("SENTINEL"))
        precondition(!request.url!.absoluteString.contains("SENTINEL"))
    }
    print("Daily voice routing, counts-only summaries and synthetic speech payload checks passed")
}
