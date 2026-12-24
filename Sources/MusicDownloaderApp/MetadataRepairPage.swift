import SwiftUI
import AppKit
import MusicCore

struct MetadataRepairItem: Identifiable {
    let track: LibraryTrack
    let suggestion: MetadataSuggestion
    var isSelected: Bool

    var id: String { track.id }

    var missingLabels: [String] {
        var labels: [String] = []
        if track.missingTitleTag { labels.append("标题") }
        if track.missingArtistTag { labels.append("歌手") }
        if track.missingAlbumTag { labels.append("专辑") }
        if track.missingYearTag { labels.append("年份") }
        if track.missingCover { labels.append("封面") }
        return labels
    }

    var suggestedFieldsText: String {
        let query = suggestion.query
        let parts: [String?] = [
            query.needsTitle ? suggestion.title : nil,
            query.needsArtist ? suggestion.artist : nil,
            query.needsAlbum ? suggestion.album : nil,
            query.needsYear ? suggestion.year.map(String.init) : nil,
            query.needsCover && suggestion.coverURL != nil ? "封面" : nil
        ]
        let values = parts.compactMap { $0 }
        return values.isEmpty ? "无可用字段" : values.joined(separator: " · ")
    }

    var confidenceText: String {
        "\(Int((suggestion.confidence * 100).rounded()))%"
    }
}

@MainActor
final class MetadataRepairModel: ObservableObject {
    enum Phase {
        case idle
        case scanning
        case ready
        case applying
        case finished
    }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var items: [MetadataRepairItem] = []
    @Published private(set) var scanned = 0
    @Published private(set) var total = 0
    @Published private(set) var applyDone = 0
    @Published private(set) var applyTotal = 0
    @Published private(set) var appliedCount = 0
    @Published private(set) var failedCount = 0
    @Published private(set) var finishNote = ""

    var onApplied: ((String) -> Void)?

    private let store: LibraryStore
    private let enricher = MetadataEnricher()
    private var task: Task<Void, Never>?

    init(store: LibraryStore) {
        self.store = store
    }

    var isActive: Bool {
        phase == .scanning || phase == .applying
    }

    var progressText: String? {
        switch phase {
        case .scanning:
            return total > 0 ? "分析中 \(scanned)/\(total)" : "分析中…"
        case .applying:
            return "写入中 \(applyDone)/\(applyTotal)"
        case .ready:
            return items.isEmpty ? nil : "待确认 \(items.count) 首"
        case .idle, .finished:
            return nil
        }
    }

    var selectedCount: Int {
        items.filter { $0.isSelected && $0.suggestion.hasAnyValue }.count
    }

    var matchedCount: Int {
        items.filter { $0.suggestion.isMatched }.count
    }

    func start() {
        guard phase == .idle || phase == .finished else { return }
        reset()
        let pending = store.tracks.filter { $0.isMetadataIncomplete || $0.missingCover }
        total = pending.count
        guard !pending.isEmpty else {
            finishNote = store.tracks.isEmpty ? "音乐库暂无歌曲" : "所有歌曲的元数据都已完整"
            phase = .finished
            return
        }
        phase = .scanning

        let queries = pending.map(Self.makeQuery)
        let enricher = self.enricher
        task = Task {
            var collected: [(track: LibraryTrack, suggestion: MetadataSuggestion)] = []
            var index = 0
            while index < pending.count {
                if Task.isCancelled { return }
                let end = min(index + 4, pending.count)
                let chunk = Array(zip(pending[index..<end], queries[index..<end]))
                let results = await withTaskGroup(of: (Int, MetadataSuggestion).self) { group in
                    for (offset, pair) in chunk.enumerated() {
                        group.addTask {
                            (offset, await enricher.suggest(for: pair.1))
                        }
                    }
                    var values: [(Int, MetadataSuggestion)] = []
                    for await value in group { values.append(value) }
                    return values.sorted { $0.0 < $1.0 }
                }
                if Task.isCancelled { return }
                for (offset, suggestion) in results {
                    collected.append((chunk[offset].0, suggestion))
                }
                index = end
                scanned = index
                items = Self.sorted(collected)
            }
            phase = .ready
        }
    }

    func cancelScan() {
        guard phase == .scanning else { return }
        task?.cancel()
        task = nil
        phase = .finished
        finishNote = "已取消扫描"
    }

