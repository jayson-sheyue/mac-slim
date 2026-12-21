import Foundation

public enum AppLanguage: String, Codable, CaseIterable, Identifiable, Sendable {
    case en = "en"
    case ja = "ja"
    case zhHans = "zh-Hans"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .en: return "English"
        case .ja: return "日本語"
        case .zhHans: return "中文"
        }
    }
}

public enum L10n {
    private final class Storage: @unchecked Sendable {
        private let lock = NSLock()
        private var value: AppLanguage = .en
        func get() -> AppLanguage {
            lock.lock()
            defer { lock.unlock() }
            return value
        }
        func set(_ newValue: AppLanguage) {
            lock.lock()
            value = newValue
            lock.unlock()
        }
    }

    private static let storage = Storage()

    public static var current: AppLanguage {
        get { storage.get() }
        set { storage.set(newValue) }
    }

    /// Returns the localized string for `language` (defaulting to `L10n.current`),
    /// falling back to `en` if a translation is empty.
    public static func tr(
        en: String,
        ja: String? = nil,
        zh: String? = nil,
        language: AppLanguage? = nil
    ) -> String {
        let target = language ?? current
        switch target {
        case .en:
            return en
        case .ja:
            if let ja, !ja.isEmpty { return ja }
            return en
        case .zhHans:
            if let zh, !zh.isEmpty { return zh }
            return en
        }
    }

    /// Reads persisted language from disk (or falls back to `.en` on first launch).
    /// Never auto-switches to `.ja` or `.zhHans` based on OS locale.
    public static func loadPersistedLanguage(from storageDirectory: URL? = nil) -> AppLanguage {
        let dir = storageDirectory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("MacSlim")
        let configURL = dir.appendingPathComponent("config.json")
        if let data = try? Data(contentsOf: configURL),
           let config = try? JSONDecoder().decode(ScannerConfig.self, from: data) {
            return config.language
        }
        return .en
    }
}

public enum ScanRuleKey: Codable, Equatable, Sendable {
    case shipIt
    case sparkle
    case genericUpdater
    case appSupportCache
    case logFile
    case sandboxUpdater
    case sandboxCache
    case userCache
    case devToolCache
    case playwrightUnreferenced
    case legacyFramework(current: String, version: String)

    public func reason(in language: AppLanguage = L10n.current) -> String {
        switch self {
        case .shipIt:
            return L10n.tr(
                en: "ShipIt update staging directory; age and running state are shown separately",
                ja: "ShipIt アップデート展開ディレクトリ（日時と使用状態は別に表示）",
                zh: "ShipIt 更新解压目录；新旧程度与运行状态单独标注",
                language: language
            )
        case .sparkle:
            return L10n.tr(
                en: "Sparkle Installation update package",
                ja: "Sparkle Installation のアップデートファイル",
                zh: "Sparkle Installation 更新文件",
                language: language
            )
        case .genericUpdater:
            return L10n.tr(
                en: "Installer package directory created by an updater",
                ja: "アップデータのインストーラパッケージディレクトリ",
                zh: "更新器的安装包目录",
                language: language
            )
        case .appSupportCache:
            return L10n.tr(
                en: "Cache directory structure under Application Support",
                ja: "Application Support 内のキャッシュ構造",
                zh: "应用支持目录中的缓存结构",
                language: language
            )
        case .logFile:
            return L10n.tr(
                en: "Log file or log-only folder inside a logs directory",
                ja: "ログディレクトリ内のログファイルまたはログ専用フォルダ",
                zh: "日志目录中的日志文件或纯日志分组",
                language: language
            )
        case .sandboxUpdater:
            return L10n.tr(
                en: "Sandboxed app update package directory",
                ja: "サンドボックスアプリのアップデートパッケージディレクトリ",
                zh: "沙盒应用更新包目录",
                language: language
            )
        case .sandboxCache:
            return L10n.tr(
                en: "Sandboxed app Library/Caches candidate",
                ja: "サンドボックスアプリ Library/Caches のキャッシュ候補",
                zh: "沙盒应用 Library/Caches 缓存候选",
                language: language
            )
        case .userCache:
            return L10n.tr(
                en: "Application cache candidate under user Library/Caches",
                ja: "ユーザー Library/Caches 配下のアプリキャッシュ候補",
                zh: "用户 Library/Caches 下的应用缓存候选",
                language: language
            )
        case .devToolCache:
            return L10n.tr(
                en: "Developer tool download and build cache",
                ja: "開発ツールのダウンロード・ビルドキャッシュ",
                zh: "开发工具下载与构建缓存",
                language: language
            )
        case .playwrightUnreferenced:
            return L10n.tr(
                en: "Not referenced by any valid package registered in Playwright .links",
                ja: "Playwright .links に登録されたすべての有効パッケージから未参照のバージョン",
                zh: "Playwright .links 登记的所有有效包均未引用此版本",
                language: language
            )
        case .legacyFramework(let current, let version):
            return L10n.tr(
                en: "Current points to \(current); found older version \(version)",
                ja: "Current は \(current) を指しており、以前のバージョン \(version) を検出",
                zh: "Current 指向 \(current)，发现较早版本 \(version)",
                language: language
            )
        }
    }

