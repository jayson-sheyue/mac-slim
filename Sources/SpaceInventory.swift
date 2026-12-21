import Foundation
import CryptoKit

public enum InventoryKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case file, directory, application
    public var id: String { rawValue }
    public func title(_ lang: AppLanguage) -> String {
        switch self {
        case .file: return L10n.tr(en: "Large Files", ja: "大きなファイル", zh: "大文件", language: lang)
        case .directory: return L10n.tr(en: "Large Folders", ja: "大きなフォルダ", zh: "大目录", language: lang)
        case .application: return L10n.tr(en: "Applications", ja: "アプリ", zh: "应用排行", language: lang)
        }
    }
}

public enum InventoryRestriction: String, Sendable {
    case running, cloud, protected, incomplete, unsupported
    public func title(_ lang: AppLanguage) -> String {
        switch self {
        case .running: return L10n.tr(en: "App or helper running — quit and rescan", ja: "アプリ・ヘルパーが実行中：終了後に再スキャン", zh: "应用或辅助进程运行中，请退出后重扫", language: lang)
        case .cloud: return L10n.tr(en: "Cloud-managed content — manage local copies in its own app", ja: "クラウド管理対象：元のアプリでローカルコピーを管理", zh: "云盘管理内容，请通过云盘自身管理本地副本", language: lang)
        case .protected: return L10n.tr(en: "Protected location or application — inspect only", ja: "保護対象の場所・アプリ：確認専用", zh: "受保护的位置或应用，仅供查看", language: lang)
        case .incomplete: return L10n.tr(en: "Inspection incomplete or content changed — inspect only", ja: "未完了・内容変更：確認専用", zh: "盘点不完整或内容变化，仅供查看", language: lang)
        case .unsupported: return L10n.tr(en: "Package or unsupported item — manage in its own app", ja: "パッケージ等：元のアプリで管理", zh: "资料库或特殊文件包，请使用所属应用管理", language: lang)
        }
    }
}

public struct InventoryItem: Identifiable, Sendable {
    public var id: String { path }
    public let path: String
    public let root: String
    public let kind: InventoryKind
    public let stamp: TreeStamp
    public let bundleID: String?
    public let restriction: InventoryRestriction?
    public var applicationName: String? = nil
    /// The filesystem name stays separate from presentation and is used for all file operations.
    public var name: String { URL(fileURLWithPath: path).lastPathComponent }
    public var displayName: String { kind == .application ? (applicationName ?? name) : name }
    public var displayTitle: String { displayName == name ? name : "\(displayName) (\(name))" }
    public var sizeBytes: Int64 { stamp.allocatedBytes }
    public var temporaryHint: Bool {
        let tokens = name.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
        return tokens.contains { ["tmp", "temp", "temporary"].contains($0) }
    }
}

public enum ApplicationDisplayName {
    public static func resolve(at path: String) -> String {
        let bundle = Bundle(url: URL(fileURLWithPath: path))
        let localized = bundle?.localizedInfoDictionary
        // Localized bundle names can be the familiar product name even when a raw
        // CFBundleDisplayName exists (for example an internal executable name).
        for value in [localized?["CFBundleDisplayName"], localized?["CFBundleName"],
                      bundle?.object(forInfoDictionaryKey: "CFBundleDisplayName"),
                      bundle?.object(forInfoDictionaryKey: "CFBundleName")] {
            if let value = value as? String {
                let name = value.trimmingCharacters(in: .whitespacesAndNewlines)
                if !name.isEmpty { return name }
            }
        }
        let finderName = FileManager.default.displayName(atPath: path).trimmingCharacters(in: .whitespacesAndNewlines)
        return finderName.isEmpty ? URL(fileURLWithPath: path).lastPathComponent : finderName
    }
}

public struct InventoryReport: Sendable {
    public var items: [InventoryItem] = []
    public var notices: [String] = []
    public var noticeCount = 0
    public var canceled = false
    public var limited = false
}

public struct InventoryTrashPlan: Identifiable, Sendable {
    public let id = UUID()
    public let items: [InventoryItem]
    /// App removal is always a separate single-app confirmation, never part of a personal-file batch.
    public let applicationPath: String?
}

public struct InventoryPreview: Identifiable {
    public var id: String { path }
    public let path: String
    public var displayTitle: String? = nil
}

