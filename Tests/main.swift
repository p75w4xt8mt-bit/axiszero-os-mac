import Foundation

let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
defer { try? FileManager.default.removeItem(at: directory) }
let file = WorkspaceFile(url: directory.appending(path: "workspace.json"))
let initial = try file.load()
assert(initial == Workspace())
var saved = initial
saved.names = Names(workspace: "Studio", assistant: "Lyra")
try file.save(saved, replacing: initial)
let original = try Data(contentsOf: file.url)
do {
    try file.save(initial, replacing: initial)
    fatalError("Overwrote a newer workspace")
} catch CocoaError.fileWriteFileExists {}
try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: directory.path)
do {
    try file.save(initial, replacing: saved)
    fatalError("Unexpected write in a read-only directory")
} catch CocoaError.fileWriteNoPermission {}
try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
let restored = try file.load()
assert(restored == saved)
let bytes = try Data(contentsOf: file.url)
assert(original == bytes)
for bad in [Data("bad".utf8), try JSONEncoder().encode(Workspace(version: 2))] {
    try bad.write(to: file.url)
    do {
        _ = try file.load()
        fatalError("Accepted unreadable data")
    } catch {}
    let unchanged = try Data(contentsOf: file.url)
    assert(unchanged == bad)
}
assert(clock(Sample.schedule.deadline) == "12:00 PM")
assert(clock(Sample.schedule.busy[0].lowerBound) == "2:00 PM")
print("Workspace, failed write, recovery and sample checks passed")
try checkHiring()
try checkSpecialistDrafts()
try checkSpecialists()
try checkFocusPack()
try checkPackLifecycle()
try checkPersonal()
try checkPersonalWorkspace()
try checkDailyRoutines()
try checkRoutinePrompts()
try checkLeadCSV()
try checkSalesPack()
checkCalendarAvailability()
try checkCalendarBlock()
try checkDailyVoice()
checkSetup()
checkPreferences()

try checkChatGPTPlan()
try checkProvider()
checkVoice()
try checkNativeVoice()
try checkBrain()
try checkCapture()
