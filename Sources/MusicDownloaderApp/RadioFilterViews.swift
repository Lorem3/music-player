import AppKit
import SwiftUI
import MusicCore

enum RadioFilterLayout {
    static let width: CGFloat = 218
    static let popoverListHeight: CGFloat = 326
}

struct RadioFilterList<Content: View>: View {
    let maxHeight: CGFloat
    @ViewBuilder let content: () -> Content
    @State private var fadeHeight: CGFloat = 0

    var body: some View {
        ScrollView {
            content()
                .onGeometryChange(for: CGFloat.self) { geometry in
                    let viewport: NamedCoordinateSpace = .scrollView(axis: .vertical)
                    guard let bounds = geometry.bounds(of: viewport) else { return 0 }
                    let remaining = geometry.frame(in: viewport).maxY - bounds.height
                    return min(22, max(0, remaining))
                } action: { fadeHeight = $0 }
        }
        .scrollIndicators(.never)
        .frame(maxHeight: maxHeight)
        .mask {
            VStack(spacing: 0) {
                Rectangle()
                if fadeHeight > 0 {
                    LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                        .frame(height: fadeHeight)
                }
            }
        }
    }
}

struct RadioGenrePicker: View {
    let genres: [InternetRadioGenre]
    let counts: [String: Int]
    let total: Int
    @Binding var selection: Set<String>
    var orbital = false
    var onChoose: (() -> Void)?