public enum InventoryPolicy {
    private static let reserved: Set<String> = ["library", "applications", ".trash", ".ssh", ".aws", ".config", ".codex"]
    private static let userRoots: Set<String> = ["Desktop", "Documents", "Downloads", "Movies", "Music", "Pictures", "Public"]
    public static func cloudName(_ name: String) -> Bool {
        let s = name.lowercased()
        return s == "dropbox" || s == "google drive" || s == "icloud drive" || s == "onedrive" || s.hasPrefix("onedrive - ") || s.hasSuffix(".icloud")
    }
    public static func personalScope(_ path: String, environment: ScanEnvironment, allowHome: Bool = false) -> Bool {
        let home = environment.homeDirectory
        if path == home { return allowHome }
        guard FileSafety.isBelow(path, home) else { return false }
        let parts = String(path.dropFirst(home.count + 1)).components(separatedBy: "/")
        guard let first = parts.first, !first.hasPrefix("."), !reserved.contains(first.lowercased()), !parts.contains(where: cloudName),
              !parts.contains(where: { $0.lowercased().hasSuffix(".app") }) else { return false }
        return true
    }
    public static func protectedUserRoot(_ path: String, environment: ScanEnvironment) -> Bool {
        path == environment.homeDirectory || userRoots.contains { path == environment.homeDirectory + "/" + $0 }
    }
    public static func nonOverlapping(_ items: [InventoryItem]) -> [InventoryItem] {
        let ordered = items.sorted { $0.path.count == $1.path.count ? $0.path < $1.path : $0.path.count < $1.path.count }
        return ordered.reduce(into: [InventoryItem]()) { result, item in
            if !result.contains(where: { $0.path == item.path || FileSafety.isBelow(item.path, $0.path) }) { result.append(item) }
        }
    }
    public static func validate(_ item: InventoryItem, environment: ScanEnvironment, readingBundleAt: String? = nil) throws {
        if item.kind == .application {
            guard environment.applicationDirectories.contains(item.root), item.path.lowercased().hasSuffix(".app"),
                  !item.path.components(separatedBy: "/").dropLast().contains(where: { $0.lowercased().hasSuffix(".app") }),
                  let id = item.bundleID, !id.isEmpty, !id.hasPrefix("com.apple."), id != "com.macslim.cleaner",
                  id != Bundle.main.bundleIdentifier else { throw SafetyError.refused(InventoryRestriction.protected.title(L10n.current)) }
            let info = NSDictionary(contentsOfFile: (readingBundleAt ?? item.path) + "/Contents/Info.plist")
            guard info?["CFBundleIdentifier"] as? String == id else { throw SafetyError.refused(InventoryRestriction.incomplete.title(L10n.current)) }
        } else {
            guard item.root == environment.homeDirectory, personalScope(item.path, environment: environment),
                  !protectedUserRoot(item.path, environment: environment) else { throw SafetyError.refused(InventoryRestriction.protected.title(L10n.current)) }
        }
        try FileSafety.validate(item.path, roots: [item.root])
    }
}

