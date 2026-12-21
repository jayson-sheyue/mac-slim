import SwiftUI
import QuickLookUI

public struct SpaceView: View {
    @ObservedObject var store: AppStore
    private var lang: AppLanguage { store.config.language }
    public init(store: AppStore) { self.store = store }
    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(L10n.tr(en: "Space Review", ja: "容量ランキング", zh: "空间排行", language: lang)).font(.title2.weight(.semibold))
                Spacer()
                if store.isInventoryScanning || store.isInventoryTrashing {
                    Button(L10n.tr(en: "Stop", ja: "停止", zh: "停止", language: lang)) { store.stop() }.disabled(store.isStopping)
                }
                Button(L10n.tr(en: "Scan", ja: "スキャン", zh: "扫描排行", language: lang)) { store.startInventoryScan() }.disabled(store.isBusy)
                Button(L10n.tr(en: "Done", ja: "完了", zh: "完成", language: lang)) { store.showInventory = false }.disabled(store.isBusy).keyboardShortcut(.cancelAction)
            }
            Text(L10n.tr(en: "Ranks files, folders, and app bundles by local allocated size. Nested rows overlap; they are never added into a disk total. Sizes are estimates, not guaranteed reclaimable space.",
                ja: "ファイル・フォルダ・アプリのローカル割当量を表示。親子の行は重なるため合算しません。表示量は概算で、回収容量の保証ではありません。",
                zh: "按本地分配空间排列文件、目录和应用本体。父子目录占用有重叠，不合计为全盘用量；显示体积为估算，不代表一定可释放的空间。", language: lang)).font(.callout).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Text(store.inventoryScopeLabel.replacingOccurrences(of: NSHomeDirectory(), with: "~")).font(.caption).lineLimit(1).truncationMode(.middle).help(store.inventoryScopeLabel)
                Spacer()
                Button(L10n.tr(en: "Choose Folder…", ja: "フォルダを選択…", zh: "选择文件夹…", language: lang)) { store.chooseInventoryFolder() }.disabled(store.isBusy)
                if store.inventoryRoot != nil {
                    Button(L10n.tr(en: "Home", ja: "ホーム", zh: "用户目录", language: lang)) { store.setInventoryRoot(nil) }.disabled(store.isBusy)
                }
            }
            Text(L10n.tr(en: "Includes application folders. Skips Library and hidden home roots; recognized cloud items are inspection-only. Other sync tools may still sync deletions.",
                ja: "アプリフォルダも対象。Libraryとホーム直下の隠し項目は除外。判別したクラウド項目は確認専用です。未判別の同期ツールでは削除が同期される場合があります。",
                zh: "同时盘点应用目录；跳过资源库和用户目录下的顶层隐藏项。可识别的云盘内容仅供查看；其他同步工具仍可能同步删除操作。", language: lang)).font(.caption).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
            Picker("", selection: $store.inventoryKind) {
                ForEach(InventoryKind.allCases) { kind in Text(kind.title(lang)).tag(kind) }
            }.pickerStyle(.segmented)
            HStack {
                TextField(L10n.tr(en: "Search name or path", ja: "名前・パスを検索", zh: "搜索名称或路径", language: lang), text: $store.inventorySearch).textFieldStyle(.roundedBorder)
                Picker(L10n.tr(en: "Minimum", ja: "最小", zh: "最小体积", language: lang), selection: $store.inventoryMinimumMB) {
                    Text("100 MB").tag(100); Text("500 MB").tag(500); Text("1 GB").tag(1024)
                }.frame(width: 185)
            }
            Divider()
            if store.filteredInventoryItems.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Image(systemName: "chart.bar.xaxis").font(.system(size: 30)).foregroundColor(.secondary)
                    Text(L10n.tr(en: "No matching items. Scan a folder, or change category, search, or minimum size.", ja: "該当する項目はありません。スキャンするか、分類・検索・最小サイズを変更してください。", zh: "暂无匹配项目。请扫描，或调整分类、搜索及最小体积。", language: lang))
                }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(store.filteredInventoryItems) { item in
                            inventoryRow(item)
                            Divider()
                        }
                    }
                }
            }
            if !store.inventoryResults.isEmpty {
                DisclosureGroup(L10n.tr(en: "Operation results (\(store.inventoryResults.count))", ja: "処理結果（\(store.inventoryResults.count)）", zh: "处理结果（\(store.inventoryResults.count)）", language: lang)) {
                    ScrollView { VStack(alignment: .leading) { ForEach(store.inventoryResults) { result in
                        Text("\(result.success ? "✓" : "!") \(result.title) · \(result.message)").font(.caption).textSelection(.enabled)
                    } } }.frame(maxHeight: 90)
                }
            }
            if !store.inventoryReport.notices.isEmpty {
                DisclosureGroup(L10n.tr(en: "Inspection notices (\(store.inventoryReport.noticeCount))", ja: "確認通知（\(store.inventoryReport.noticeCount)）", zh: "盘点提示（\(store.inventoryReport.noticeCount)）", language: lang)) {
                    ScrollView { VStack(alignment: .leading) { ForEach(Array(store.inventoryReport.notices.enumerated()), id: \.offset) { _, notice in Text(notice).font(.caption).textSelection(.enabled) } } }.frame(maxHeight: 70)
                }
            }
            HStack {
                if store.isInventoryScanning || store.isInventoryTrashing { ProgressView().controlSize(.small) }
                Text(store.inventoryStatus.title(lang)).font(.callout).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            HStack {
                let targets = store.selectedInventoryItems
                Text(L10n.tr(en: "Selected \(targets.count) · ~\(ByteFormatting.string(fromBytes: targets.reduce(0) { $0 + $1.sizeBytes })) (nested selections merged)",
                    ja: "選択\(targets.count)件・約\(ByteFormatting.string(fromBytes: targets.reduce(0) { $0 + $1.sizeBytes }))（親子を統合）",
                    zh: "已选 \(targets.count) 项 · 约 \(ByteFormatting.string(fromBytes: targets.reduce(0) { $0 + $1.sizeBytes }))（父子选择已合并）", language: lang)).font(.caption)
                Spacer()
                Button(L10n.tr(en: "Review Trash…", ja: "移動内容を確認…", zh: "确认移至废纸篓…", language: lang)) { store.prepareInventoryTrash() }.disabled(!store.canTrashInventory)
            }
        }.padding(20).frame(minWidth: 700, idealWidth: 860, minHeight: 600, idealHeight: 720)
        .interactiveDismissDisabled(store.isBusy)
        .sheet(item: Binding(get: { store.inventoryPlan }, set: { if $0 == nil { store.cancelInventoryTrash() } })) { plan in confirmation(plan) }
        .sheet(item: $store.inventoryPreview) { preview in
            VStack(alignment: .leading, spacing: 12) {
                Text(preview.displayTitle ?? URL(fileURLWithPath: preview.path).lastPathComponent).font(.headline)
                NativeInventoryPreview(url: URL(fileURLWithPath: preview.path)).frame(minWidth: 500, minHeight: 350)
                HStack {
                    Button(L10n.tr(en: "Show in Finder", ja: "Finderで表示", zh: "在访达中显示", language: lang)) { store.reveal(preview.path) }
                    Spacer()
                    Button(L10n.tr(en: "Close", ja: "閉じる", zh: "关闭", language: lang)) { store.inventoryPreview = nil }.keyboardShortcut(.cancelAction)
                }
            }.padding(20).frame(width: 580, height: 460)
        }
    }
    private func inventoryRow(_ item: InventoryItem) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top) {
                if item.kind != .application && item.restriction == nil {
                    Toggle("", isOn: Binding(get: { store.inventorySelection.contains(item.path) }, set: { store.setInventorySelected(item, $0) }))
                        .toggleStyle(.checkbox).labelsHidden().disabled(store.isBusy)
                        .accessibilityLabel(L10n.tr(en: "Select \(item.name)", ja: "\(item.name)を選択", zh: "选择 \(item.name)", language: lang))
                } else { Image(systemName: item.restriction == nil ? "app" : "lock.fill").foregroundColor(.secondary) }
                itemHeading(item)
                Spacer(minLength: 12)
                Text(ByteFormatting.string(fromBytes: item.sizeBytes)).monospacedDigit()
            }
            Text(item.path.replacingOccurrences(of: NSHomeDirectory(), with: "~")).font(.caption).foregroundColor(.secondary).textSelection(.enabled)
            HStack {
                Text(L10n.tr(en: "Modified", ja: "変更日", zh: "修改时间", language: lang))
                Text(item.stamp.newestModification, style: .date)
                if item.temporaryHint {
                    Text(L10n.tr(en: "TMP name hint only", ja: "TMPは名前の手がかりのみ", zh: "TMP 仅为名称提示", language: lang)).foregroundColor(.orange)
                }
            }.font(.caption)
            if let restriction = item.restriction { Text(restriction.title(lang)).font(.caption).foregroundColor(.secondary) }
            HStack {
                Button(L10n.tr(en: "Preview", ja: "プレビュー", zh: "预览", language: lang)) { store.previewInventory(item) }.disabled(store.isBusy || item.restriction == .cloud)
                Button(L10n.tr(en: "Show in Finder", ja: "Finderで表示", zh: "在访达中显示", language: lang)) { store.reveal(item.path) }
                if item.kind == .directory {
                    Button(L10n.tr(en: "Inspect Folder", ja: "フォルダ内を確認", zh: "盘点此目录", language: lang)) { if store.setInventoryRoot(item.path) { store.startInventoryScan() } }.disabled(store.isBusy || item.restriction == .cloud || item.restriction == .unsupported)
                }
                Spacer(minLength: 0)
                if item.kind == .application {
                    Button(L10n.tr(en: "Review App Removal…", ja: "アプリ削除を確認…", zh: "确认移除应用…", language: lang)) { store.prepareInventoryTrash(application: item) }.disabled(!store.canRemoveInventoryApplication || item.restriction != nil)
                }
            }.controlSize(.small)
        }.padding(.vertical, 12)
    }
    private func itemHeading(_ item: InventoryItem) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(item.displayName).font(.headline).lineLimit(2).help(item.displayName)
            if item.displayName != item.name {
                Text("(\(item.name))").font(.callout).foregroundColor(.secondary).lineLimit(2).help(item.name)
            }
        }.accessibilityElement(children: .combine)
    }
    private func confirmation(_ plan: InventoryTrashPlan) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(plan.applicationPath == nil
                ? L10n.tr(en: "Review Personal Files", ja: "個人ファイルを確認", zh: "确认个人文件整理", language: lang)
                : L10n.tr(en: "Confirm App Removal", ja: "アプリ削除を確認", zh: "单独确认应用移除", language: lang)).font(.title3.weight(.semibold))
            Text(plan.applicationPath == nil
                ? L10n.tr(en: "Save work and review every path. Only these items will move to Trash. A folder includes its hidden contents. TMP names do not prove files are disposable. Sync tools may propagate deletion to other devices.", ja: "作業を保存し各パスを確認してください。下記項目のみゴミ箱へ移動します。フォルダ内の隠し項目も含みます。TMPという名前は不要の証明ではありません。削除が他の端末に同期される場合があります。", zh: "请保存工作并逐项核对路径，仅将下列项目移至废纸篓。目录包含其隐藏内容；TMP 名称不能证明内容可删除。同步工具可能将删除同步到其他设备。", language: lang)
                : L10n.tr(en: "Moves only this app bundle to Trash, preserving its contents and signature. Settings, documents, accounts and other app data are kept. Background components outside the bundle remain. If the app provides an uninstaller, use it instead.", ja: "アプリ本体のみゴミ箱へ移動し、内容・署名は変更しません。設定・文書・アカウント等は保持し、本体の外にある常駐機能は残ります。公式アンインストーラがあればそちらを使ってください。", zh: "仅将此应用本体移至废纸篓，不裁剪内容或改动签名，保留设置、文稿、账户及其他应用数据。包外后台组件仍会保留；如有官方卸载器，应优先使用官方卸载器。", language: lang)).font(.callout).fixedSize(horizontal: false, vertical: true)
            List(plan.items) { item in
                VStack(alignment: .leading, spacing: 4) {
                    itemHeading(item)
                    Text(ByteFormatting.string(fromBytes: item.sizeBytes)).font(.callout)
                    Text(item.path).font(.caption).textSelection(.enabled)
                }
            }
            Text(L10n.tr(en: "Usage and metadata are checked again. Open or changed items are skipped. Space is reclaimed only after emptying Trash; restore from History before then.", ja: "使用状況とメタデータを再確認し、使用中・変更済み項目はスキップします。空にするまでは履歴から復元できます。", zh: "执行前再次核对占用和元数据，跳过使用中或已变化的项目。清空废纸篓后才可能释放空间，此前可通过清理记录恢复。", language: lang)).font(.callout)
            HStack {
                Button(L10n.tr(en: "Cancel", ja: "キャンセル", zh: "取消", language: lang), role: .cancel) { store.cancelInventoryTrash() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button(L10n.tr(en: "Move to Trash", ja: "ゴミ箱へ移動", zh: "移至废纸篓", language: lang), role: .destructive) { store.confirmInventoryTrash() }.buttonStyle(.borderedProminent)
            }
        }.padding(20).frame(width: 560, height: 450)
    }
}

private struct NativeInventoryPreview: NSViewRepresentable {
    let url: URL
    func makeNSView(context: Context) -> QLPreviewView {
        let view = QLPreviewView(frame: .zero, style: .normal)!
        view.autostarts = false
        view.previewItem = url as NSURL
        return view
    }
    func updateNSView(_ view: QLPreviewView, context: Context) { if (view.previewItem as? NSURL) != url as NSURL { view.previewItem = url as NSURL } }
    static func dismantleNSView(_ view: QLPreviewView, coordinator: ()) { view.close() }
}