    var body: some View {
        let ranked = genres.enumerated().sorted { lhs, rhs in
            let left = counts[lhs.element.id, default: 0]
            let right = counts[rhs.element.id, default: 0]
            return left == right ? lhs.offset < rhs.offset : left > right
        }.map(\.element)

        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text("分类").font(.system(size: 13, weight: .semibold)).foregroundStyle(VTheme.textPrimary)
                Spacer()
                Text("按匹配电台数排序").font(.system(size: 10)).foregroundStyle(VTheme.textSecondary)
            }
            RadioFilterList(maxHeight: min(orbital ? .infinity : RadioFilterLayout.popoverListHeight,
                                           CGFloat((ranked.count + 1) * 37 - 4))) {
                LazyVStack(spacing: 4) {
                    choice("全部分类", symbol: "square.grid.2x2", count: total, selected: selection.isEmpty) { selection = [] }
                    ForEach(ranked) { genre in
                        let count = counts[genre.id, default: 0]
                        let selected = selection.contains(genre.id)
                        choice(genre.title, symbol: genre.symbol, count: count, selected: selected) {
                            if selected { selection.remove(genre.id) } else { selection.insert(genre.id) }
                        }
                        .disabled(count == 0 && !selected)
                    }
                }
            }
        }
    }

    private func choice(_ title: String, symbol: String, count: Int, selected: Bool,
                        action: @escaping () -> Void) -> some View {
        Button {
            action()
            onChoose?()
        } label: {
            HStack(spacing: 6) {
                if orbital {
                    RadioOrbitNode(selected: selected, size: 15)
                } else {
                    Image(systemName: selected ? "checkmark.circle.fill" : symbol)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(selected ? VTheme.accent : Color(hex: 0x91A5C4))
                        .frame(width: 15)
                }
                Text(title)
                    .font(.system(size: 11.5, weight: selected ? .semibold : .medium))
                    .foregroundStyle(VTheme.textPrimary)
                    .lineLimit(1)
                Spacer(minLength: 2)
                RadioFacetCount(count: count, selected: selected)
            }
            .padding(.horizontal, 8)
            .frame(height: 33)
            .background(orbital ? .clear : (selected ? VTheme.accentSoft : Color.white.opacity(0.047)),
                        in: RoundedRectangle(cornerRadius: 7))
            .contentShape(Rectangle())
        }
        .buttonStyle(RadioOrbitRowStyle(selected: selected, orbital: orbital))
        .opacity(count == 0 && !selected ? 0.53 : 1)
        .accessibilityLabel("\(title)，\(count.formatted()) 个电台")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct RadioRegionPanel: View {
    let regions: [InternetRadioCatalog.Region]
    let counts: [String: Int]
    let total: Int
    let selection: String?
    var orbital = false
    var back: (() -> Void)?
    let select: (String?) -> Void

    @State private var query = ""
    @FocusState private var searchFocused: Bool

    var body: some View {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let ranked = regions.enumerated().filter { $0.element.matches(term) }.sorted { lhs, rhs in
            if !term.isEmpty {
                let leftExact = lhs.element.id.caseInsensitiveCompare(term) == .orderedSame
                let rightExact = rhs.element.id.caseInsensitiveCompare(term) == .orderedSame
                if leftExact != rightExact { return leftExact }
            }
            let left = counts[lhs.element.id, default: 0]
            let right = counts[rhs.element.id, default: 0]
            return left == right ? lhs.offset < rhs.offset : left > right
        }.map(\.element)
        let featured = term.isEmpty ? Array(ranked.prefix(6).filter { counts[$0.id, default: 0] > 0 }) : []
        let remaining = ranked.dropFirst(featured.count)

        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 8) {
                if let back {
                    Button(action: back) { Image(systemName: "chevron.left") }
                        .buttonStyle(RadioOverlayButtonStyle(compact: true))
                        .accessibilityLabel("返回筛选")
                }
                Text("国家")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(VTheme.textPrimary)
                Spacer()
                Text("按匹配电台数排序")
                    .font(.system(size: 10))
                    .foregroundStyle(VTheme.textSecondary)
            }

            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(searchFocused ? VTheme.accent : VTheme.textSecondary)
                TextField("搜索国家名称或代码", text: $query)
                    .textFieldStyle(.plain)
                    .focused($searchFocused)
                    .onSubmit {
                        if !term.isEmpty, let first = ranked.first { select(first.id) }
                    }
                    .accessibilityLabel("搜索国家")
                if !query.isEmpty {
                    Button { query = ""; searchFocused = true } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(VTheme.textSecondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("清除国家搜索")
                }
            }
            .font(.system(size: 12))
            .padding(.horizontal, 9)
            .frame(height: 34)
            .background {
                if !orbital {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(VTheme.surfaceRaised.opacity(0.76))
                        .overlay {
                            RoundedRectangle(cornerRadius: 8)
                                .strokeBorder(searchFocused ? VTheme.accent.opacity(0.40) : VTheme.stroke)
                        }
                }
            }
            .overlay(alignment: .bottom) {
                if orbital {
                    LinearGradient(colors: [Color(hex: 0x8DE9DD, alpha: searchFocused ? 0.71 : 0.31), .clear],
                                   startPoint: .leading, endPoint: .trailing)
                        .frame(height: 1)
                        .allowsHitTesting(false)
                }
            }

            if ranked.isEmpty && !term.isEmpty {
                Text("没有匹配的国家")
                    .font(.system(size: 12))
                    .foregroundStyle(VTheme.textSecondary)
                    .frame(maxWidth: .infinity, minHeight: 70)
            } else {
                let contentHeight = CGFloat(ranked.count * 34 + (term.isEmpty ? 72 : -3))
                RadioFilterList(maxHeight: min(orbital ? .infinity : RadioFilterLayout.popoverListHeight,
                                               contentHeight)) {
                    LazyVStack(alignment: .leading, spacing: 3) {
                        if term.isEmpty { regionRow("全球", code: nil, count: total) }
                        if !featured.isEmpty {
                            countryHeading("热门国家")
                            ForEach(featured) { region in
                                regionRow(region.title, code: region.id, count: counts[region.id, default: 0])
                            }
                        }
                        if term.isEmpty && !remaining.isEmpty { countryHeading("更多国家") }
                        ForEach(remaining) { region in
                            regionRow(region.title, code: region.id, count: counts[region.id, default: 0])
                        }
                    }
                }
                .id(term)
            }
        }
        .padding(.vertical, 14)
        .padding(.leading, orbital ? 24 : 14)
        .padding(.trailing, 14)
        .frame(width: RadioFilterLayout.width)
    }

    private func countryHeading(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(VTheme.textSecondary)
            .padding(.top, 3)
    }

    private func regionRow(_ title: String, code: String?, count: Int) -> some View {
        let selected = selection == code
        return Button { select(code) } label: {
            HStack(spacing: 7) {
                if orbital { RadioOrbitNode(selected: selected, size: 12) }
                if let code, code.utf8.count == 2, code.utf8.allSatisfy({ (65...90).contains($0) }) {
                    let flag = code.unicodeScalars.compactMap { UnicodeScalar(127397 + $0.value) }
                    Text(String(String.UnicodeScalarView(flag)))
                        .font(.system(size: 13))
                        .frame(width: 17)
                        .accessibilityHidden(true)
                } else {
                    Image(systemName: "globe")
                        .font(.system(size: 11))
                        .foregroundStyle(VTheme.accent)
                        .frame(width: 17)
                        .accessibilityHidden(true)
                }
                Text(title)
                    .font(.system(size: 12, weight: selected ? .semibold : .medium))
                    .foregroundStyle(VTheme.textPrimary)
                    .lineLimit(1)
                Spacer(minLength: 3)
                if selected && !orbital {
                    Image(systemName: "checkmark")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(VTheme.accent)
                }
                RadioFacetCount(count: count, selected: selected)
            }
            .padding(.horizontal, 8)
            .frame(height: 31)
            .background(orbital ? .clear : (selected ? VTheme.accentSoft : Color.white.opacity(0.042)),
                        in: RoundedRectangle(cornerRadius: 7))
            .contentShape(Rectangle())
        }
        .buttonStyle(RadioOrbitRowStyle(selected: selected, orbital: orbital))
        .accessibilityLabel("\(title)，\(count.formatted()) 个电台")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct RadioOrbitNode: View {
    let selected: Bool
    var size: CGFloat = 17

    var body: some View {
        let color = Color(hex: selected ? 0xFFD79B : 0x88BFBF)
        ZStack {
            Ellipse()
                .strokeBorder(color.opacity(selected ? 0.58 : 0.31), lineWidth: 0.75)
                .frame(width: size, height: size * 0.50)
                .rotationEffect(.degrees(-29))
            Circle()
                .fill(color.opacity(selected ? 1 : 0.72))
                .frame(width: selected ? size * 0.29 : size * 0.18,
                       height: selected ? size * 0.29 : size * 0.18)
                .shadow(color: color.opacity(selected ? 0.9 : 0), radius: 5)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

struct RadioFilterPlanet: View {
    enum Kind {
        case galaxy, saturn, sun, moon, earth

        var radius: CGFloat {
            switch self {
            case .galaxy: return 8.6
            case .saturn: return 5.5
            case .sun: return 5.6
            case .moon: return 7.7
            case .earth: return 7.4
            }
        }
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let kind: Kind
    let selected: Bool

    var body: some View {
        Canvas { context, size in
            let radius = kind.radius
            let tilt = -CGFloat.pi / 9
            let axisX = cos(tilt)
            let axisY = sin(tilt)
            let color = Color(hex: selected ? 0xF4F8FF : 0xBFCFDB)

            func particle(_ x: CGFloat, _ y: CGFloat, diameter: CGFloat, opacity: CGFloat, tint: Color? = nil) {
                let centerX = size.width / 2 + x * axisX - y * axisY
                let centerY = size.height / 2 + x * axisY + y * axisX
                let bounds = CGRect(x: centerX - diameter / 2, y: centerY - diameter / 2,
                                    width: diameter, height: diameter)
                context.fill(Path(ellipseIn: bounds), with: .color((tint ?? color).opacity(opacity)))
            }

            if kind == .galaxy {
                for arm in 0..<2 {
                    for index in 0..<23 {
                        let progress = CGFloat(index) / 22
                        let angle = progress * 4.5 + CGFloat(arm) * .pi
                        let distance = 0.8 + (radius - 0.8) * progress
                        let x = cos(angle) * distance
                        let y = sin(angle) * distance * 0.72
                        particle(x, y, diameter: 1.08 - progress * 0.40, opacity: 0.96 - progress * 0.49)
                        if index.isMultiple(of: 2) {
                            particle(x + sin(angle) * 1.15, y - cos(angle) * 1.15,
                                     diameter: 0.6, opacity: 0.47 - progress * 0.24)
                        }
                    }
                }
                particle(0, 0, diameter: 1.8, opacity: 1)
                return
            }

            if kind == .sun {
                for index in 0..<8 {
                    let angle = CGFloat(index) * .pi / 4
                    particle(cos(angle) * 7.1, sin(angle) * 7.1, diameter: 0.92, opacity: 0.83)
                    particle(cos(angle) * 9.0, sin(angle) * 9.0, diameter: 0.72, opacity: 0.56)
                }
            }

            if kind == .saturn {
                for ring in [CGFloat(8.0), 9.5] {
                    for index in 0..<48 {
                        let angle = CGFloat(index) * .pi / 24
                        let x = cos(angle) * ring
                        let y = sin(angle) * ring * 0.35
                        if y < 0 && hypot(x, y) < radius + 0.3 { continue }
                        particle(x, y, diameter: 0.71, opacity: y < 0 ? 0.47 : 0.87)
                    }
                }
            }

            // Sample the visible hemisphere with a Fibonacci spiral so the points stay evenly spaced.
            let count = Int(radius * radius * 3.6)
            let goldenAngle = CGFloat.pi * (3 - sqrt(5.0))
            let landTint = Color(hex: selected ? 0xAAE8D3 : 0x8DCAB9)
            for index in 0..<count {
                let y = 1 - 2 * (CGFloat(index) + 0.5) / CGFloat(count)
                let angle = CGFloat(index) * goldenAngle
                let latitudeRadius = sqrt(1 - y * y)
                let z = sin(angle) * latitudeRadius
                if z <= 0 { continue }

                let x = cos(angle) * latitudeRadius
                if kind == .moon && hypot(x - 0.44, y + 0.14) < 0.96 { continue }

                let light = max(0, min(1, 0.80 * z - 0.46 * x - 0.38 * y))
                let isLand = kind == .earth && sin(x * 8 + y * 3) + cos(y * 9 - z * 3) > 0.25
                let brightness = kind == .earth && !isLand ? 0.65 : 1.0
                particle(x * radius, y * radius,
                         diameter: 0.68 + light * 0.47, opacity: (0.35 + light * 0.65) * brightness,
                         tint: isLand ? landTint : nil)
            }
        }
        .frame(width: 20, height: 20)
        .scaleEffect(selected ? 1.24 : 1)
        .animation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.65), value: selected)
        .opacity(selected ? 1 : 0.83)
        .accessibilityHidden(true)
    }
}

struct RadioFilterOrbitLayout: Layout {
    static let height: CGFloat = 100
    static let trackHeight: CGFloat = 58
    static let trackInset: CGFloat = 18

    var position: CGFloat

    var animatableData: CGFloat {
        get { position }
        set { position = newValue }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        CGSize(width: proposal.width ?? RadioFilterLayout.width, height: Self.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let radiusX = max(0, bounds.width / 2 - Self.trackInset)
        let radiusY = Self.trackHeight / 2
        let angleStep = 2 * CGFloat.pi / CGFloat(subviews.count)
        for (index, tab) in subviews.enumerated() {
            let angle = (CGFloat(index) - position) * angleStep
            let point = CGPoint(x: bounds.midX + sin(angle) * radiusX,
                                y: bounds.midY - cos(angle) * radiusY)
            tab.place(at: point, anchor: .center, proposal: .unspecified)
        }
    }
}

struct RadioFilterOrbitScroll: NSViewRepresentable {
    enum Movement {
        case drag(CGFloat), end, step(Int)
    }

    var onScroll: (Movement) -> Void

    func makeNSView(context: Context) -> ScrollView { ScrollView() }

    func updateNSView(_ nsView: ScrollView, context: Context) { nsView.onScroll = onScroll }

    static func dismantleNSView(_ nsView: ScrollView, coordinator: ()) { nsView.stopMonitoring() }

    final class ScrollView: NSView {
        var onScroll: ((Movement) -> Void)?
        private var monitor: Any?
        private var tracking = false

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stopMonitoring()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                guard let self else { return event }
                return handleScroll(event)
            }
        }

        func stopMonitoring() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            tracking = false
        }

        private func handleScroll(_ event: NSEvent) -> NSEvent? {
            guard event.window === window else { return event }
            if tracking && (event.phase.contains(.ended) || event.phase.contains(.cancelled)) {
                tracking = false
                onScroll?(.end)
                return nil
            }

            let horizontal = abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY)
            guard horizontal, tracking || bounds.contains(convert(event.locationInWindow, from: nil)) else {
                return event
            }
            guard event.momentumPhase.isEmpty else { return nil }
            if event.phase.isEmpty {
                onScroll?(.step(event.scrollingDeltaX > 0 ? -1 : 1))
            } else {
                tracking = true
                onScroll?(.drag(event.scrollingDeltaX))
            }
            return nil
        }
    }
}

