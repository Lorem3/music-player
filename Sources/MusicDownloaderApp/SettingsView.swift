import SwiftUI
import AppKit
import MusicCore

struct SettingsView: View {
    @EnvironmentObject private var vm: AppViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var qishuiDraft = ""
    @State private var qishuiMessage: String?
    @State private var qishuiMessageIsError = false
    @State private var qishuiAutoSync = QishuiCookieSync.isAutoSyncEnabled
    @State private var proxySummary = NetworkDiagnostics.summary()

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("设置")
                        .font(.system(size: 18, weight: .bold, design: .rounded))
                        .foregroundStyle(VTheme.textPrimary)
                    Text("音源、下载与播放偏好")
                        .font(.system(size: 11))
                        .foregroundStyle(VTheme.textTertiary)
                }
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(VTheme.textSecondary)
                        .frame(width: 28, height: 28)
                        .background(Circle().fill(Color.white.opacity(0.07)))
                }
                .buttonStyle(.plain)
            }
            .padding(20)

            Rectangle().fill(VTheme.stroke).frame(height: 1)

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    sectionLabel("音源")

                    GlassCard(padding: 16) {
                        VStack(alignment: .leading, spacing: 16) {
                            ForEach(SourceGroup.allCases) { group in
                                VStack(alignment: .leading, spacing: 8) {
                                    HStack(spacing: 7) {
                                        Image(systemName: group.icon)
                                            .font(.system(size: 10, weight: .semibold))
                                            .foregroundStyle(VTheme.accent)
                                        Text(group.title)
                                            .font(.system(size: 11.5, weight: .semibold))
                                            .foregroundStyle(VTheme.textPrimary)
                                        Text(group.subtitle)
                                            .font(.system(size: 9.5))
                                            .foregroundStyle(VTheme.textTertiary)
                                        Spacer()
                                        Button(vm.isSourceGroupFullyEnabled(group) ? "清空" : "全选") {
                                            vm.setSourceGroup(group, enabled: !vm.isSourceGroupFullyEnabled(group))
                                        }
                                        .buttonStyle(.plain)
                                        .font(.system(size: 10, weight: .medium))
                                        .foregroundStyle(VTheme.textSecondary)
                                    }
                                    LazyVGrid(
                                        columns: [GridItem(.adaptive(minimum: 150), spacing: 8)],
                                        alignment: .leading,
                                        spacing: 8
                                    ) {
                                        ForEach(SourceCatalog.sources(in: group)) { source in
                                            Toggle(source.displayName, isOn: sourceBinding(source))
                                                .toggleStyle(SourceChipStyle())
                                        }
                                    }
                                }
                            }
                            Text("搜索结果上方的音源标签只搜单个源（默认酷狗），切到「全部」才并发搜索已启用音源；榜单、电台、歌单导入与换源仍使用全部已启用音源，歌曲搜索至少需要启用一个。默认只开启酷我、酷狗与 Audius，其余源按需启用可减少等待。「聚合与视频」里的站点依赖第三方接口，可能随时失效；Apple Music 只提供试听片段。Spotify 搜索与咪咕加密响应需要自行配置授权信息，详见使用说明。")
                                .font(.system(size: 10.5))
                                .foregroundStyle(VTheme.textTertiary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    sectionLabel("下载")

                    GlassCard(padding: 16) {
                        VStack(alignment: .leading, spacing: 14) {
                            HStack {
                                Text("保存目录")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(VTheme.textPrimary)
                                Spacer()
                                Button("浏览…") { vm.chooseSaveDirectory() }
                                    .buttonStyle(AccentButtonStyle(prominent: false))
                                Button("打开") { vm.revealSaveDirectory() }
                                    .buttonStyle(AccentButtonStyle(prominent: false))
                            }
                            Text(vm.saveDirectory.path)
                                .font(.system(size: 11))
                                .foregroundStyle(VTheme.textSecondary)
                                .lineLimit(2)
                                .truncationMode(.middle)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 8)
                                .background(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(VTheme.surfaceRaised)
                                )

                            Divider().overlay(VTheme.stroke)

                            HStack {
                                Text("每个音乐源获取数量")
                                    .font(.system(size: 12))
                                    .foregroundStyle(VTheme.textSecondary)
                                Spacer()
                                Stepper(value: $vm.perSourceLimit, in: 1...100) {
                                    Text("\(vm.perSourceLimit) 首")
                                        .font(.system(size: 12, weight: .medium))
                                        .monospacedDigit()
                                        .foregroundStyle(VTheme.textPrimary)
                                        .frame(width: 50, alignment: .leading)
                                }
                                .fixedSize()
                            }

                            Divider().overlay(VTheme.stroke)

                            toggleRow("下载后自动写入标签与封面", isOn: $vm.autoEmbedTags)
                            toggleRow("嵌入歌词（同时保留 .lrc）", isOn: $vm.embedLyrics)
                                .disabled(!vm.autoEmbedTags)
                                .opacity(vm.autoEmbedTags ? 1 : 0.45)
                            toggleRow("下载或汽水播放不可用时自动换源", isOn: $vm.crossSourceFallback)
                            toggleRow("优先选择无损/高码率", isOn: $vm.preferLossless)

                            HStack(spacing: 8) {
                                Circle()
                                    .fill(MetadataWriter.ffmpegPath() == nil ? Color(hex: 0xE8B04B) : VTheme.accent)
                                    .frame(width: 6, height: 6)
                                Text(MetadataWriter.ffmpegPath() == nil
                                     ? "未检测到 ffmpeg：下载成功但跳过标签写入"
                                     : "已检测到 ffmpeg，可自动写入标签/封面/歌词")
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(VTheme.textTertiary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }

                    sectionLabel("播客")

                    GlassCard(padding: 16) {
                        VStack(alignment: .leading, spacing: 14) {
                            HStack {
                                Text("播客保存目录")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(VTheme.textPrimary)
                                Spacer()
                                Button("浏览…") { vm.choosePodcastDirectory() }
                                    .buttonStyle(AccentButtonStyle(prominent: false))
                                Button("打开") { vm.revealPodcastDirectory() }
                                    .buttonStyle(AccentButtonStyle(prominent: false))
                            }
                            Text(vm.podcastDirectory.path)
                                .font(.system(size: 11))
                                .foregroundStyle(VTheme.textSecondary)
                                .lineLimit(2)
                                .truncationMode(.middle)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 8)
                                .background(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(VTheme.surfaceRaised)
                                )

                            Divider().overlay(VTheme.stroke)

                            toggleRow("启动时自动刷新订阅（6 小时间隔）", isOn: $vm.podcastAutoRefresh)

                            Text("播客使用独立资料库与下载目录，不进入音乐库、不参与榜单/换源。仅接入免登录内容；会员单集会被跳过，不尝试绕过。荔枝、懒人听书搜索接口当前需要登录，可在播客页粘贴 RSS 或目录中的公开节目链接。")
                                .font(.system(size: 10.5))
                                .foregroundStyle(VTheme.textTertiary)
                                .fixedSize(horizontal: false, vertical: true)
                                .lineSpacing(3)
                        }
                    }

                    sectionLabel("汽水音乐")

                    GlassCard(padding: 16) {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack(spacing: 9) {
                                Circle()
                                    .fill(qishuiStatusColor)
                                    .frame(width: 7, height: 7)
                                Text(qishuiStatusText)
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(VTheme.textPrimary)
                                Spacer()
                                if vm.isQishuiChecking {
                                    ProgressView()
                                        .controlSize(.small)
                                        .tint(VTheme.accent)
                                } else if vm.isQishuiConnected && vm.qishuiAccount == nil {
                                    Button("重新校验") {
                                        Task { await vm.refreshQishuiAccount() }
                                    }
                                    .buttonStyle(AccentButtonStyle(prominent: false))
                                }
                            }

                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("自动同步本机汽水音乐登录状态")
                                        .font(.system(size: 12))
                                        .foregroundStyle(VTheme.textSecondary)
                                    Text("读取本机汽水音乐 App 的登录 Cookie，仅保存在本机；遇到会员失效会自动刷新并重试一次。首次使用需在系统设置中为本应用开启「完全磁盘访问权限」")
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(VTheme.textTertiary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                Spacer()
                                Button("立即同步") { syncQishuiFromLocalApp() }
                                    .buttonStyle(AccentButtonStyle(prominent: false))
                                    .disabled(vm.isQishuiChecking)
                                    .help("从本机汽水音乐 App 读取登录状态并校验")
                                Toggle("", isOn: $qishuiAutoSync)
                                    .labelsHidden()
                                    .toggleStyle(.switch)
                                    .controlSize(.small)
                                    .tint(VTheme.accent)
                                    .onChange(of: qishuiAutoSync) { _, newValue in
                                        QishuiCookieSync.setAutoSyncEnabled(newValue)
                                    }
                            }

                            TextField("粘贴汽水音乐 Cookie（包含 sessionid=…）", text: $qishuiDraft)
                                .textFieldStyle(.plain)
                                .font(.system(size: 11))
                                .foregroundStyle(VTheme.textPrimary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 8)
                                .background(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(VTheme.surfaceRaised)
                                )
                                .onSubmit { saveQishuiCookie() }

                            HStack(spacing: 10) {
                                Button("保存并验证") { saveQishuiCookie() }
                                    .buttonStyle(AccentButtonStyle(prominent: true))
                                    .disabled(qishuiDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || vm.isQishuiChecking)
                                if vm.isQishuiConnected {
                                    Button("清除") {
                                        vm.clearQishuiCookie()
                                        qishuiDraft = ""
                                        qishuiMessage = "已清除汽水音乐 Cookie"
                                        qishuiMessageIsError = false
                                    }
                                    .buttonStyle(AccentButtonStyle(prominent: false))
                                }
                                Spacer()
                                if let message = qishuiMessage, !message.isEmpty {
                                    Text(message)
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(qishuiMessageIsError ? Color(hex: 0xF07C7C) : VTheme.accent)
                                        .lineLimit(3)
                                    if qishuiMessageIsError, message.contains("完全磁盘访问权限") {
                                        Button("打开系统设置") { openFullDiskAccessSettings() }
                                            .buttonStyle(AccentButtonStyle(prominent: false))
                                    }
                                }
                            }

                            Text("登录后优先使用你的汽水音乐账号权益。若汽水仅提供试听或音源不可用，开启自动换源后会寻找同一版本的整曲。Cookie 只保存在本机，并用于汽水音乐接口。")
                                .font(.system(size: 10.5))
                                .foregroundStyle(VTheme.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                                .lineSpacing(3)
                        }
                    }
                    .onAppear {
                        Task {
                            if QishuiCookieSync.isAutoSyncEnabled, QishuiCookieSync.hasLocalDatabase {
                                if await vm.syncQishuiFromLocalApp() != nil {
                                    await vm.refreshQishuiAccount()
                                }
                            } else {
                                await vm.refreshQishuiAccount()
                            }
                        }
                    }

                    sectionLabel("网络")

                    GlassCard(padding: 16) {
                        HStack(spacing: 10) {
                            Image(systemName: "network")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(VTheme.accent)
                            VStack(alignment: .leading, spacing: 3) {
                                Text("网络请求自动跟随 macOS 系统代理")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(VTheme.textPrimary)
                                Text(proxySummary)
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(VTheme.textTertiary)
                                    .lineLimit(2)
                            }
                            Spacer()
                            Button("刷新") {
                                proxySummary = NetworkDiagnostics.summary()
                            }
                            .buttonStyle(AccentButtonStyle(prominent: false))
                        }
                    }

                    sectionLabel("关于")

                    GlassCard(padding: 16) {
                        HStack(spacing: 14) {
                            AppLogoMark(size: 48)
                            VStack(alignment: .leading, spacing: 3) {
                                Text("铃豆")
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundStyle(VTheme.textPrimary)
                                Text("多源搜索 · 试听 · 下载 · 本地音乐库")
                                    .font(.system(size: 11))
                                    .foregroundStyle(VTheme.textTertiary)
                            }
                            Spacer()
                            Text("1.0")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(VTheme.textTertiary)
                        }
                    }

                    Text("音乐仅供个人学习与试听，请支持正版。")
                        .font(.system(size: 10))
                        .foregroundStyle(VTheme.textTertiary)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.top, 2)
                }
                .padding(20)
            }
        }
        .frame(width: 540, height: 640)
        .background(VTheme.background)
        .preferredColorScheme(.dark)
    }

    private var qishuiStatusText: String {
        if vm.isQishuiChecking { return "正在校验 Cookie…" }
        if let account = vm.qishuiAccount {
            let name = account.nickname.isEmpty ? "汽水音乐账号" : account.nickname
            return "已连接：\(name) · \(account.isVIP ? "会员" : "非会员")"
        }
        return vm.isQishuiConnected ? "已保存 Cookie，校验未通过" : "未登录"
    }

    private var qishuiStatusColor: Color {
        if let account = vm.qishuiAccount {
            return account.isVIP ? VTheme.accent : Color(hex: 0x7BB8FF)
        }
        return vm.isQishuiConnected ? Color(hex: 0xE8B04B) : VTheme.textTertiary
    }

    private func syncQishuiFromLocalApp() {
        guard !vm.isQishuiChecking else { return }
        qishuiMessage = nil
        Task {
            if let error = await vm.syncQishuiFromLocalApp() {
                qishuiMessage = error
                qishuiMessageIsError = true
            } else {
                qishuiMessage = "已从本机汽水音乐同步并验证登录状态"
                qishuiMessageIsError = false
            }
        }
    }

    private func openFullDiskAccessSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") else { return }
        NSWorkspace.shared.open(url)
    }

    private func saveQishuiCookie() {
        guard !vm.isQishuiChecking else { return }
        let draft = qishuiDraft
        guard !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        qishuiMessage = nil
        Task {
            if let error = await vm.saveQishuiCookie(draft) {
                qishuiMessage = error
                qishuiMessageIsError = true
            } else {
                qishuiDraft = ""
                qishuiMessage = "已保存并验证"
                qishuiMessageIsError = false
            }
        }
    }

    private func sourceBinding(_ source: MusicSource) -> Binding<Bool> {
        Binding(
            get: { vm.sources.contains(source) },
            set: { isOn in
                if isOn {
                    vm.sources.insert(source)
                } else {
                    vm.sources.remove(source)
                }
            }
        )
    }

    private func toggleRow(_ title: String, isOn: Binding<Bool>) -> some View {
        Toggle(title, isOn: isOn)
            .font(.system(size: 12))
            .foregroundStyle(VTheme.textSecondary)
            .toggleStyle(.switch)
            .controlSize(.small)
            .tint(VTheme.accent)
    }

    private func sectionLabel(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .semibold))
            .tracking(1.8)
            .foregroundStyle(VTheme.textTertiary)
            .padding(.leading, 2)
    }
}