/// A metadata-only walk: no content reads, no symlink traversal, no cloud downloads.
/// Every ancestor includes child fingerprints; partial trees can never be trashed.
public struct InventoryTree {
    public struct Node {
        public let stamp: TreeStamp
        public let complete: Bool
        public let cloud: Bool
        public let directory: Bool
        public let package: Bool
    }
    private var visited = 0
    private let maxNodes: Int
    private let deadline: Date
    public init(maxNodes: Int = 250_000, seconds: TimeInterval = 120) {
        self.maxNodes = maxNodes; deadline = Date().addingTimeInterval(seconds)
    }
    public mutating func inspect(_ path: String, excluding: Set<String> = [], emit: Bool = true,
                                 onNode: (String, Node) -> Void = { _, _ in }) throws -> Node {
        try walk(path, device: FileSafety.stamp(path).device, depth: 0, excluding: excluding, emit: emit, onNode: onNode)
    }
    private mutating func walk(_ path: String, device: UInt64, depth: Int, excluding: Set<String>, emit: Bool,
                               onNode: (String, Node) -> Void) throws -> Node {
        try Task.checkCancellation()
        guard visited < maxNodes, depth < 96, Date() < deadline else { throw SafetyError.refused(InventoryRestriction.incomplete.title(L10n.current)) }
        visited += 1
        let fm = FileManager.default
        let before = try FileSafety.stamp(path)
        guard before.device == device else { throw SafetyError.refused(InventoryRestriction.incomplete.title(L10n.current)) }
        let attrs = try fm.attributesOfItem(atPath: path)
        let type = attrs[.type] as? FileAttributeType
        let directory = type == .typeDirectory
        let link = type == .typeSymbolicLink
        let url = URL(fileURLWithPath: path)
        let values = link ? nil : try url.resourceValues(forKeys: [.fileAllocatedSizeKey, .isUbiquitousItemKey, .isPackageKey])
        var cloud = InventoryPolicy.cloudName(url.lastPathComponent) || values?.isUbiquitousItem == true
        let package = values?.isPackage == true || ["app", "photoslibrary", "photolibrary", "musiclibrary", "fcpbundle", "imovielibrary"].contains(url.pathExtension.lowercased())
        var complete = !cloud
        var bytes: Int64 = type == .typeRegular ? Int64(values?.fileAllocatedSize ?? 0) : 0
        var newest = before.modified
        var digest = SHA256()
        digest.update(data: Data("\(before.device)|\(before.inode)|\(before.modified.timeIntervalSince1970)|\(before.size)|\(type?.rawValue ?? "")".utf8))
        if link {
            digest.update(data: Data(try fm.destinationOfSymbolicLink(atPath: path).utf8))
        } else if directory && !cloud {
            do {
                for name in try fm.contentsOfDirectory(atPath: path).sorted() {
                    if depth == 0 && excluding.contains(name) { continue }
                    try Task.checkCancellation()
                    do {
                        let child = try walk(path + "/" + name, device: device, depth: depth + 1, excluding: [],
                            emit: emit && !package && !name.hasPrefix("."), onNode: onNode)
                        bytes += child.stamp.allocatedBytes
                        newest = max(newest, child.stamp.newestModification)
                        cloud = cloud || child.cloud
                        complete = complete && child.complete
                        digest.update(data: Data("\(name.utf8.count):\(name)|\(child.stamp.fingerprint)".utf8))
                    } catch is CancellationError { throw CancellationError() }
                    catch { complete = false; digest.update(data: Data("unreadable:\(name)".utf8)) }
                }
            } catch is CancellationError { throw CancellationError() }
            catch { complete = false }
        }
        if try FileSafety.stamp(path) != before { complete = false }
        let stamp = TreeStamp(root: before, fingerprint: digest.finalize().map { String(format: "%02x", $0) }.joined(),
                              contentFingerprint: nil, allocatedBytes: bytes, newestModification: newest)
        let node = Node(stamp: stamp, complete: complete, cloud: cloud, directory: directory, package: package)
        if emit && !link && (directory || type == .typeRegular) { onNode(path, node) }
        return node
    }
}

