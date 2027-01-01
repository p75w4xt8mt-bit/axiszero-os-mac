enum Specialist: String, CaseIterable, Identifiable, Codable, Sendable {
    case planner, email, research, notes

    var id: String { rawValue }

    var title: String {
        switch self {
        case .planner: "Daily Planner"
        case .email: "Email Assistant"
        case .research: "Research Assistant"
        case .notes: "Meeting Notes Assistant"
        }
    }

    var purpose: String {
        switch self {
        case .planner: "Find focus time and plan your day."
        case .email: "Summarize a message and draft a reply for you to copy."
        case .research: "Compare two supplied sources with supporting passages."
        case .notes: "Review action items and add selected tasks to Today."
        }
    }
}

enum HireStatus {
    case available, active, paused
}

struct SpecialistHire: Codable, Equatable {
    let role: Specialist
    var paused: Bool
    var version = 1
}

extension Workspace {
    func status(of role: Specialist) -> HireStatus {
        if role == .planner {
            guard plannerVersion == 1 else { return .available }
            return plannerPaused == true ? .paused : .active
        }
        guard let hire = specialistHires?.first(where: { $0.role == role }) else { return .available }
        return hire.paused ? .paused : .active
    }

    func changing(_ role: Specialist, to status: HireStatus) -> Workspace? {
        let current = self.status(of: role)
        guard status != current else { return nil }
        var next = self
        if role == .planner {
            guard current != .available else { return nil }
            if status == .available { return HiringDecision.undo.applying(to: self) }
            next.plannerPaused = status == .paused ? true : nil
            return next
        }

        var hires = specialistHires ?? []
        if let index = hires.firstIndex(where: { $0.role == role }) {
            if status == .available {
                hires.remove(at: index)
            } else {
                hires[index].paused = status == .paused
            }
        } else {
            guard status == .active else { return nil }
            hires.append(SpecialistHire(role: role, paused: false))
        }
        next.specialistHires = hires.isEmpty ? nil : hires
        return next
    }
}
