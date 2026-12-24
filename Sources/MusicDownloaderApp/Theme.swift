import SwiftUI
import AppKit
import MusicCore

extension Color {
    init(hex: UInt32, alpha: Double = 1.0) {
        let red = Double((hex >> 16) & 0xFF) / 255.0
        let green = Double((hex >> 8) & 0xFF) / 255.0
        let blue = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: red, green: green, blue: blue, opacity: alpha)
    }
}

enum VTheme {
    static let background = Color(hex: 0x08090D)
    static let surface = Color(hex: 0x111319)
    static let surfaceRaised = Color(hex: 0x171A22)
    static let surfaceHover = Color(hex: 0x1E222C)
    static let stroke = Color.white.opacity(0.08)
    static let strokeStrong = Color.white.opacity(0.14)
    static let textPrimary = Color(hex: 0xF4F6F9)
    static let textSecondary = Color(hex: 0x9AA1AE)
    static let textTertiary = Color(hex: 0x656C79)
    static let accent = Color(hex: 0x5FE0CE)
    static let accentDeep = Color(hex: 0x2BB8A8)
    static let accentSoft = Color(hex: 0x5FE0CE, alpha: 0.14)
    static let violet = Color(hex: 0x8B7CF6)
    static let danger = Color(hex: 0xFF7A7A)
    static let warning = Color(hex: 0xF2C14E)

    static let pageGradient = LinearGradient(
        colors: [Color(hex: 0x111318), background],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let accentGradient = LinearGradient(
        colors: [Color(hex: 0x6FE7D6), Color(hex: 0x3FC2B2)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )
}

enum AppLogo {
    static let image: NSImage? = {
        if let url = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
           let image = NSImage(contentsOf: url) {
            return image
        }
        return NSApplication.shared.applicationIconImage
    }()
}

struct AppLogoMark: View {
    var size: CGFloat = 44

    var body: some View {
        Group {
            if let image = AppLogo.image {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                        .fill(VTheme.accentGradient)
                    Image(systemName: "music.note")
                        .font(.system(size: size * 0.43, weight: .bold))
                        .foregroundStyle(Color(hex: 0x04211E))
                }
            }
        }
        .frame(width: size, height: size)
        .shadow(color: VTheme.accent.opacity(0.32), radius: size * 0.36, y: size * 0.14)
    }
}

struct VIPBadge: View {
    var body: some View {
        Text("VIP")
            .font(.system(size: 8, weight: .heavy, design: .rounded))
            .tracking(0.3)
            .foregroundStyle(VTheme.warning)
            .padding(.horizontal, 4)
            .frame(height: 14)
            .background(Capsule().fill(VTheme.warning.opacity(0.15)))
            .overlay(Capsule().stroke(VTheme.warning.opacity(0.38), lineWidth: 0.5))
            .help("会员专享")
    }
}

struct PreviewBadge: View {
    var body: some View {
        Text("试听")
            .font(.system(size: 8, weight: .heavy, design: .rounded))
            .tracking(0.3)
            .foregroundStyle(VTheme.warning)
            .padding(.horizontal, 4)
            .frame(height: 14)
            .background(Capsule().fill(VTheme.warning.opacity(0.15)))
            .overlay(Capsule().stroke(VTheme.warning.opacity(0.38), lineWidth: 0.5))
            .help("该音源只提供约 30 秒试听片段，下载时自动换源可获取整曲")
    }
}

struct PlaybackQualityBadge: View {
    let isPreview: Bool
    let source: MusicSource

    var body: some View {
        Text(isPreview ? "试听" : (source == .qishui ? "完整" : "完整 · \(source.shortName)"))
            .font(.system(size: 8, weight: .semibold, design: .rounded))
            .tracking(0.2)
            .foregroundStyle(isPreview ? VTheme.warning : VTheme.textSecondary)
            .padding(.horizontal, 5)
            .frame(height: 14)
            .background(Capsule().fill(isPreview ? VTheme.warning.opacity(0.15) : Color.white.opacity(0.06)))
            .overlay(Capsule().stroke(isPreview ? VTheme.warning.opacity(0.38) : VTheme.stroke, lineWidth: 0.5))
            .help(isPreview ? "\(source.displayName)试听片段" : "\(source.displayName)完整音频")
    }
}

struct LiveBadge: View {
    var body: some View {
        HStack(spacing: 4) {
            Circle()
                .fill(VTheme.danger)
                .frame(width: 5, height: 5)
            Text("直播")
                .font(.system(size: 8, weight: .semibold, design: .rounded))
                .tracking(0.2)
                .foregroundStyle(VTheme.danger)
        }
        .padding(.horizontal, 6)
        .frame(height: 14)
        .background(Capsule().fill(VTheme.danger.opacity(0.14)))
        .overlay(Capsule().stroke(VTheme.danger.opacity(0.34), lineWidth: 0.5))
        .help("实时直播流")
    }
}

struct GlassCard<Content: View>: View {
    var padding: CGFloat = 20
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(VTheme.surface.opacity(0.86))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .stroke(VTheme.stroke, lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.22), radius: 18, x: 0, y: 8)
    }
}