public struct InventoryScanner: Sendable {
    public let environment: ScanEnvironment
    private let activity: @Sendable () -> ActivitySnapshot
    public init(environment: ScanEnvironment, activity: @escaping @Sendable () -> ActivitySnapshot = { .current() }) {
        self.environment = environment; self.activity = activity
    }
    public func scan(personalRoot: String? = nil, minimumBytes: Int64 = 100 * 1024 * 1024, maxNodes: Int = 250_000) async -> InventoryReport {
        var report = InventoryReport()
        let fm = FileManager.default
        let running = activity()
        let home = environment.homeDirectory
        let scope = personalRoot ?? home
        func notice(_ message: String) {
            report.noticeCount += 1
            if report.notices.count < 100 { report.notices.append(message) }
        }
        func add(_ item: InventoryItem) {
            report.items.append(item)
            if report.items.count > 1800 {
                report.limited = true
                report.items = InventoryKind.allCases.flatMap { kind in report.items.filter { $0.kind == kind }.sorted { $0.sizeBytes > $1.sizeBytes }.prefix(500) }
            }
        }
        do {
            guard InventoryPolicy.personalScope(scope, environment: environment, allowHome: true), FileSafety.canonicalPath(scope) == scope else {
                throw SafetyError.refused(InventoryRestriction.protected.title(L10n.current))
            }
            if scope != home { try FileSafety.validate(scope, roots: [home]) }
            let exclusions = scope == home ? Set(((try? fm.contentsOfDirectory(atPath: home)) ?? []).filter {
                $0.hasPrefix(".") || ["Library", "Applications"].contains($0)
            }) : []
            var tree = InventoryTree(maxNodes: maxNodes)
            let rootNode = try tree.inspect(scope, excluding: exclusions) { path, node in
                if path != home && node.cloud { notice(InventoryRestriction.cloud.title(L10n.current) + " · " + path) }
                guard path != home, node.stamp.allocatedBytes >= minimumBytes else { return }
                let blocked: InventoryRestriction? = node.cloud ? .cloud : !node.complete ? .incomplete :
                    InventoryPolicy.protectedUserRoot(path, environment: environment) ? .protected : node.package ? .unsupported : !running.reliable ? .incomplete : nil
                add(InventoryItem(path: path, root: home, kind: node.directory ? .directory : .file, stamp: node.stamp, bundleID: nil, restriction: blocked))
            }
            if !rootNode.complete { notice(InventoryRestriction.incomplete.title(L10n.current)) }
        } catch is CancellationError { report.canceled = true }
        catch { notice(error.localizedDescription) }
        if !report.canceled {
            for root in environment.applicationDirectories where fm.fileExists(atPath: root) {
                var tree = InventoryTree(maxNodes: maxNodes)
                func scanApps(_ parent: String, depth: Int) throws {
                    try Task.checkCancellation()
                    guard depth < 4 else { return }
                    for name in try fm.contentsOfDirectory(atPath: parent).sorted() where !name.hasPrefix(".") {
                        try Task.checkCancellation()
                        let path = parent + "/" + name
                        do {
                            try FileSafety.validate(path, roots: [root])
                            let attrs = try fm.attributesOfItem(atPath: path)
                            guard attrs[.type] as? FileAttributeType == .typeDirectory else { continue }
                            if name.lowercased().hasSuffix(".app") {
                                let node = try tree.inspect(path)
                                guard node.stamp.allocatedBytes >= minimumBytes else { continue }
                                let id = NSDictionary(contentsOfFile: path + "/Contents/Info.plist")?["CFBundleIdentifier"] as? String
                                let blocked: InventoryRestriction? = !node.complete ? .incomplete : node.cloud ? .cloud :
                                    (id == nil || id?.isEmpty == true || id?.hasPrefix("com.apple.") == true || id == Bundle.main.bundleIdentifier || id == "com.macslim.cleaner") ? .protected :
                                    running.isBusy(path: path, bundleIDs: id.map { [$0] } ?? [], appPaths: [path]) ? .running : nil
                                add(InventoryItem(path: path, root: root, kind: .application, stamp: node.stamp, bundleID: id, restriction: blocked,
                                                  applicationName: ApplicationDisplayName.resolve(at: path)))
                            } else { try scanApps(path, depth: depth + 1) }
                        } catch is CancellationError { throw CancellationError() }
                        catch { notice(error.localizedDescription + " · " + path) }
                    }
                }
                do { try scanApps(root, depth: 0) }
                catch is CancellationError { report.canceled = true; break }
                catch { notice(error.localizedDescription) }
            }
        }
        report.limited = report.limited || InventoryKind.allCases.contains { kind in report.items.filter { $0.kind == kind }.count > 500 }
        report.items = InventoryKind.allCases.flatMap { kind in
            report.items.filter { $0.kind == kind }.sorted { $0.sizeBytes == $1.sizeBytes ? $0.path < $1.path : $0.sizeBytes > $1.sizeBytes }.prefix(500)
        }
        return report
    }
}