    func reset() {
        task?.cancel()
        task = nil
        phase = .idle
        items = []
        scanned = 0
        total = 0
        applyDone = 0
        applyTotal = 0
        appliedCount = 0
        failedCount = 0
        finishNote = ""
    }

    func toggle(_ id: String) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        guard items[index].suggestion.hasAnyValue else { return }
        items[index].isSelected.toggle()
    }

    func selectAll(_ selected: Bool) {
        for index in items.indices where items[index].suggestion.hasAnyValue {
            items[index].isSelected = selected
        }
    }

    func applySelected() {
        guard phase == .ready else { return }
        let selected = items.filter { $0.isSelected && $0.suggestion.hasAnyValue }
        guard !selected.isEmpty else { return }

        phase = .applying
        applyTotal = selected.count
        applyDone = 0
        task = Task {
            var appliedURLs: [URL] = []
            var failures = 0
            var failureNote = ""
            for item in selected {
                if Task.isCancelled { break }
                do {
                    let query = item.suggestion.query
                    var coverData: Data?
                    if query.needsCover, let coverURL = item.suggestion.coverURL {
                        coverData = try? await HTTPClient.shared.data(coverURL.absoluteString)
                        if let data = coverData, data.count > 8 * 1024 * 1024 { coverData = nil }
                    }
                    let edit = MetadataEdit(
                        title: query.needsTitle ? item.suggestion.title : nil,
                        artist: query.needsArtist ? item.suggestion.artist : nil,
                        album: query.needsAlbum ? item.suggestion.album : nil,
                        year: query.needsYear ? item.suggestion.year : nil,
                        coverData: coverData
                    )
                    if !edit.isEmpty {
                        _ = try await MetadataWriter.write(fileURL: item.track.url, edit: edit)
                        if query.needsCover, let coverURL = item.suggestion.coverURL {
                            store.cacheCover(fileURL: item.track.url, coverURL: coverURL)
                        }
                        appliedURLs.append(item.track.url)
                    }
                } catch {
                    failures += 1
                    if failureNote.isEmpty { failureNote = error.localizedDescription }
                }
                applyDone += 1
            }
            if !appliedURLs.isEmpty {
                await store.reload(urls: appliedURLs)
            }
            appliedCount = appliedURLs.count
            failedCount = failures
            finishNote = Self.finishNote(applied: appliedURLs.count, failed: failures, error: failureNote)
            phase = .finished
            onApplied?(finishNote)
        }
    }

    private static func makeQuery(_ track: LibraryTrack) -> MetadataQuery {
        MetadataQuery(
            fileURL: track.url,
            title: track.title,
            artist: track.artist,
            duration: track.duration,
            needsTitle: track.missingTitleTag,
            needsArtist: track.missingArtistTag,
            needsAlbum: track.missingAlbumTag,
            needsYear: track.missingYearTag,
            needsCover: track.missingCover
        )
    }

    private static func sorted(_ values: [(track: LibraryTrack, suggestion: MetadataSuggestion)]) -> [MetadataRepairItem] {
        values
            .map { pair in
                MetadataRepairItem(
                    track: pair.track,
                    suggestion: pair.suggestion,
                    isSelected: pair.suggestion.isMatched && pair.suggestion.confidence >= 0.6
                )
            }
            .sorted { lhs, rhs in
                if lhs.suggestion.isMatched != rhs.suggestion.isMatched {
                    return lhs.suggestion.isMatched
                }
                if lhs.suggestion.confidence != rhs.suggestion.confidence {
                    return lhs.suggestion.confidence > rhs.suggestion.confidence
                }
                return lhs.track.title.localizedStandardCompare(rhs.track.title) == .orderedAscending
            }
    }

    private static func finishNote(applied: Int, failed: Int, error: String) -> String {
        var text = "已整理 \(applied) 首"
        if failed > 0 {
            text += "，失败 \(failed) 首"
            if !error.isEmpty { text += "：\(error)" }
        }
        return text
    }
}