    public func impact(in language: AppLanguage = L10n.current) -> String {
        switch self {
        case .shipIt:
            return L10n.tr(
                en: "Removes historical update files; future updates may need to download again.",
                ja: "過去の更新ファイルを削除します。今後のアップデート時に再ダウンロードが必要になる場合があります。",
                zh: "将移除历史更新文件；以后更新可能需要重新下载。",
                language: language
            )
        case .sparkle:
            return L10n.tr(
                en: "Does not modify installed apps; future updates may download again.",
                ja: "インストール済みアプリは変更しません。今後のアップデートで再ダウンロードされる場合があります。",
                zh: "不修改已安装的应用；以后更新可能重新下载。",
                language: language
            )
        case .genericUpdater:
            return L10n.tr(
                en: "Folder name alone does not prove it is safe to delete—review first; future updates may re-download.",
                ja: "フォルダ名だけでは削除可能と断定できないため先に確認してください。今後の更新で再ダウンロードされる場合があります。",
                zh: "目录名不能证明内容可删除，请先检查；以后更新可能需要重新下载。",
                language: language
            )
        case .appSupportCache:
            return L10n.tr(
                en: "Verify purpose first. Offline assets may be lost and the app may need to re-download or rebuild caches.",
                ja: "用途を確認してください。オフライン資産が失われ、再ダウンロードやキャッシュ再構築が必要になる場合があります。",
                zh: "请确认用途。离线资源可能丢失，应用可能需要重新下载或重建缓存。",
                language: language
            )
        case .logFile:
            return L10n.tr(
                en: "Removed logs cannot help diagnose past issues. Recent logs require manual review; log-only folders may be grouped together.",
                ja: "削除したログは過去の障害調査に使えません。最近のログは手動確認が必要です。ログ専用フォルダはまとめて表示します。",
                zh: "删除后无法回查历史故障；近期日志需要手动确认，纯日志目录可能合并展示。",
                language: language
            )
        case .sandboxUpdater:
            return L10n.tr(
                en: "Confirm these are historical installer packages first; items with detected personal data are preserved.",
                ja: "過去のインストーラパッケージであることを先に確認してください。個人データの特徴を含む項目は保持されます。",
                zh: "请先确认这些是历史安装包；包含已识别个人数据的项目会保留。",
                language: language
            )
        case .sandboxCache:
            return L10n.tr(
                en: "Verify purpose first. Offline assets may need to be downloaded again.",
                ja: "用途を確認してください。オフライン資産の再ダウンロードが必要になる場合があります。",
                zh: "请确认用途。离线资源可能需要重新下载。",
                language: language
            )
        case .userCache:
            return L10n.tr(
                en: "Review purpose first. Cleaning may affect offline usage and trigger resource re-downloads.",
                ja: "用途を確認してください。整理するとオフライン利用に影響し、再ダウンロードが発生する場合があります。",
                zh: "请检查用途。清理可能影响离线使用，并触发资源重新下载。",
                language: language
            )
        case .devToolCache:
            return L10n.tr(
                en: "Subsequent installs or builds may re-download packages; keep required files before working offline.",
                ja: "今後のインストールやビルドで再ダウンロードが発生する場合があります。オフライン作業前は必要な内容を保持してください。",
                zh: "后续安装或编译可能重新下载；离线使用前请保留所需内容。",
                language: language
            )
        case .playwrightUnreferenced:
            return L10n.tr(
                en: "Lists only verifiably unreferenced old browsers. Unregistered or custom-path projects may still need them—review first.",
                ja: "未参照と検証できた古いブラウザのみ表示しています。未登録またはカスタムパスのプロジェクトで必要な場合があるため確認してください。",
                zh: "只列出可验证未被引用的旧浏览器。未登记或自定义路径的项目仍可能需要它，请先检查。",
                language: language
            )
        case .legacyFramework:
            return L10n.tr(
                en: "Inspection only. To protect code signatures and runtime integrity, app bundles are never modified; use the app's official updater or reinstall.",
                ja: "確認専用です。署名と実行整合性を保護するためアプリバンドルは変更しません。公式アップデートまたは再インストールで対処してください。",
                zh: "仅供检查。为保护应用签名和运行完整性，不自动修改应用包；请通过应用官方更新或重新安装处理。",
                language: language
            )
        }
    }
}