public struct InventoryTrashEngine: Sendable {
    public let environment: ScanEnvironment
    public let recovery: RecoveryStore
    private let activity: @Sendable () -> ActivitySnapshot
    private let testTrashDirectory: String?
    private let usageCheck: @Sendable (String) throws -> Void
    public init(environment: ScanEnvironment, recovery: RecoveryStore,
                activity: @escaping @Sendable () -> ActivitySnapshot = { .current() }, testTrashDirectory: String? = nil,
                usageCheck: @escaping @Sendable (String) throws -> Void = InventoryTrashEngine.verifyNoOpenFiles) {
        self.environment = environment; self.recovery = recovery; self.activity = activity; self.testTrashDirectory = testTrashDirectory; self.usageCheck = usageCheck
    }
    public func trash(_ plan: InventoryTrashPlan, onProgress: @Sendable (Int, Int, String) async -> Void) async -> CleanReport {
        var report = CleanReport()
        let targets = InventoryPolicy.nonOverlapping(plan.items)
        guard plan.applicationPath == nil ? targets.allSatisfy({ $0.kind != .application }) :
            (targets.count == 1 && targets[0].kind == .application && targets[0].path == plan.applicationPath) else {
            report.results = targets.map { CleanedItemResult(title: $0.displayTitle, success: false, processedBytes: 0, message: InventoryRestriction.protected.title(L10n.current)) }
            return report
        }
        for item in targets {
            if Task.isCancelled { report.canceled = true; break }
            await onProgress(report.results.count, targets.count, item.displayTitle)
            let result = await trashItem(item, applicationPath: plan.applicationPath)
            report.results.append(result)
        }
        report.canceled = report.canceled || Task.isCancelled
        return report
    }
    private func trashItem(_ item: InventoryItem, applicationPath: String?) async -> CleanedItemResult {
        let fm = FileManager.default
        do {
            try Task.checkCancellation()
            guard item.restriction == nil,
                  (item.kind == .application ? applicationPath == item.path : applicationPath == nil) else {
                throw SafetyError.refused(InventoryRestriction.protected.title(L10n.current))
            }
            try InventoryPolicy.validate(item, environment: environment)
            let snapshot = activity()
            guard snapshot.reliable, !snapshot.isBusy(path: item.path, bundleIDs: item.bundleID.map { [$0] } ?? [], appPaths: item.kind == .application ? [item.path] : []) else {
                throw SafetyError.refused(InventoryRestriction.running.title(L10n.current))
            }
            // User-file handles are checked immediately before trashing. A failed lookup fails closed.
            try usageCheck(item.path)
            var tree = InventoryTree()
            let current = try tree.inspect(item.path)
            guard current.complete, !current.cloud, current.stamp == item.stamp,
                  current.directory == (item.kind != .file), (item.kind == .application || !current.package) else {
                throw SafetyError.refused(InventoryRestriction.incomplete.title(L10n.current))
            }
            try InventoryPolicy.validate(item, environment: environment)
            guard !activity().isBusy(path: item.path, bundleIDs: item.bundleID.map { [$0] } ?? [], appPaths: item.kind == .application ? [item.path] : []) else {
                throw SafetyError.refused(InventoryRestriction.running.title(L10n.current))
            }
            try Task.checkCancellation()
            let planned = testTrashDirectory.map { $0 + "/" + UUID().uuidString + "-" + item.name }
            var entry = RecoveryEntry(id: UUID(), originalPath: item.path, trashPath: planned, stamp: item.stamp.root,
                tree: item.stamp, ownerBundleIDs: item.bundleID.map { [$0] } ?? [], ownerAppPaths: item.kind == .application ? [item.path] : [], createdAt: Date(), state: .pending,
                inventoryKind: item.kind, inventoryRoot: item.root, applicationName: item.kind == .application ? item.displayName : nil)
            try await recovery.put(entry)
            do {
                try Task.checkCancellation()
                // A journal write is an actor suspension: repeat checks after it returns.
                try InventoryPolicy.validate(item, environment: environment)
                var finalTree = InventoryTree()
                let final = try finalTree.inspect(item.path)
                guard final.complete, !final.cloud, final.stamp == item.stamp,
                      !activity().isBusy(path: item.path, bundleIDs: entry.ownerBundleIDs, appPaths: entry.ownerAppPaths) else {
                    throw SafetyError.refused(InventoryRestriction.incomplete.title(L10n.current))
                }
                try usageCheck(item.path)
                try Task.checkCancellation()
                try InventoryPolicy.validate(item, environment: environment)
                guard try FileSafety.stamp(item.path) == item.stamp.root else { throw SafetyError.refused(InventoryRestriction.incomplete.title(L10n.current)) }
                if let planned { try fm.moveItem(atPath: item.path, toPath: planned) }
                else {
                    var result: NSURL?
                    try fm.trashItem(at: URL(fileURLWithPath: item.path), resultingItemURL: &result)
                    entry.trashPath = result?.path
                }
            } catch { try? await recovery.remove(entry.id); throw error }
            entry.state = .trashed
            do { try await recovery.put(entry) }
            catch { return CleanedItemResult(title: item.displayTitle, success: false, processedBytes: item.sizeBytes,
                message: L10n.tr(en: "Moved to Trash; recovery journal update failed. Check History before retrying.", ja: "ゴミ箱へ移動しましたが復元記録の更新に失敗しました。再試行前に履歴を確認してください。", zh: "已移至废纸篓，但恢复记录更新失败。重试前请检查清理记录。")) }
            return CleanedItemResult(title: item.displayTitle, success: true, processedBytes: item.sizeBytes,
                message: L10n.tr(en: "Moved to Trash. Space is reclaimed after emptying Trash.", ja: "ゴミ箱へ移動しました。空にすると空き容量を回収できます。", zh: "已移至废纸篓，清空废纸篓后才可能释放空间。"))
        } catch { return CleanedItemResult(title: item.displayTitle, success: false, processedBytes: 0, message: error.localizedDescription) }
    }
    public static func verifyNoOpenFiles(_ path: String) throws {
        // lsof output is consumed only as status, never retained or surfaced as private file paths.
        var directory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &directory) else { throw SafetyError.refused(InventoryRestriction.incomplete.title(L10n.current)) }
        let args = directory.boolValue ? ["-t", "+D", path] : ["-t", "--", path]
        let result = ProcessRunner.run("/usr/sbin/lsof", args, timeout: 10, includingErrors: true)
        guard result.status == 1 && result.output.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw SafetyError.refused(L10n.tr(en: "File may be open or its usage could not be verified. Close related work and rescan.", ja: "使用中、または使用状況を確認できません。関連作業を終了して再スキャンしてください。", zh: "文件可能正在使用，或无法确认占用。请关闭相关工作后重新扫描。"))
        }
    }
}