struct MetadataRepairPage: View {
    @ObservedObject var store: LibraryStore
    @ObservedObject var model: MetadataRepairModel
    var onDone: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            VStack(spacing: 0) {
                content
                Divider().overlay(VTheme.stroke)
                footer
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(VTheme.surface.opacity(0.55))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(VTheme.stroke, lineWidth: 1)
            )
        }
        .padding(.horizontal, 26)
        .padding(.top, 22)
        .padding(.bottom, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onAppear {
            if model.phase == .idle { model.start() }
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 13) {
            ZStack {
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .fill(VTheme.accentSoft)
                    .frame(width: 46, height: 46)
                Image(systemName: "wand.and.stars")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(VTheme.accent)
            }
            VStack(alignment: .leading, spacing: 5) {
                Text("整理元数据")
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .foregroundStyle(VTheme.textPrimary)
                Text("从网易云、QQ 音乐匹配，未命中或字段不全时自动改用酷我、酷狗补全，写入前可逐首确认")
                    .font(.system(size: 12.5))
                    .foregroundStyle(VTheme.textSecondary)
            }
            Spacer()
            if model.isActive {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                        .tint(VTheme.accent)
                    Text(model.phase == .scanning ? "后台分析中，可切换到其它页面" : "后台写入中，可切换到其它页面")
                        .font(.system(size: 11.5))
                        .foregroundStyle(VTheme.textSecondary)
                }
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch model.phase {
        case .idle:
            idleContent
        case .scanning:
            scanningContent
        case .ready:
            if model.items.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "checkmark.seal")
                        .font(.system(size: 28, weight: .light))
                        .foregroundStyle(VTheme.accent)
                    Text("没有需要整理的歌曲")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(VTheme.textSecondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                resultList
            }
        case .applying:
            applyingContent
        case .finished:
            finishedContent
        }
    }

    private var idleContent: some View {
        VStack(spacing: 14) {
            Image(systemName: "wand.and.stars")
                .font(.system(size: 30, weight: .light))
                .foregroundStyle(VTheme.accent)
            Text("扫描音乐库中缺失的标签与封面")
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(VTheme.textSecondary)
            Button("开始扫描") { model.start() }
                .buttonStyle(AccentButtonStyle())
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var scanningContent: some View {
        VStack(spacing: 14) {
            ProgressView()
                .controlSize(.small)
                .tint(VTheme.accent)
            Text("正在分析 \(model.total) 首待整理歌曲…")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(VTheme.textPrimary)
            Text("已分析 \(model.scanned) / \(model.total)")
                .font(.system(size: 11.5))
                .monospacedDigit()
                .foregroundStyle(VTheme.textSecondary)
            ProgressView(value: Double(model.scanned), total: Double(max(model.total, 1)))
                .tint(VTheme.accent)
                .frame(width: 300)
            Text("先并行查询网易云与 QQ 音乐，需要时再查酷我、酷狗补全，可随时取消")
                .font(.system(size: 10.5))
                .foregroundStyle(VTheme.textTertiary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var applyingContent: some View {
        VStack(spacing: 14) {
            ProgressView()
                .controlSize(.small)
                .tint(VTheme.accent)
            Text("正在写入标签 \(model.applyDone) / \(model.applyTotal)")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(VTheme.textPrimary)
                .monospacedDigit()
            ProgressView(value: Double(model.applyDone), total: Double(max(model.applyTotal, 1)))
                .tint(VTheme.accent)
                .frame(width: 300)
            Text("写入完成后会自动刷新音乐库")
                .font(.system(size: 10.5))
                .foregroundStyle(VTheme.textTertiary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var finishedContent: some View {
        VStack(spacing: 14) {
            Image(systemName: finishedIcon)
                .font(.system(size: 30, weight: .light))
                .foregroundStyle(finishedIsWarning ? VTheme.warning : VTheme.accent)
            Text(model.finishNote)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(VTheme.textPrimary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 520)
            Text("音乐库已刷新，缺失字段会立即更新")
                .font(.system(size: 11))
                .foregroundStyle(VTheme.textTertiary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, 30)
    }

    private var finishedIsWarning: Bool {
        model.finishNote.contains("失败") || model.finishNote.contains("取消")
    }

    private var finishedIcon: String {
        if finishedIsWarning { return "exclamationmark.circle" }
        return model.appliedCount > 0 ? "checkmark.seal.fill" : "checkmark.seal"
    }

    private var resultList: some View {
        ScrollView {
            LazyVStack(spacing: 6) {
                ForEach(model.items) { item in
                    row(item)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
    }

    private func row(_ item: MetadataRepairItem) -> some View {
        let matched = item.suggestion.isMatched
        return HStack(alignment: .top, spacing: 11) {
            Button {
                model.toggle(item.id)
            } label: {
                Image(systemName: item.isSelected && matched ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 15))
                    .foregroundStyle(item.isSelected && matched ? VTheme.accent : VTheme.textTertiary)
            }
            .buttonStyle(.plain)
            .disabled(!matched)
            .padding(.top, 2)

            VStack(alignment: .leading, spacing: 4) {
                Text(item.track.title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(VTheme.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text("\(item.track.artist) · \(item.track.albumLabel)")
                    .font(.system(size: 10.5))
                    .foregroundStyle(VTheme.textTertiary)
                    .lineLimit(1)
                HStack(spacing: 4) {
                    ForEach(item.missingLabels, id: \.self) { label in
                        Text(label)
                            .font(.system(size: 9, weight: .medium))
                            .foregroundStyle(VTheme.warning)
                            .padding(.horizontal, 5)
                            .frame(height: 15)
                            .background(Capsule().fill(VTheme.warning.opacity(0.12)))
                    }
                }
            }
            .frame(width: 230, alignment: .leading)

            VStack(alignment: .leading, spacing: 4) {
                Text(matched ? item.suggestedFieldsText : item.suggestion.note)
                    .font(.system(size: 11.5, weight: matched ? .medium : .regular))
                    .foregroundStyle(matched ? VTheme.textSecondary : VTheme.textTertiary)
                    .lineLimit(2)
                if matched {
                    HStack(spacing: 6) {
                        Text(item.suggestion.providerName ?? "-")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(VTheme.accent)
                        Text("置信度 \(item.confidenceText)")
                            .font(.system(size: 9.5))
                            .monospacedDigit()
                            .foregroundStyle(item.suggestion.confidence >= 0.8 ? VTheme.textSecondary : VTheme.textTertiary)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(item.isSelected && matched ? VTheme.accentSoft.opacity(0.5) : VTheme.surface.opacity(0.7))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(item.isSelected && matched ? VTheme.accent.opacity(0.28) : VTheme.stroke, lineWidth: 1)
        )
        .opacity(matched ? 1 : 0.66)
    }

    private var footer: some View {
        HStack(spacing: 10) {
            switch model.phase {
            case .idle:
                Text("尚未开始扫描")
                    .font(.system(size: 11.5))
                    .foregroundStyle(VTheme.textTertiary)
                Spacer()
                Button("开始扫描") { model.start() }
                    .buttonStyle(AccentButtonStyle())
            case .scanning:
                Text("分析中… 已发现 \(model.items.count) 首候选")
                    .font(.system(size: 11))
                    .foregroundStyle(VTheme.textTertiary)
                Spacer()
                Button("取消扫描") { model.cancelScan() }
                    .buttonStyle(AccentButtonStyle(prominent: false))
            case .ready:
                Text("已选 \(model.selectedCount) 首 · 可整理 \(model.matchedCount) 首")
                    .font(.system(size: 11.5))
                    .foregroundStyle(VTheme.textSecondary)
                Button("全选") { model.selectAll(true) }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(VTheme.accent)
                Button("全不选") { model.selectAll(false) }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(VTheme.textTertiary)
                Spacer()
                Button("重新扫描") { model.start() }
                    .buttonStyle(AccentButtonStyle(prominent: false))
                Button("应用 \(model.selectedCount) 首") { model.applySelected() }
                    .buttonStyle(AccentButtonStyle())
                    .disabled(model.selectedCount == 0)
            case .applying:
                Text("写入中 \(model.applyDone) / \(model.applyTotal)，可切换到其它页面，完成后会自动刷新音乐库")
                    .font(.system(size: 11.5))
                    .monospacedDigit()
                    .foregroundStyle(VTheme.textSecondary)
                Spacer()
            case .finished:
                Text(model.finishNote)
                    .font(.system(size: 11))
                    .foregroundStyle(VTheme.textTertiary)
                    .lineLimit(2)
                Spacer()
                Button("重新扫描") { model.start() }
                    .buttonStyle(AccentButtonStyle(prominent: false))
                Button("返回音乐库") { onDone() }
                    .buttonStyle(AccentButtonStyle())
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 13)
    }
}