public enum CleanupCategory: String, Codable, CaseIterable, Identifiable, Sendable {
    case updaterLeftovers, redundantFrameworks, browserAndAppCache, logsAndDevCache
    public var id: String { rawValue }
    public var title: String { title(in: L10n.current) }
    public func title(in language: AppLanguage) -> String {
        switch self {
        case .updaterLeftovers:
            return L10n.tr(en: "Update Leftovers", ja: "更新の残骸", zh: "更新残留", language: language)
        case .redundantFrameworks:
            return L10n.tr(en: "Legacy Frameworks", ja: "旧フレームワーク", zh: "旧版内核", language: language)
        case .browserAndAppCache:
            return L10n.tr(en: "App Caches", ja: "アプリキャッシュ", zh: "应用缓存", language: language)
        case .logsAndDevCache:
            return L10n.tr(en: "Logs & Dev Caches", ja: "ログ・開発キャッシュ", zh: "日志与开发缓存", language: language)
        }
    }
    public var iconName: String {
        switch self {
        case .updaterLeftovers: return "shippingbox"
        case .redundantFrameworks: return "square.stack.3d.up"
        case .browserAndAppCache: return "externaldrive"
        case .logsAndDevCache: return "doc.text"
        }
    }
}

public enum CleanupTier: String, Codable, Sendable {
    case safe, review
    public var title: String { title(in: L10n.current) }
    public func title(in language: AppLanguage) -> String {
        self == .safe
            ? L10n.tr(en: "Recommended", ja: "整理推奨", zh: "建议清理", language: language)
            : L10n.tr(en: "Review First", ja: "要確認", zh: "请先检查", language: language)
    }
}

public struct FileStamp: Codable, Equatable, Sendable {
    public let device: UInt64
    public let inode: UInt64
    public let modified: Date
    public let size: Int64
}

public struct TreeStamp: Codable, Equatable, Sendable {
    public let root: FileStamp
    public let fingerprint: String
    public let contentFingerprint: String?
    public let allocatedBytes: Int64
    public let newestModification: Date
}