struct RadioOrbitRowStyle: ButtonStyle {
    let selected: Bool
    var orbital = true

    func makeBody(configuration: Configuration) -> some View {
        Row(configuration: configuration, selected: selected, orbital: orbital)
    }

    private struct Row: View {
        let configuration: Configuration
        let selected: Bool
        let orbital: Bool
        @Environment(\.isFocused) private var focused
        @State private var hovering = false

        var body: some View {
            configuration.label
                .background {
                    if orbital {
                        let opacity = focused || configuration.isPressed ? 0.24 : (hovering || selected ? 0.13 : 0)
                        let glow = Color(hex: selected ? 0xFFCD8E : 0x84E6DB, alpha: opacity)
                        LinearGradient(stops: [
                            .init(color: .clear, location: 0),
                            .init(color: glow, location: 0.13),
                            .init(color: glow.opacity(0.55), location: 0.54),
                            .init(color: .clear, location: 1)
                        ], startPoint: .leading, endPoint: .trailing)
                        .mask {
                            LinearGradient(colors: [.clear, .black, .black, .clear],
                                           startPoint: .top, endPoint: .bottom)
                        }
                    }
                }
                .opacity(configuration.isPressed && !orbital ? 0.7 : 1)
                .onHover { hovering = $0 }
        }
    }
}

