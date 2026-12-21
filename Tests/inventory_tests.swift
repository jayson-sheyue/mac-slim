import Foundation

@MainActor
func runInventoryTests(_ check: (Bool, String) -> Void) async throws {
    let fm = FileManager.default
    let base = URL(fileURLWithPath: FileSafety.canonicalPath(fm.temporaryDirectory.appendingPathComponent("macslim-inventory-" + UUID().uuidString).path))
    defer { try? fm.removeItem(at: base) }
    let home = base.path + "/Home", apps = base.path + "/Apps", trash = base.path + "/Trash"
    func dir(_ p: String) throws { try fm.createDirectory(atPath: p, withIntermediateDirectories: true) }
    func file(_ p: String, count: Int = 1024 * 1024) throws { try dir(URL(fileURLWithPath: p).deletingLastPathComponent().path); try Data(repeating: 65, count: count).write(to: URL(fileURLWithPath: p)) }
    func makeApp(_ name: String, id: String) throws -> String {
        let path = apps + "/" + name + ".app"
        try file(path + "/Contents/MacOS/fixture", count: 2 * 1024 * 1024)
        try file(path + "/Contents/_CodeSignature/CodeResources", count: 128)
        let plist = ["CFBundleIdentifier": id, "CFBundleName": name]
        try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0).write(to: URL(fileURLWithPath: path + "/Contents/Info.plist"))
        return path
    }
    try dir(home); try dir(apps); try dir(trash)
    let document = home + "/Documents/Important.txt"
    let tmp = home + "/Downloads/export_TMP.mov"
    let folder = home + "/Archive Project"
    let nested = folder + "/media/large.mp4"
    let hidden = home + "/.private/secret.bin"
    let appData = home + "/Library/Application Support/Quiet/accounts.db"
    try file(document); try file(tmp, count: 2 * 1024 * 1024); try file(nested, count: 3 * 1024 * 1024)
    try file(folder + "/.hidden-note", count: 500)
    try file(hidden); try file(appData)
    try file(home + "/Dropbox/cloud-only.bin")
    try file(home + "/Pictures/Family.photoslibrary/private.bin")
    let outside = base.path + "/Outside"
    try file(outside + "/keep.bin")
    try fm.createSymbolicLink(atPath: home + "/Documents/linked", withDestinationPath: outside)
    let quiet = try makeApp("Quiet", id: "io.example.Quiet")
    let busy = try makeApp("Busy", id: "io.example.Busy")
    let apple = try makeApp("System Like", id: "com.apple.Protected")
    let macslim = try makeApp("MacSlim", id: "com.macslim.cleaner")
    let signature = try Data(contentsOf: URL(fileURLWithPath: quiet + "/Contents/_CodeSignature/CodeResources"))
    let env = ScanEnvironment(homeDirectory: home, applicationDirectories: [apps])
    let box = QuitActivityBox()
    box.write(ActivitySnapshot(executables: [busy + "/Contents/Helpers/worker"]))
    let scanner = InventoryScanner(environment: env, activity: { box.read() })
    var report = await scanner.scan(minimumBytes: 1)
    func row(_ path: String) throws -> InventoryItem {
        guard let item = report.items.first(where: { $0.path == path }) else { throw SafetyError.refused("Missing inventory fixture: " + path) }
        return item
    }
    check(report.items.contains { $0.path == document && $0.kind == .file } && report.items.contains { $0.path == folder && $0.kind == .directory }, "Inventory discovers documents and user-created folders")
    check(!report.items.contains { $0.path.hasPrefix(home + "/Library/") || $0.path.hasPrefix(home + "/.private/") || $0.path.contains("/linked/") }, "Inventory skips Library, hidden home roots and symlink targets")
    check(!report.items.contains { $0.path.hasPrefix(quiet + "/") || $0.path.hasPrefix(home + "/Pictures/Family.photoslibrary/") }, "Application bundles and libraries are not split into removable internals")
    check(try row(tmp).temporaryHint && !row(document).temporaryHint, "TMP is an informational name hint, independent of removal eligibility")
    check(try row(home + "/Documents").restriction == .protected && row(home + "/Pictures/Family.photoslibrary").restriction == .unsupported, "Standard user roots and special libraries remain inspection-only")
    check(try row(busy).restriction == .running && row(apple).restriction == .protected && row(macslim).restriction == .protected, "Running helpers, Apple apps and MacSlim itself are protected")
    for kind in InventoryKind.allCases {
        let values = report.items.filter { $0.kind == kind }.map(\.sizeBytes)
        check(values == values.sorted(by: >), "Inventory category \(kind.rawValue) is sorted by local allocated size")
    }
    let parent = try row(folder), child = try row(nested)
    check(InventoryPolicy.nonOverlapping([child, parent, parent]).map(\.path) == [folder], "Parent-child and duplicate selections are normalized without double processing")
    let scoped = await scanner.scan(personalRoot: folder, minimumBytes: 1)
    check(scoped.items.contains { $0.path == folder } && !scoped.items.contains { $0.path == document }, "Selected-folder scans keep application rankings but limit personal scope")
    let limited = await scanner.scan(minimumBytes: 1, maxNodes: 2)
    check(limited.noticeCount > 0 && !limited.items.contains { $0.kind == .directory && $0.restriction == nil }, "Traversal budgets surface partial results and never authorize partial folders")
    let invalidScope = await scanner.scan(personalRoot: outside, minimumBytes: 1)
    check(invalidScope.noticeCount > 0 && !invalidScope.items.contains { $0.path.hasPrefix(outside) }, "Personal scope cannot silently expand outside the user's home")

    let recovery = try RecoveryStore(directory: base.appendingPathComponent("State"))
    let engine = InventoryTrashEngine(environment: env, recovery: recovery, activity: { box.read() }, testTrashDirectory: trash, usageCheck: { _ in })
    let cleaner = CleanerEngine(environment: env, recovery: recovery, activity: { box.read() }, testTrashDirectory: trash)
    let personalPlan = InventoryTrashPlan(items: [try row(tmp)], applicationPath: nil)
    let moved = await engine.trash(personalPlan) { _, _, _ in }
    check(moved.results.first?.success == true && !fm.fileExists(atPath: tmp), "An explicitly confirmed TMP personal file moves to isolated Trash")
    if let entry = await recovery.all().first(where: { $0.originalPath == tmp }) {
        _ = try await cleaner.restore(entry)
        check(fm.fileExists(atPath: tmp), "Inventory files restore through the shared recovery history")
    } else { check(false, "Inventory file has recovery entry") }
    let parentResult = await engine.trash(InventoryTrashPlan(items: [child, parent], applicationPath: nil)) { _, _, _ in }
    check(parentResult.results.count == 1 && parentResult.results.first?.success == true && fm.fileExists(atPath: outside + "/keep.bin"), "Overlapping directories move once without following unrelated symbolic links")
    if let entry = await recovery.all().first(where: { $0.originalPath == folder }) {
        _ = try await cleaner.restore(entry)
        check(fm.fileExists(atPath: nested) && fm.fileExists(atPath: folder + "/.hidden-note"), "Directory restoration preserves hidden user files and nested content")
    } else { check(false, "Directory has recovery entry") }
    let quietRow = try row(quiet)
    let unconfirmedApp = await engine.trash(InventoryTrashPlan(items: [quietRow], applicationPath: nil)) { _, _, _ in }
    check(unconfirmedApp.results.first?.success == false && fm.fileExists(atPath: quiet), "Application removal is rejected without separate app confirmation")
    let mixed = await engine.trash(InventoryTrashPlan(items: [quietRow, try row(document)], applicationPath: quiet)) { _, _, _ in }
    check(mixed.results.allSatisfy { !$0.success } && fm.fileExists(atPath: document), "App confirmation cannot include a hidden personal-file batch")
    let removedApp = await engine.trash(InventoryTrashPlan(items: [quietRow], applicationPath: quiet)) { _, _, _ in }
    check(removedApp.results.first?.success == true && fm.fileExists(atPath: appData), "Separate app removal preserves Application Support data")
    if let entry = await recovery.all().first(where: { $0.originalPath == quiet }) {
        _ = try await cleaner.restore(entry)
        let restoredSignature = try Data(contentsOf: URL(fileURLWithPath: quiet + "/Contents/_CodeSignature/CodeResources"))
        check(restoredSignature == signature, "Application bundle and signature bytes survive Trash and restore unchanged")
    } else { check(false, "Application has recovery entry") }
    let changed = try row(document)
    try Data("changed".utf8).write(to: URL(fileURLWithPath: document))
    let changedResult = await engine.trash(InventoryTrashPlan(items: [changed], applicationPath: nil)) { _, _, _ in }
    check(changedResult.results.first?.success == false && fm.fileExists(atPath: document), "Content metadata changes after inventory prevent removal")
    report = await scanner.scan(minimumBytes: 1)
    let fresh = try row(tmp)
    let heldEngine = InventoryTrashEngine(environment: env, recovery: recovery, activity: { box.read() }, testTrashDirectory: trash,
        usageCheck: { _ in throw SafetyError.refused("Fixture open file") })
    let heldResult = await heldEngine.trash(InventoryTrashPlan(items: [fresh], applicationPath: nil)) { _, _, _ in }
    check(heldResult.results.first?.success == false && fm.fileExists(atPath: tmp), "Open or unverifiable personal-file handles block Trash operations")
    box.write(ActivitySnapshot(reliable: false))
    let uncertain = await engine.trash(InventoryTrashPlan(items: [fresh], applicationPath: nil)) { _, _, _ in }
    check(uncertain.results.first?.success == false && fm.fileExists(atPath: tmp), "Unknown process activity fails closed for manual inventory removal")
    box.write(ActivitySnapshot())
    box.write(ActivitySnapshot(executables: [quiet + "/Contents/Helpers/new-worker"]))
    let newlyBusy = await engine.trash(InventoryTrashPlan(items: [try row(quiet)], applicationPath: quiet)) { _, _, _ in }
    check(newlyBusy.results.first?.success == false && fm.fileExists(atPath: quiet), "App helper started after scanning still blocks separately confirmed app removal")
    box.write(ActivitySnapshot())
    let canceledWorker = Task { await engine.trash(InventoryTrashPlan(items: [fresh], applicationPath: nil)) { _, _, _ in } }
    canceledWorker.cancel()
    let canceledReport = await canceledWorker.value
    check(canceledReport.canceled && fm.fileExists(atPath: tmp), "Canceled inventory removal never starts the next file operation")
    let failedState = base.appendingPathComponent("BlockedState")
    let failedRecovery = try RecoveryStore(directory: failedState)
    try dir(failedState.appendingPathComponent("recovery-v1.json").path)
    let failedEngine = InventoryTrashEngine(environment: env, recovery: failedRecovery, activity: { box.read() }, testTrashDirectory: trash, usageCheck: { _ in })
    let failedJournal = await failedEngine.trash(InventoryTrashPlan(items: [fresh], applicationPath: nil)) { _, _, _ in }
    check(failedJournal.results.first?.success == false && fm.fileExists(atPath: tmp), "Recovery intent must persist before any personal file is moved")
    let store = AppStore(environment: env, storageDirectoryURL: base.appendingPathComponent("StoreState"), activity: { box.read() }, testTrashDirectory: trash)
    store.startInventoryScan(minimumBytes: 1)
    let deadline = ContinuousClock().now + .seconds(10)
    while store.isBusy && ContinuousClock().now < deadline { try? await Task.sleep(for: .milliseconds(10)) }
    check(!store.isBusy && !store.inventoryItems.isEmpty && store.inventorySelection.isEmpty, "A completed space scan never automatically selects personal files or apps")
    if let selected = store.inventoryItems.first(where: { $0.path == tmp }) {
        store.setInventorySelected(selected, true)
        store.prepareInventoryTrash()
        check(store.isBusy && store.inventoryPlan?.items.map(\.path) == [tmp], "Personal-file confirmation freezes the exact manually selected paths")
        store.startScan(); store.startInventoryScan(); store.startCleanSelected()
        check(!store.isScanning && !store.isInventoryScanning && !store.isCleaning, "Inventory confirmation blocks conflicting cache and inventory operations")
        store.cancelInventoryTrash(); store.confirmInventoryTrash()
        check(!store.isBusy && fm.fileExists(atPath: tmp), "Canceling a personal-file confirmation leaves files untouched")
    } else { check(false, "Store exposes selectable personal-file fixture") }
    if let app = store.inventoryItems.first(where: { $0.path == quiet }) {
        store.setInventorySelected(app, true)
        check(!store.inventorySelection.contains(quiet), "Applications cannot enter a personal-file checkbox selection")
        store.prepareInventoryTrash(application: app)
        check(store.inventoryPlan?.applicationPath == quiet && store.inventoryPlan?.items.count == 1, "App removal creates an independent single-application confirmation")
        store.cancelInventoryTrash()
    }
    store.setInventoryRoot(home + "/Library")
    check(store.inventoryRoot == nil, "Folder chooser cannot authorize Library as personal-file cleanup")
    store.showInventory = true
    store.startScan()
    check(store.isInventoryScanning && !store.isScanning, "Global scan shortcut targets Space Review while its sheet is open")
    store.stop()
    let stopDeadline = ContinuousClock().now + .seconds(10)
    while store.isBusy && ContinuousClock().now < stopDeadline { try? await Task.sleep(for: .milliseconds(10)) }
    check(!store.isBusy && store.inventoryReport.canceled && store.inventorySelection.isEmpty, "Stopping an inventory scan waits for cancellation and leaves all partial results unselected")
    let encoded = try JSONEncoder().encode(await recovery.all())
    check((try JSONDecoder().decode([RecoveryEntry].self, from: encoded)).contains { $0.inventoryKind != nil }, "Inventory recovery scopes persist through JSON encoding")
}