public enum ScanAvailability: String, CaseIterable, Sendable {
    case ready, recent, inUse, inspectionOnly
    public func title(in language: AppLanguage) -> String {
        switch self {
        case .ready: return L10n.tr(en: "Historical content", ja: "過去のデータ", zh: "历史内容", language: language)
        case .recent: return L10n.tr(en: "Recent · manual review", ja: "最近のデータ・要確認", zh: "近期内容 · 手动确认", language: language)
        case .inUse: return L10n.tr(en: "In use · quit and rescan", ja: "使用中・終了後に再スキャン", zh: "正在使用 · 退出后重扫", language: language)
        case .inspectionOnly: return L10n.tr(en: "Inspection only", ja: "確認専用", zh: "仅供检查", language: language)
        }
    }
    public func explanation(in language: AppLanguage) -> String {
        switch self {
        case .ready: return ""
        case .recent: return L10n.tr(en: "Recently modified; not recommended automatically. Check its purpose before selecting.", ja: "最近変更されたため自動推奨しません。用途を確認して選択してください。", zh: "近期修改，默认不选。请核对用途后手动选择。", language: language)
        case .inUse: return L10n.tr(en: "The related app or updater is running. Save work, quit normally, then rescan. MacSlim will not force it to quit.", ja: "関連アプリまたは更新処理が実行中です。作業を保存して通常終了後に再スキャンしてください。強制終了は行いません。", zh: "关联应用或更新器正在运行。保存工作并正常退出后重新扫描；MacSlim 不会强制退出应用。", language: language)
        case .inspectionOnly: return L10n.tr(en: "Installed app bundles are never changed, preserving their code signatures.", ja: "コード署名を保護するため、インストール済みアプリは変更しません。", zh: "为保护代码签名，不修改已安装应用包。", language: language)
        }
    }
}

public enum ScanNoticeKind: String, CaseIterable, Sendable {
    case permission, protectedData, unreadable
    public func title(in language: AppLanguage) -> String {
        switch self {
        case .permission: return L10n.tr(en: "Permission needed", ja: "権限が必要", zh: "权限不足", language: language)
        case .protectedData: return L10n.tr(en: "Personal data preserved", ja: "個人データを保持", zh: "个人数据已保留", language: language)
        case .unreadable: return L10n.tr(en: "Other read / safety notices", ja: "その他の読み取り・安全通知", zh: "其他读取或安全提示", language: language)
        }
    }
}

public struct ScanItem: Identifiable, Sendable {
    public let id = UUID()
    public let title: String
    public let appName: String
    public let category: CleanupCategory
    public let tier: CleanupTier
    public let path: String
    public let sizeBytes: Int64
    public var reason: String
    public var impactNote: String
    public let ruleKey: ScanRuleKey?
    public var stamp: TreeStamp
    public let ownerBundleIDs: [String]
    public let ownerAppPaths: [String]
    public let inspectionOnly: Bool
    public let availability: ScanAvailability
    public var isSelected: Bool
    public var formattedSize: String { ByteFormatting.string(fromBytes: sizeBytes) }

    public init(title: String, appName: String, category: CleanupCategory, tier: CleanupTier,
                path: String, reason: String, impactNote: String, stamp: TreeStamp,
                ownerBundleIDs: [String] = [], ownerAppPaths: [String] = [], inspectionOnly: Bool = false,
                ruleKey: ScanRuleKey? = nil, availability: ScanAvailability? = nil) {
        self.title = title; self.appName = appName; self.category = category; self.tier = tier
        self.path = path; self.sizeBytes = stamp.allocatedBytes; self.reason = reason
        self.impactNote = impactNote; self.ruleKey = ruleKey; self.stamp = stamp
        self.ownerBundleIDs = ownerBundleIDs; self.ownerAppPaths = ownerAppPaths
        self.inspectionOnly = inspectionOnly || availability == .inUse || availability == .inspectionOnly
        self.availability = availability ?? (inspectionOnly ? .inspectionOnly : .ready)
        self.isSelected = tier == .safe && !self.inspectionOnly && self.availability != .recent
    }

    public func localizedReason(in language: AppLanguage) -> String {
        ruleKey?.reason(in: language) ?? reason
    }

    public func localizedImpact(in language: AppLanguage) -> String {
        let explanation = availability.explanation(in: language)
        let impact = ruleKey?.impact(in: language) ?? impactNote
        if availability == .inUse || availability == .inspectionOnly { return explanation }
        return explanation.isEmpty ? impact : explanation + " " + impact
    }
}

public struct ScanReport: Sendable {
    public var items: [ScanItem] = []
    public var warnings: [String] = []
    public var canceled = false
    public var noticeCounts: [ScanNoticeKind: Int] = [:]
    public var noticeTotal: Int { noticeCounts.values.reduce(0, +) }
}