struct RadioFilterAtmosphere: View {
    var body: some View {
        ZStack {
            RadialGradient(stops: [
                .init(color: Color(hex: 0x08151D, alpha: 0.99), location: 0),
                .init(color: Color(hex: 0x08121C, alpha: 0.94), location: 0.61),
                .init(color: Color(hex: 0x091319, alpha: 0.44), location: 0.89),
                .init(color: .clear, location: 1)
            ], center: UnitPoint(x: 0.56, y: 0.48), startRadius: 76, endRadius: 282)
            .mask(edgeFade(from: .top, to: .bottom))
            .mask(edgeFade(from: .leading, to: .trailing))
            .padding(-15)
            Canvas { context, size in
                let railHeight = max(1, size.height - 21)
                func point(_ progress: Double, inset: Double = 0) -> CGPoint {
                    CGPoint(x: 12 + 17 * pow(progress - 0.47, 2) + inset, y: 10 + railHeight * progress)
                }
                for index in 0..<3 {
                    let inset = Double(index) * -5
                    let orbit = Path { path in
                        path.move(to: point(0, inset: inset))
                        for sample in 1...28 { path.addLine(to: point(Double(sample) / 28, inset: inset)) }
                    }
                    context.stroke(orbit, with: .linearGradient(
                        Gradient(colors: [.clear, Color(hex: 0x8BE7D7, alpha: index == 0 ? 0.55 : 0.17), .clear]),
                        startPoint: point(0), endPoint: point(1)
                    ), style: StrokeStyle(lineWidth: index == 0 ? 1.05 : 0.65, dash: index == 0 ? [1.4, 3.7] : []))
                }
                for index in 1..<12 {
                    let anchor = point(Double(index) / 12)
                    let tick = Path { path in
                        path.move(to: CGPoint(x: anchor.x - 2, y: anchor.y))
                        path.addLine(to: CGPoint(x: anchor.x + (index % 3 == 0 ? 5 : 2), y: anchor.y))
                    }
                    context.stroke(tick, with: .color(Color(hex: 0xA1D9D4, alpha: 0.34)), lineWidth: 0.75)
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func edgeFade(from start: UnitPoint, to end: UnitPoint) -> LinearGradient {
        LinearGradient(stops: [
            .init(color: .clear, location: 0),
            .init(color: .black, location: 0.07),
            .init(color: .black, location: 0.92),
            .init(color: .clear, location: 1)
        ], startPoint: start, endPoint: end)
    }
}

struct RadioFacetCount: View {
    let count: Int
    var selected = false

    var body: some View {
        Text(count.formatted())
            .font(.system(size: 10, weight: .medium, design: .monospaced))
            .foregroundStyle(selected ? VTheme.accent : VTheme.textSecondary)
            .fixedSize()
    }
}
