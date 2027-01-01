struct Schedule: Equatable {
    var start: Int
    var deadline: Int
    var busy: [Range<Int>]
    var duration: Int
}

enum Sample {
    static let quote = "Revise the studio quote"
    static let meeting = "Design review"
    static let schedule = Schedule(start: 570, deadline: 720, busy: [840..<900], duration: 30)
    static let request = "Plan my morning"
}

func clock(_ minutes: Int) -> String {
    let hour = minutes / 60 % 12
    let minute = minutes % 60
    return "\(hour == 0 ? 12 : hour):\(minute < 10 ? "0" : "")\(minute) \(minutes < 720 ? "AM" : "PM")"
}