public enum CleanExecutionMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case moveToTrash, permanentDelete
    public var id: String { rawValue }
    public var title: String { title(in: L10n.current) }
    public func title(in language: AppLanguage) -> String {
        self == .moveToTrash
            ? L10n.tr(en: "Move to Trash", ja: "ゴミ箱に入れる", zh: "移至废纸篓", language: language)
            : L10n.tr(en: "Delete Permanently", ja: "完全削除", zh: "永久删除", language: language)
    }
}

public struct CleanedItemResult: Identifiable, Codable, Sendable {
    public var id = UUID()
    public let title: String
    public let success: Bool
    public let processedBytes: Int64
    public var message: String
}

public struct CleanReport: Sendable {
    public var results: [CleanedItemResult] = []
    public var canceled = false
}

public struct RecoveryEntry: Identifiable, Codable, Sendable {
    public let id: UUID
    public let originalPath: String
    public var trashPath: String?
    public let stamp: FileStamp
    public let tree: TreeStamp
    public let ownerBundleIDs: [String]
    public let ownerAppPaths: [String]
    public let createdAt: Date
    public var state: State
    // Optional fields preserve compatibility with existing cache recovery records.
    public var inventoryKind: InventoryKind? = nil
    public var inventoryRoot: String? = nil
    public var applicationName: String? = nil
    public var displayTitle: String {
        let raw = URL(fileURLWithPath: originalPath).lastPathComponent
        guard let name = applicationName, !name.isEmpty, name != raw else { return raw }
        return "\(name) (\(raw))"
    }
    public enum State: String, Codable, Sendable { case pending, trashed, restored }
}

public struct OperationRecord: Identifiable, Codable, Sendable {
    public var id = UUID()
    public let date: Date
    public let title: String
    public let detail: String
}

public struct DiskUsageInfo: Sendable {
    public let totalBytes: Int64
    public let availableBytes: Int64
    public static func current() -> DiskUsageInfo? {
        guard let v = try? URL(fileURLWithPath: NSHomeDirectory()).resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityKey]),
              let total = v.volumeTotalCapacity, let available = v.volumeAvailableCapacity else { return nil }
        return DiskUsageInfo(totalBytes: Int64(total), availableBytes: Int64(available))
    }
}

public enum AppMetadata {
    public static let appName = "MacSlim"
    public static let version = "1.3.0-beta.2"
    public static let buildNumber = 120
    public static let defaultChannel = "beta"
    public static let minSystemVersion = "13.0"
    public static let repositoryURL = "https://github.com/jayson-sheyue/mac-slim"
    public static let releasesPageURL = repositoryURL + "/releases"
    public static let defaultUpdateManifestURL = repositoryURL + "/releases/latest/download/release-manifest.json"
}

public struct ScannerConfig: Codable, Equatable, Sendable {
    public var minCacheSizeMB: Int = 5
    public var minimumAgeDays: Int = 14
    public var language: AppLanguage = .en
    public init(minCacheSizeMB: Int = 5, minimumAgeDays: Int = 14, language: AppLanguage = .en) {
        self.minCacheSizeMB = min(102400, max(1, minCacheSizeMB))
        self.minimumAgeDays = min(3650, max(1, minimumAgeDays))
        self.language = language
    }
    enum CodingKeys: String, CodingKey { case minCacheSizeMB, minimumAgeDays, language }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let lang: AppLanguage
        if let raw = try c.decodeIfPresent(String.self, forKey: .language),
           let parsed = AppLanguage(rawValue: raw) {
            lang = parsed
        } else {
            lang = .en
        }
        self.init(minCacheSizeMB: try c.decodeIfPresent(Int.self, forKey: .minCacheSizeMB) ?? 5,
                  minimumAgeDays: try c.decodeIfPresent(Int.self, forKey: .minimumAgeDays) ?? 14,
                  language: lang)
    }
    public static let `default` = ScannerConfig()
}

public enum ByteFormatting {
    public static func string(fromBytes bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: max(0, bytes), countStyle: .file)
    }
}