struct AccentButtonStyle: ButtonStyle {
    var prominent: Bool = true

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12.5, weight: .semibold))
            .foregroundStyle(prominent ? Color(hex: 0x04211E) : VTheme.textPrimary)
            .padding(.horizontal, 16)
            .frame(height: 34)
            .background {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(prominent ? AnyShapeStyle(VTheme.accentGradient) : AnyShapeStyle(VTheme.surfaceRaised))
            }
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(prominent ? Color.clear : VTheme.stroke, lineWidth: 1)
            )
            .opacity(configuration.isPressed ? 0.82 : 1)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct PlainIconButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(VTheme.textSecondary)
            .frame(width: 30, height: 30)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(configuration.isPressed ? VTheme.surfaceHover : Color.clear)
            )
            .contentShape(Rectangle())
    }
}

struct SourceChipStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            HStack(spacing: 7) {
                Image(systemName: configuration.isOn ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 12.5))
                    .foregroundStyle(configuration.isOn ? VTheme.accent : VTheme.textTertiary)
                configuration.label
                    .font(.system(size: 12.5, weight: configuration.isOn ? .semibold : .regular))
                    .foregroundStyle(configuration.isOn ? VTheme.textPrimary : VTheme.textSecondary)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .padding(.horizontal, 13)
            .frame(height: 32)
            .background(
                Capsule()
                    .fill(configuration.isOn ? VTheme.accentSoft : VTheme.surfaceRaised.opacity(0.7))
            )
            .overlay(
                Capsule()
                    .stroke(configuration.isOn ? VTheme.accent.opacity(0.5) : VTheme.stroke, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }
}

struct CoverArtView: View {
    var url: URL?
    var image: NSImage?
    var size: CGFloat
    var radius: CGFloat = 10

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFill()
            } else if let url {
                AsyncImage(url: CoverArt.highRes(url)) { phase in
                    switch phase {
                    case .success(let loaded):
                        loaded.resizable().scaledToFill()
                    default:
                        placeholder
                    }
                }
            } else {
                placeholder
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .stroke(Color.white.opacity(0.08), lineWidth: 1)
        )
    }

    private var placeholder: some View {
        ZStack {
            LinearGradient(
                colors: [Color(hex: 0x1D2230), Color(hex: 0x12151C)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Image(systemName: "music.note")
                .font(.system(size: max(12, size * 0.28), weight: .light))
                .foregroundStyle(Color.white.opacity(0.28))
        }
    }
}

struct AmbientBackground: View {
    var body: some View {
        ZStack {
            VTheme.pageGradient
            RadialGradient(
                colors: [VTheme.accent.opacity(0.06), .clear],
                center: .topTrailing,
                startRadius: 40,
                endRadius: 620
            )
        }
        .ignoresSafeArea()
    }
}

struct WaveformProgress: View {
    var progress: Double
    var isPlaying: Bool = false
    var duration: Double = 0
    var spectrum: [Double] = []
    var pulse: Double = 0
    var liveSpectrum: (() -> (bands: [Double], level: Double))?
    var liveProgress: (() -> Double)?
    var onSeek: (Double) -> Void

    @State private var scrubFraction: Double?

    var body: some View {
        GeometryReader { proxy in
            let width = max(proxy.size.width, 1)

            ZStack(alignment: .topLeading) {
                WaveformLayerView(
                    isPlaying: isPlaying,
                    progress: progress,
                    spectrum: spectrum,
                    pulse: pulse,
                    liveSpectrum: liveSpectrum,
                    liveProgress: liveProgress,
                    scrubFraction: scrubFraction
                )

                Color.clear
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                scrubFraction = min(1, max(0, value.location.x / width))
                            }
                            .onEnded { value in
                                let fraction = min(1, max(0, value.location.x / width))
                                scrubFraction = nil
                                onSeek(fraction)
                            }
                    )

                if let scrub = scrubFraction, duration > 0 {
                    Text(formatTime(scrub * duration))
                        .font(.system(size: 10, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(VTheme.textPrimary)
                        .padding(.horizontal, 7)
                        .frame(height: 18)
                        .background(Capsule().fill(VTheme.surfaceRaised))
                        .overlay(Capsule().stroke(VTheme.strokeStrong, lineWidth: 0.5))
                        .position(x: min(max(CGFloat(scrub) * width, 30), max(width - 30, 30)), y: 9)
                        .allowsHitTesting(false)
                }
            }
        }
    }
}

struct PlaybackWaveform: View {
    @EnvironmentObject private var player: PlayerService

    var body: some View {
        WaveformProgress(
            progress: 0,
            isPlaying: player.isPlaying,
            duration: player.duration,
            liveSpectrum: { player.currentSpectrum() },
            liveProgress: { player.progress }
        ) { player.seek(toFraction: $0) }
    }
}

struct PlaybackTimeText: View {
    @EnvironmentObject private var player: PlayerService
    var showsDuration: Bool = false
    var fontSize: CGFloat = 10

    var body: some View {
        Text(formatTime(showsDuration ? player.duration : player.currentTime))
            .font(.system(size: fontSize))
            .monospacedDigit()
            .foregroundStyle(VTheme.textTertiary)
    }
}

func formatTime(_ seconds: Double) -> String {
    guard seconds.isFinite, seconds >= 0 else { return "0:00" }
    let total = Int(seconds.rounded())
    return String(format: "%d:%02d", total / 60, total % 60)
}