public enum InventoryStatus {
    case idle, scanning
    case scanned(count: Int, canceled: Bool, notices: Int, limited: Bool)
    case trashing(completed: Int, total: Int)
    case trashed(success: Int, failed: Int, canceled: Bool)
    case message(String)
    public func title(_ lang: AppLanguage) -> String {
        switch self {
        case .idle: return L10n.tr(en: "Scan to rank local space. Nothing is selected automatically.", ja: "スキャンしてローカル使用量を確認。自動選択はしません。", zh: "扫描后按本地占用排行，所有项目默认不选。", language: lang)
        case .scanning: return L10n.tr(en: "Reading file metadata… no file contents are downloaded. You can stop this scan.", ja: "メタデータを確認中…ファイル本体はダウンロードしません。停止できます。", zh: "正在读取文件元数据…不会下载文件内容，可以停止扫描。", language: lang)
        case .scanned(let count, let canceled, let notices, let limited):
            let prefix = canceled ? L10n.tr(en: "Stopped", ja: "停止", zh: "已停止", language: lang) : L10n.tr(en: "Scan complete", ja: "スキャン完了", zh: "扫描完成", language: lang)
            let suffix = limited ? L10n.tr(en: " Top 500 per category shown.", ja: " 各分類の上位500件を表示。", zh: " 每类仅显示最大的 500 项。", language: lang) : ""
            return L10n.tr(en: "\(prefix): \(count) items, \(notices) inspection notice(s).", ja: "\(prefix)：\(count)項目、確認通知\(notices)件。", zh: "\(prefix)：\(count) 项，\(notices) 条盘点提示。", language: lang) + suffix
        case .trashing(let completed, let total): return L10n.tr(en: "Verifying usage and moving to Trash… \(completed)/\(total)", ja: "使用状況を確認してゴミ箱へ移動中… \(completed)/\(total)", zh: "正在复核占用并移至废纸篓… \(completed)/\(total)", language: lang)
        case .trashed(let success, let failed, let canceled):
            return L10n.tr(en: "\(canceled ? "Stopped" : "Finished"): \(success) moved, \(failed) incomplete. Empty Trash to reclaim space; History supports restoration.", ja: "\(canceled ? "停止" : "完了")：移動\(success)件、未完了\(failed)件。空にすると空き容量を回収します。履歴から復元できます。", zh: "\(canceled ? "已停止" : "处理完成")：移入 \(success) 项，\(failed) 项未完成。清空废纸篓后才可能释放空间，可在清理记录中恢复。", language: lang)
        case .message(let message): return message
        }
    }
}
