import AppKit
import MusicCore
import simd
import SwiftUI

struct RadioGlobeView: View {
    static func bottomControlsClearance(for mode: RadioParticleMode) -> CGFloat {
        mode == .meditation ? 116 : 86
    }

    let regionCounts: [String: Int]
    let regionNames: [String: String]
    let selectedRegion: String?
    let stationMarkers: ArraySlice<InternetRadioStation>
    let focusedRegion: String?
    let focusedStation: InternetRadioStation?
    let focusZoom: Double?
    let focusRevision: Int
    let playingStation: InternetRadioStation?
    let playingTrack: String?
    let isPlaying: Bool
    @Binding var mode: RadioParticleMode
    let onSelectRegion: (String, Bool) -> Void
    let onPlayStation: (InternetRadioStation) -> Void
    let onResetMap: () -> Void
    let readSpectrum: () -> SpectrumAnalyzer.LiveSnapshot?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var camera = Camera.home
    @State private var transition: CameraTransition?
    @State private var effectCameras: [RadioParticleMode: Camera] = [:]
    @State private var effectTransition: CameraTransition?
    @State private var modeTransition: ModeTransition?
    @State private var settledMode: RadioParticleMode?
    @State private var spinStart: Date? = Date()
    @State private var settledSpin = 0.0
    @State private var timeOrigin = Date()
    @State private var lastDrag: (delta: CGSize, date: Date)?
    @State private var hoveredPoint: CGPoint?
    @State private var pointerMotion: PointerMotion?
    @State private var zoomLog = 0.0
    @State private var meditationZoomLog = 0.0
    @State private var meditationScene = RadioMeditationScene.summit
    @State private var globeZoomLog = 0.0
    @State private var countryClick: CountryClick?
    @State private var solarFocus: (body: RadioSolarBody, startedAt: Date)?

    private struct ModeTransition {
        static let duration = 1.08
        let from: RadioParticleMode
        var to: RadioParticleMode
        let startedAt: Date
        let direction: Float

        func progress(at date: Date) -> Float {
            Float(min(1, max(0, date.timeIntervalSince(startedAt) / Self.duration)))
        }
    }

    private struct Camera {
        var latitude: Double
        var longitude: Double

        static let home = Camera(latitude: 22, longitude: 103)
        static let forward = Camera(latitude: 0, longitude: 0)

        func moving(latitude: Double, longitude: Double) -> Camera {
            Camera(latitude: max(-87, min(87, self.latitude + latitude)),
                   longitude: (self.longitude + longitude).truncatingRemainder(dividingBy: 360))
        }
    }

    private struct CameraTransition {
        let from: Camera
        let to: Camera
        let start: Date
        let duration: Double
        var zoomTarget: Double?
        var resetsSpin = false
        var accumulatingZoom = false
        var easesInOut = false

        func ease(at date: Date) -> Double {
            let progress = min(1, max(0, date.timeIntervalSince(start) / duration))
            if easesInOut { return progress * progress * (3 - 2 * progress) }
            return 1 - pow(1 - progress, 3)
        }

        func position(at date: Date) -> Camera {
            let ease = ease(at: date)
            let longArc = (to.longitude - from.longitude + 540).truncatingRemainder(dividingBy: 360) - 180
            return from.moving(latitude: (to.latitude - from.latitude) * ease, longitude: longArc * ease)
        }
    }

    private struct CountryClick {
        let code: String
        let point: CGPoint
        let date: Date
    }

    private struct Marker {
        let code: String
        let title: String
        let vector: SIMD3<Double>
        let count: Int
    }

    private struct StationMarker {
        let station: InternetRadioStation
        let vector: SIMD3<Double>
        let glint: Double

        init(station: InternetRadioStation, vector: SIMD3<Double>) {
            self.station = station
            self.vector = vector
            let hash = station.id.utf8.reduce(UInt32(2_166_136_261)) { ($0 ^ UInt32($1)) &* 16_777_619 }
            let mixed = (hash ^ (hash >> 16)) &* 0x7FEB352D
            glint = Double((mixed ^ (mixed >> 15)) & 0xFFFF) / 65_535
        }
    }

    private struct ProjectedStation {
        let marker: StationMarker
        let point: CGPoint
        let depth: Double
    }

    private struct PointerMotion {
        let origin: CGPoint
        let target: CGPoint
        let began: Date
        let updated: Date
        let speed: Double
        var leftAt: Date?

        func strength(at date: Date) -> Double {
            let arrival = ease(date.timeIntervalSince(began) / 0.19)
            let departure = leftAt.map { ease(date.timeIntervalSince($0) / 0.46) } ?? 0
            return arrival * (1 - departure)
        }

        func position(at date: Date) -> CGPoint {
            let progress = max(0, date.timeIntervalSince(updated))
            let travel = 1 - exp(-progress / 0.045)
            return CGPoint(x: origin.x + (target.x - origin.x) * travel,
                           y: origin.y + (target.y - origin.y) * travel)
        }

        func wakeStrength(at date: Date) -> Double {
            speed * exp(-max(0, date.timeIntervalSince(updated)) / 0.24) * strength(at: date)
        }

        private func ease(_ value: Double) -> Double {
            let progress = min(1, max(0, value))
            return progress * progress * (3 - 2 * progress)
        }
    }

    var body: some View {
        let markers = regionCounts.compactMap { code, count -> Marker? in
            guard let location = RadioGlobeGeography.regions[code] else { return nil }
            return Marker(code: code, title: regionNames[code] ?? code,
                          vector: Self.vector(latitude: location.latitude, longitude: location.longitude), count: count)
        }.sorted { $0.count == $1.count ? $0.code < $1.code : $0.count < $1.count }
        let stationPins = makeStationMarkers()
        let stationVector = playingStation.flatMap { station in
            stationPins.first(where: { $0.station.id == station.id })?.vector ?? Self.vector(for: station)
        }

        GeometryReader { geometry in
            TimelineView(.animation(minimumInterval: 1.0 / 45, paused: reduceMotion || scenePhase != .active)) { timeline in
                let now = max(timeline.date, Date())
                let spectrum = !reduceMotion && scenePhase == .active ? readSpectrum() : nil
                let audio = spectrum.map {
                    RadioParticleAudio(bands: $0.bands, pulses: $0.pulses, sustainedPulses: $0.sustainedPulses)
                } ?? .silence
                let change = reduceMotion ? nil : modeTransition
                let currentMode = reduceMotion ? mode : change?.to ?? settledMode ?? mode
                let current = frame(at: now, size: geometry.size, mode: currentMode, audio: audio)
                let morph = change.map {
                    RadioGlobeMorph(from: frame(at: now, size: geometry.size, mode: $0.from, audio: audio),
                                    progress: $0.progress(at: now), direction: $0.direction)
                }
                let globe = current.mode == .globe ? current : (morph?.from.mode == .globe ? morph?.from : nil)
                let mapOpacity = Float(1 - (globe?.solar?.visibility ?? 0))
                let glow = globe == nil ? 0 : (morph?.globeVisibility(to: current.mode) ?? 1) * mapOpacity
                let projection = Projection(frame: globe ?? current)
                let plottedStations = glow > 0 ? projectStations(stationPins, markers: markers, projection: projection) : []
                let hoverEnabled = morph == nil && current.mode == .globe && mapOpacity > 0.4
                    && hoveredPoint.map { projection.contains($0) } == true
                let hoveredStation = hoverEnabled ? hoveredPoint.flatMap {
                    closestStation(to: $0, stations: plottedStations)
                } : nil
                let hovered = hoverEnabled && hoveredStation == nil ? hoveredPoint.flatMap {
                    closestMarker(to: $0, projection: projection, markers: markers)
                } : nil
                let playingPoint = plottedStations.first { $0.marker.station.id == playingStation?.id }?.point
                    ?? (glow > 0 ? stationVector.flatMap { projection.visiblePoint(for: projection.viewVector($0)) } : nil)
                ZStack {
                    RadioGlobeSurface(frame: current, morph: morph) { input in
                        interact(input, projection: projection, solar: current.solar,
                                 markers: markers, stations: plottedStations)
                    }
                    .accessibilityHidden(true)

                    if morph == nil, let solar = current.solar, solar.visibility > 0.80 {
                        Canvas { context, size in
                            drawSolarLabels(context, size: size, solar: solar)
                        }
                        .opacity(solar.visibility * (1 - solar.focusAmount))
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                    }

                    if glow > 0 {
                        Canvas { context, _ in
                            var globeLayer = context
                            globeLayer.clip(to: circle(at: projection.center, radius: projection.radius))
                            drawMarkers(globeLayer, markers: markers, projection: projection, hovered: hovered?.code, time: current.time)
                            drawStationMarkers(globeLayer, stations: plottedStations,
                                               hovered: hoveredStation?.marker.station.id, time: current.time)
                            if let playingPoint {
                                drawPlayingPin(globeLayer, at: playingPoint)
                            }
                        }
                        .opacity(Double(glow))
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                    }

                    if let playingStation, let playingPoint,
                       CGRect(origin: .zero, size: geometry.size).contains(playingPoint) {
                        stationAnnotation(playingStation, at: playingPoint, in: geometry.size)
                            .opacity(Double(glow))
                            .accessibilityHidden(glow < 0.5)
                    }

                    if let hoveredStation, hoveredStation.marker.station.id != playingStation?.id {
                        let station = hoveredStation.marker.station
                        markerTooltip(station.name, detail: station.coordinates == nil ? "近似位置 · 单击播放" : "单击播放",
                                      at: hoveredStation.point, in: geometry.size)
                    } else if let hovered, let hoveredPoint,
                              playingPoint.map({ hypot($0.x - hoveredPoint.x, $0.y - hoveredPoint.y) > 22 }) ?? true {
                        markerTooltip(hovered.title, detail: "\(hovered.count.formatted()) 个电台 · 双击随机播放",
                                      at: projection.project(hovered.vector).point, in: geometry.size)
                    }
                }
            }

            ZStack {
                LinearGradient(colors: [.black.opacity(0.28), .clear], startPoint: .top, endPoint: .bottom)
                    .frame(height: 102)
                    .frame(maxHeight: .infinity, alignment: .top)
                RadialGradient(colors: [.black.opacity(0.52), .clear], center: UnitPoint(x: 0.07, y: 0.98),
                               startRadius: 30, endRadius: 350)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)

            cameraControls
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                .padding(22)
        }
        .background(Color(hex: 0x060A14))
        .clipped()
        .onChange(of: focusRevision, initial: true) {
            focusCamera()
        }
        .onChange(of: mode, initial: true) { previous, next in
            countryClick = nil
            hoveredPoint = nil
            pointerMotion = nil
            lastDrag = nil
            effectTransition = nil
            guard !reduceMotion, previous != next else {
                settledMode = next
                return
            }
            let now = Date()
            if let change = modeTransition {
                if change.progress(at: now) < 0.40 {
                    modeTransition?.to = next
                }
            } else {
                startModeTransition(from: previous, to: next, at: now)
            }
        }
        .task(id: modeTransition?.startedAt) {
            guard let startedAt = modeTransition?.startedAt else { return }
            let remaining = max(0, ModeTransition.duration - Date().timeIntervalSince(startedAt))
            try? await Task.sleep(for: .seconds(remaining))
            guard !Task.isCancelled, let change = modeTransition, change.startedAt == startedAt else { return }
            settledMode = change.to
            if change.to == mode {
                modeTransition = nil
            } else {
                startModeTransition(from: change.to, to: mode, at: Date())
            }
        }
        .task(id: transition?.start) {
            guard let motion = transition else { return }
            try? await Task.sleep(for: .seconds(motion.duration))
            guard !Task.isCancelled, transition?.start == motion.start else { return }
            camera = motion.to
            if let target = motion.zoomTarget {
                globeZoomLog = target
                if target <= log(0.036) || target >= log(RadioSolarSystem.entryZoom) { solarFocus = nil }
            }
            if motion.resetsSpin { settledSpin = 0 }
            transition = nil
        }
        .task(id: countryClick?.date) {
            guard let click = countryClick else { return }
            try? await Task.sleep(for: .seconds(NSEvent.doubleClickInterval))
            guard !Task.isCancelled, countryClick?.date == click.date else { return }
            countryClick = nil
            hoveredPoint = nil
            onSelectRegion(click.code, false)
        }
        .onChange(of: reduceMotion, initial: true) {
            if reduceMotion {
                if effectTransition != nil {
                    effectCameras[mode] = effectPosition(at: Date())
                    effectTransition = nil
                }
                stopAtCurrentPosition(Date())
                settledMode = mode
                modeTransition = nil
            }
        }
    }

    private var cameraControls: some View {
        let solarControls = mode == .globe && min(globeZoomLog, transition?.zoomTarget ?? globeZoomLog) < log(0.32)
        let observedBody = globeZoomLog > log(0.055) ? solarFocus?.body.title : nil
        return VStack(alignment: .trailing, spacing: 3) {
            if mode == .meditation {
                HStack(spacing: 3) {
                    ForEach(RadioMeditationScene.allCases, id: \.self) { scene in
                        let selected = meditationScene == scene
                        Button(scene.title) { meditationScene = scene }
                            .buttonStyle(RadioOverlayButtonStyle(active: selected))
                            .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel("冥想场景")
            }
            if mode == .globe {
                if solarControls {
                    Menu {
                        Button("太阳系总览", action: showSolarOverview)
                        ForEach(RadioSolarBody.allCases, id: \.self) { body in
                            Button(body.title) { focusSolarBody(body) }
                        }
                    } label: {
                        Label(observedBody ?? "选择天体", systemImage: "circle.dotted")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .help("选择天体查看粒子细节")
                } else {
                    Button("太阳系", action: showSolarOverview)
                        .buttonStyle(RadioOverlayButtonStyle())
                        .help("从地球拉远至太阳系")
                }
            }
            HStack(spacing: 3) {
                if mode != .orbits {
                    let resetLabel = mode == .globe ? "重置地球视角" : "重置粒子视角"
                    Button {
                        if mode == .globe {
                            countryClick = nil
                            onResetMap()
                            moveCamera(to: .home, zoom: 1, resetSpin: true)
                        } else {
                            if mode == .meditation { meditationZoomLog = 0 } else { zoomLog = 0 }
                            effectCameras[mode] = nil
                            effectTransition = nil
                        }
                    } label: {
                        Image(systemName: "scope")
                    }
                    .accessibilityLabel(resetLabel)
                    .help(resetLabel)
                    .accessibilityAction(named: Text("放大视图")) { adjustZoom(0.16) }
                    .accessibilityAction(named: Text("缩小视图")) { adjustZoom(-0.16) }

                    if mode == .globe, !solarControls, !reduceMotion {
                        let spinning = spinStart != nil
                        Button {
                            let now = Date()
                            stopAtCurrentPosition(now)
                            if !spinning { spinStart = now }
                        } label: {
                            Image(systemName: spinning ? "pause.fill" : "play.fill")
                        }
                        .accessibilityLabel(spinning ? "暂停自动旋转" : "开始自动旋转")
                        .help(spinning ? "暂停自动旋转" : "开始自动旋转")
                    }
                }
                effectArrow(-1, icon: "chevron.left", title: "上一种粒子效果")
                Text(solarControls ? "粒子太阳系" : mode.title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color(hex: 0xD2E2F2))
                    .frame(minWidth: 78)
                    .accessibilityIdentifier("radioParticleMode")
                effectArrow(1, icon: "chevron.right", title: "下一种粒子效果")
            }
            .buttonStyle(RadioOverlayButtonStyle())
            Label(mode == .orbits ? "滚轮缩放" : mode == .globe ? "拖动旋转 · 滚轮缩放至太阳系" : "拖动旋转 · 滚轮缩放",
                  systemImage: "computermouse")
                .font(.system(size: 10))
                .foregroundStyle(Color(hex: 0xA3B2C6))
                .padding(.trailing, 4)
        }
    }

    private func effectArrow(_ direction: Int, icon: String, title: String) -> some View {
        Button { mode = mode.stepping(direction) } label: { Image(systemName: icon) }
            .accessibilityLabel(title)
            .help(title)
    }

    private func showSolarOverview() {
        moveCamera(to: position(at: Date()), duration: 2.8, zoom: RadioSolarSystem.overviewZoom, easesInOut: true)
    }

    private func focusSolarBody(_ body: RadioSolarBody) {
        let now = Date()
        if body == .earth {
            moveCamera(to: position(at: now), duration: 0.86, zoom: 1)
        } else {
            solarFocus = (body, now)
            moveCamera(to: position(at: now), duration: 0.80, zoom: 0.19)
        }
    }

    private func drawSolarLabels(_ context: GraphicsContext, size: CGSize, solar: RadioSolarSystem) {
        let bounds = CGRect(origin: .zero, size: size).insetBy(dx: 14, dy: 14)
        var occupied: [CGRect] = []
        for body in RadioSolarBody.allCases where body != .moon {
            let place = solar.projection(for: body)
            let height = place.radius + (body == .saturn ? 11 : 8)
            let label = CGRect(x: place.point.x - 31, y: place.point.y + height, width: 62, height: 16)
            guard bounds.contains(label), !occupied.contains(where: { $0.intersects(label) }) else { continue }
            occupied.append(label)
            context.draw(Text(body.title)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(Color(hex: body == .sun ? 0xF1C387 : 0x9BB1CA)),
                         at: CGPoint(x: label.midX, y: label.midY))
        }
    }

    private func startModeTransition(from previous: RadioParticleMode, to next: RadioParticleMode, at date: Date) {
        let steps = (next.rawValue - previous.rawValue + RadioParticleMode.allCases.count) % RadioParticleMode.allCases.count
        modeTransition = ModeTransition(from: previous, to: next, startedAt: date,
                                        direction: steps <= 2 ? 1 : -1)
    }

    private func frame(at date: Date, size: CGSize, mode: RadioParticleMode,
                       audio: RadioParticleAudio = .silence) -> RadioGlobeFrame {
        let camera = mode == .globe ? position(at: date)
            : (mode == self.mode ? effectPosition(at: date) : effectCameras[mode] ?? .forward)
        let zoom = zoomScale(for: mode, at: date)
        let motion = reduceMotion ? nil : pointerMotion
        let radius: Double
        switch mode {
        case .globe:
            radius = min(size.height * 0.395, size.width * 0.365)
        case .orbits:
            radius = hypot(size.width, size.height) * 0.237
        case .galaxy:
            radius = min(size.height * 0.53, size.width * 0.445)
        case .blackHole:
            radius = min(size.height * 0.52, size.width * 0.33)
        case .meditation:
            radius = min(size.height * 0.36, size.width * 0.32)
        }
        let latitude = mode == .meditation ? min(30, max(-18, camera.latitude + 12)) : camera.latitude
        let time = reduceMotion ? 0 : max(0, date.timeIntervalSince(timeOrigin))
        let center = CGPoint(x: size.width * 0.54, y: size.height * (mode == .meditation ? 0.52 : 0.49))
        let solar: RadioSolarSystem?
        if mode == .globe, zoom < RadioSolarSystem.entryZoom {
            let progress = solarFocus.map { min(1, max(0, date.timeIntervalSince($0.startedAt) / 0.65)) } ?? 1
            let focusProgress = progress * progress * (3 - 2 * progress)
            solar = RadioSolarSystem(size: size, center: center, earthRadius: radius, zoom: zoom, time: time,
                                     latitude: latitude, longitude: camera.longitude - axialSpin(at: date),
                                     focus: solarFocus?.body, focusProgress: reduceMotion ? 1 : focusProgress)
        } else {
            solar = nil
        }
        let earth = solar?.projection(for: .earth)
        return RadioGlobeFrame(center: earth?.point ?? center,
                               radius: max(1, earth?.radius ?? radius * zoom),
                               latitude: latitude, longitude: camera.longitude,
                               lunarOrbit: mode == .globe ? lunarOrbit(at: date, camera: camera) : .zero,
                               time: time, zoom: zoom,
                               mode: mode, pointer: motion?.position(at: date) ?? .zero,
                               pointerStrength: motion?.strength(at: date) ?? 0,
                               wake: motion?.origin ?? .zero, wakeStrength: motion?.wakeStrength(at: date) ?? 0,
                               audio: audio, meditationScene: meditationScene, solar: solar)
    }

    private func movePointer(to point: CGPoint?, at date: Date) {
        hoveredPoint = point
        guard let point else {
            if pointerMotion?.leftAt == nil { pointerMotion?.leftAt = date }
            return
        }
        if let motion = pointerMotion, motion.leftAt == nil {
            let distance = hypot(point.x - motion.target.x, point.y - motion.target.y)
            guard distance > 0.5 else { return }
            let interval = max(0.010, date.timeIntervalSince(motion.updated))
            let speed = min(1, distance / interval / 900)
            pointerMotion = PointerMotion(origin: motion.position(at: date), target: point,
                                          began: motion.began, updated: date,
                                          speed: max(speed, motion.wakeStrength(at: date) * 0.72))
        } else {
            pointerMotion = PointerMotion(origin: point, target: point, began: date, updated: date, speed: 0)
        }
    }

    private func position(at date: Date) -> Camera {
        if let transition { return transition.position(at: date) }
        guard spinStart != nil else { return camera }
        return camera.moving(latitude: 0, longitude: spinAngle(at: date))
    }

    private func spinAngle(at date: Date) -> Double {
        spinStart.map { max(0, date.timeIntervalSince($0)) * 2.1 } ?? 0
    }

    private func axialSpin(at date: Date) -> Double {
        if let transition, transition.resetsSpin {
            return settledSpin * (1 - transition.ease(at: date))
        }
        return settledSpin + spinAngle(at: date)
    }

    private func lunarOrbit(at date: Date, camera: Camera) -> SIMD4<Float> {
        let yaw = (camera.longitude - axialSpin(at: date)) * .pi / 180
        let anomaly = RadioLunarOrbit.eccentricAnomaly(at: reduceMotion ? timeOrigin : date)
        return SIMD4(Float(cos(yaw)), Float(sin(yaw)), Float(cos(anomaly)), Float(sin(anomaly)))
    }

    private func effectPosition(at date: Date) -> Camera {
        if let effectTransition, date.timeIntervalSince(effectTransition.start) < effectTransition.duration {
            return effectTransition.position(at: date)
        }
        return effectCameras[mode] ?? .forward
    }

    private func interact(_ input: RadioGlobeInput, projection: Projection, solar: RadioSolarSystem?, markers: [Marker],
                          stations: [ProjectedStation]) {
        let now = Date()
        switch input {
        case .hover(let point):
            movePointer(to: point, at: now)
        case .drag(let delta):
            countryClick = nil
            guard mode != .orbits else { return }
            let speed = 0.33 / max(mode == .meditation || mode == .globe ? 0.64 : 0, zoomScale(for: mode, at: now))
            let latitude = delta.height * speed
            let longitude = -delta.width * speed
            if mode == .globe {
                stopAtCurrentPosition(now)
                camera = camera.moving(latitude: latitude, longitude: longitude)
            } else {
                effectCameras[mode] = effectPosition(at: now).moving(latitude: latitude, longitude: longitude)
                effectTransition = nil
            }
            lastDrag = (delta, now)
        case .endDrag:
            defer { lastDrag = nil }
            if !reduceMotion, let lastDrag, now.timeIntervalSince(lastDrag.date) < 0.12 {
                let speed = 1.12 / max(mode == .meditation || mode == .globe ? 0.64 : 0, zoomScale(for: mode, at: now))
                let latitude = max(-13, min(13, lastDrag.delta.height * speed))
                let longitude = max(-28, min(28, -lastDrag.delta.width * speed))
                if mode == .globe {
                    moveCamera(to: camera.moving(latitude: latitude, longitude: longitude), duration: 0.58)
                } else if mode != .orbits {
                    let from = effectPosition(at: now)
                    let to = from.moving(latitude: latitude, longitude: longitude)
                    effectCameras[mode] = to
                    effectTransition = CameraTransition(from: from, to: to, start: now, duration: 0.58)
                }
            }
        case .zoom(let amount):
            adjustZoom(amount)
        case .click(let point, let count):
            guard mode == .globe, modeTransition == nil else { return }
            if let solar, solar.visibility > 0.60 {
                if count == 1, let body = solar.body(at: point), body != solarFocus?.body {
                    focusSolarBody(body)
                }
                return
            }
            guard projection.contains(point) else { return }
            if count == 2, let click = countryClick, hypot(point.x - click.point.x, point.y - click.point.y) <= 14 {
                countryClick = nil
                hoveredPoint = nil
                onSelectRegion(click.code, true)
                return
            }
            guard count == 1 else { return }
            if let station = closestStation(to: point, stations: stations) {
                countryClick = nil
                hoveredPoint = nil
                stopAtCurrentPosition(now)
                onPlayStation(station.marker.station)
            } else if let marker = closestMarker(to: point, projection: projection, markers: markers) {
                stopAtCurrentPosition(now)
                countryClick = CountryClick(code: marker.code, point: point, date: now)
            }
        }
    }

    private func adjustZoom(_ delta: Double) {
        countryClick = nil
        let step = max(-0.25, min(0.25, delta))
        if mode == .globe {
            let now = Date()
            let zoom = transition?.accumulatingZoom == true ? transition?.zoomTarget ?? globeZoom(at: now)
                : globeZoom(at: now)
            let target = max(log(RadioSolarSystem.overviewZoom), min(1.2, zoom + step))
            stopAtCurrentPosition(now)
            if reduceMotion || scenePhase != .active {
                globeZoomLog = target
                if target <= log(0.036) || target >= log(RadioSolarSystem.entryZoom) { solarFocus = nil }
            } else {
                transition = CameraTransition(from: camera, to: camera, start: now, duration: 0.22,
                                              zoomTarget: target, accumulatingZoom: true)
            }
        } else if mode == .meditation {
            meditationZoomLog = max(-1.43, min(0.64, meditationZoomLog + step))
        } else {
            zoomLog = max(-0.44, min(0.64, zoomLog + step))
        }
    }

    private func zoomScale(for mode: RadioParticleMode, at date: Date) -> Double {
        switch mode {
        case .globe: exp(globeZoom(at: date))
        case .meditation: exp(meditationZoomLog)
        default: exp(zoomLog)
        }
    }

    private func globeZoom(at date: Date) -> Double {
        guard let transition, let target = transition.zoomTarget else { return globeZoomLog }
        return globeZoomLog + (target - globeZoomLog) * transition.ease(at: date)
    }

    private func stopAtCurrentPosition(_ date: Date) {
        camera = position(at: date)
        settledSpin = axialSpin(at: date).truncatingRemainder(dividingBy: 360)
        globeZoomLog = globeZoom(at: date)
        spinStart = nil
        transition = nil
    }

    private func focusCamera() {
        countryClick = nil
        let zoom = focusZoom ?? (globeZoom(at: Date()) < log(RadioSolarSystem.entryZoom) ? 1 : nil)
        if let focusedStation, let vector = makeStationMarkers().first(where: { $0.station.id == focusedStation.id })?.vector
            ?? Self.vector(for: focusedStation) {
            moveCamera(to: Camera(latitude: asin(max(-1, min(1, vector.y))) * 180 / .pi,
                                  longitude: atan2(vector.x, vector.z) * 180 / .pi), zoom: zoom)
        } else if let focusedRegion, let location = RadioGlobeGeography.regions[focusedRegion] {
            moveCamera(to: Camera(latitude: location.latitude, longitude: location.longitude), zoom: zoom)
        } else if focusedRegion != nil || focusedStation != nil {
            stopAtCurrentPosition(Date())
        }
    }

    private func makeStationMarkers() -> [StationMarker] {
        var approximateIndex = 0
        return stationMarkers.compactMap { station in
            if let coordinates = station.coordinates {
                return StationMarker(station: station, vector: Self.vector(latitude: coordinates.latitude, longitude: coordinates.longitude))
            }
            guard let country = RadioGlobeGeography.regions[station.countryCode] else { return nil }
            let index = Double(approximateIndex)
            approximateIndex += 1
            let angle = index * 2.399963229728653
            let radius = 1.45 * sqrt(index + 1)
            let lat = max(-87, min(87, country.latitude + cos(angle) * radius))
            let lon = country.longitude + sin(angle) * radius / max(0.30, cos(country.latitude * .pi / 180))
            return StationMarker(station: station, vector: Self.vector(latitude: lat, longitude: lon))
        }
    }

    static func vector(for station: InternetRadioStation) -> SIMD3<Double>? {
        if let coordinates = station.coordinates {
            return vector(latitude: coordinates.latitude, longitude: coordinates.longitude)
        }
        guard let location = RadioGlobeGeography.regions[station.countryCode] else { return nil }
        return vector(latitude: location.latitude, longitude: location.longitude)
    }

    private static func vector(latitude: Double, longitude: Double) -> SIMD3<Double> {
        let lat = latitude * .pi / 180
        let lon = longitude * .pi / 180
        return SIMD3(cos(lat) * sin(lon), sin(lat), cos(lat) * cos(lon))
    }

    private func markerTooltip(_ title: String, detail: String, at anchor: CGPoint, in size: CGSize) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .foregroundStyle(.white)
                .font(.system(size: 12, weight: .semibold))
                .lineLimit(2)
            Text(detail)
                .foregroundStyle(Color(hex: 0xBFCADE))
                .font(.system(size: 10))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(Color(hex: 0x0A1321, alpha: 0.82), in: RoundedRectangle(cornerRadius: 9))
        .frame(maxWidth: 215)
        .fixedSize()
        .position(x: min(size.width - 112, max(anchor.x, 112)), y: max(anchor.y - 37, 27))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func stationAnnotation(_ station: InternetRadioStation, at anchor: CGPoint, in size: CGSize) -> some View {
        let width = min(205, max(105, size.width * 0.33))
        let placeLeft = anchor.x + width + 28 > size.width
        let labelX = anchor.x + (placeLeft ? -1 : 1) * (width * 0.5 + 16)
        let country = regionNames[station.countryCode] ?? (station.country.isEmpty ? station.countryCode : station.country)
        let place = [station.coordinates == nil ? nil : station.state, country.isEmpty ? nil : country]
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
        return VStack(alignment: .leading, spacing: 3) {
            Label(isPlaying ? "正在播放" : "当前电台", systemImage: isPlaying ? "waveform" : "location.fill")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(Color(hex: 0xFFD28B))
            Text(station.name)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color(hex: 0xFFF5E5))
                .lineLimit(2)
            if !place.isEmpty || station.coordinates == nil {
                let approximate = place.isEmpty ? "近似位置" : "\(place)（近似位置）"
                Text(station.coordinates == nil ? approximate : place)
                    .font(.system(size: 10))
                    .foregroundStyle(Color(hex: 0xC5D2DF))
                    .lineLimit(1)
            }
            if let playingTrack, isPlaying {
                Text(playingTrack)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(Color(hex: 0xA5DED5))
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .background(Color(hex: 0x0B1420, alpha: 0.72), in: RoundedRectangle(cornerRadius: 8))
        .frame(width: width, alignment: placeLeft ? .trailing : .leading)
        .position(x: max(width * 0.5, min(size.width - width * 0.5, labelX)),
                  y: max(44, min(size.height - 44, anchor.y)))
        .allowsHitTesting(false)
        .accessibilityElement(children: .combine)
    }

    private func drawPlayingPin(_ context: GraphicsContext, at point: CGPoint) {
        let tint = Color(hex: 0xFFD190)
        context.fill(circle(at: point, radius: 22), with: .radialGradient(
            Gradient(colors: [tint.opacity(isPlaying ? 0.72 : 0.4), .clear]),
            center: point, startRadius: 1, endRadius: 22
        ))
        context.stroke(circle(at: point, radius: 10.5), with: .color(tint.opacity(0.30)), lineWidth: 0.75)
        context.stroke(circle(at: point, radius: 7.3), with: .color(tint.opacity(0.85)), lineWidth: 1)
        context.fill(circle(at: point, radius: 3.6), with: .color(Color(hex: 0xFFF3C9)))
    }

    private func moveCamera(to destination: Camera, duration: Double = 0.85, zoom: Double? = nil,
                            resetSpin: Bool = false, easesInOut: Bool = false) {
        let now = Date()
        stopAtCurrentPosition(now)
        if reduceMotion || scenePhase != .active {
            camera = destination
            if let zoom { globeZoomLog = log(zoom) }
            if resetSpin { settledSpin = 0 }
        } else {
            if resetSpin { settledSpin = (settledSpin + 540).truncatingRemainder(dividingBy: 360) - 180 }
            transition = CameraTransition(from: camera, to: destination, start: now, duration: duration,
                                          zoomTarget: zoom.map(log), resetsSpin: resetSpin, easesInOut: easesInOut)
        }
        if resetSpin && !reduceMotion { spinStart = now.addingTimeInterval(transition?.duration ?? 0) }
    }

    private struct Projection {
        let center: CGPoint
        let radius: Double
        let yawCos, yawSin, pitchCos, pitchSin: Double

        init(frame: RadioGlobeFrame) {
            center = frame.center
            radius = frame.radius
            let yaw = frame.longitude * .pi / 180
            let pitch = frame.latitude * .pi / 180
            yawCos = cos(yaw)
            yawSin = sin(yaw)
            pitchCos = cos(pitch)
            pitchSin = sin(pitch)
        }

        func viewVector(_ point: SIMD3<Double>) -> SIMD3<Double> {
            let x = point.x * yawCos - point.z * yawSin
            let z = point.z * yawCos + point.x * yawSin
            let y = point.y * pitchCos - z * pitchSin
            let depth = point.y * pitchSin + z * pitchCos
            return SIMD3(x, y, depth)
        }

        func visiblePoint(for view: SIMD3<Double>) -> CGPoint? {
            guard view.z > 0.30 else { return nil }
            return screenPoint(for: view)
        }

        func project(_ point: SIMD3<Double>) -> (point: CGPoint, depth: Double) {
            let view = viewVector(point)
            return (screenPoint(for: view), view.z)
        }

        func contains(_ point: CGPoint, margin: CGFloat = 0) -> Bool {
            hypot(point.x - center.x, point.y - center.y) <= max(0, radius - margin)
        }

        private func screenPoint(for view: SIMD3<Double>) -> CGPoint {
            let scale = radius * 3.873 / (4 - view.z)
            return CGPoint(x: center.x + view.x * scale, y: center.y - view.y * scale)
        }
    }

    private func closestMarker(to touch: CGPoint, projection: Projection, markers: [Marker]) -> Marker? {
        var closest: Marker?
        var best = 14.0 * 14.0
        for marker in markers.reversed() {
            let projected = projection.project(marker.vector)
            guard projected.depth > 0.30 else { continue }
            let dx = touch.x - projected.point.x
            let dy = touch.y - projected.point.y
            let distance = dx * dx + dy * dy
            if distance < best {
                closest = marker
                best = distance
            }
        }
        return closest
    }

    private func projectStations(_ stations: [StationMarker], markers: [Marker], projection: Projection) -> [ProjectedStation] {
        guard !stations.isEmpty else { return [] }
        let countries = markers.map { projection.project($0.vector) }.filter { $0.depth > 0.30 }.map(\.point)
        var points: [ProjectedStation] = []
        for marker in stations {
            let anchor = projection.viewVector(marker.vector)
            guard let origin = projection.visiblePoint(for: anchor) else { continue }
            func isClear(_ point: CGPoint) -> Bool {
                !points.contains { hypot($0.point.x - point.x, $0.point.y - point.y) < 11 }
                    && !countries.contains { hypot($0.x - point.x, $0.y - point.y) < 16 }
            }

            var point = origin
            var depth = anchor.z
            if !isClear(origin) {
                let horizontal = simd_normalize(simd_cross(SIMD3(0, 1, 0), anchor))
                let vertical = simd_cross(anchor, horizontal)
                let step = min(0.035, 10 * (4 - anchor.z) / (projection.radius * 3.873))
                for index in 1...96 {
                    let angle = Double(index) * 2.399963229728653
                    let arc = step * sqrt(Double(index))
                    let offset = horizontal * cos(angle) + vertical * sin(angle)
                    let surface = anchor * cos(arc) + offset * sin(arc)
                    if let candidate = projection.visiblePoint(for: surface),
                       projection.contains(candidate, margin: 4), isClear(candidate) {
                        point = candidate
                        depth = surface.z
                        break
                    }
                }
            }
            points.append(ProjectedStation(marker: marker, point: point, depth: depth))
        }
        return points
    }

    private func closestStation(to touch: CGPoint, stations: [ProjectedStation]) -> ProjectedStation? {
        var closest: ProjectedStation?
        var best = 9.0
        for station in stations {
            let distance = hypot(touch.x - station.point.x, touch.y - station.point.y)
            if distance < best {
                closest = station
                best = distance
            }
        }
        return closest
    }

    private func drawStationMarkers(_ context: GraphicsContext, stations: [ProjectedStation],
                                    hovered: String?, time: Double) {
        for station in stations where station.marker.station.id != playingStation?.id {
            let highlighted = hovered == station.marker.station.id
            let glint = station.marker.glint
            let depth = station.depth
            let tint = Color(hex: glint < 0.55 ? 0x9FD0CD : (glint < 0.82 ? 0xABC6EC : 0xDFCAAA))
            let perspective = 3.873 / (4 - depth)
            let core = (highlighted ? 2.45 : 0.91 + glint * 0.74) * perspective
            let glow = highlighted ? 12.0 : core * 3.8
            let shimmer = 0.90 + 0.10 * sin(time * (0.72 + glint * 0.62) + glint * 18)
            let light = highlighted ? 1 : (0.64 + 0.36 * min(1, (depth - 0.30) * 1.9)) * shimmer
            let tip = Color(hex: highlighted ? 0xFBF7E9 : 0xE6EFED)
            context.fill(circle(at: station.point, radius: glow), with: .radialGradient(
                Gradient(stops: [
                    .init(color: tip.opacity(0.95 * light), location: 0),
                    .init(color: tint.opacity(0.66 * light), location: core / glow),
                    .init(color: tint.opacity(0.12 * light), location: 0.66),
                    .init(color: .clear, location: 1)
                ]), center: station.point, startRadius: 0, endRadius: glow
            ))
        }
    }

    private func drawMarkers(_ context: GraphicsContext, markers: [Marker], projection: Projection,
                             hovered: String?, time: Double) {
        for marker in markers {
            let projected = projection.project(marker.vector)
            guard projected.depth > 0.30 else { continue }
            let selected = marker.code == selectedRegion
            let highlighted = selected || marker.code == hovered
            let size = min(3.8, 0.93 + 0.68 * log10(Double(marker.count) + 1))
            let visibility = min(1, (projected.depth - 0.30) * 2.3 + 0.30)
            let flutter = 0.83 + 0.17 * sin(time * 1.95 + marker.vector.x * 13 + marker.vector.y * 18)
            let tint = Color(hex: highlighted ? 0xFFE1A2 : 0xFFBF7E)
            let glow = highlighted ? 16.0 : size * 3.6
            context.fill(circle(at: projected.point, radius: glow), with: .radialGradient(
                Gradient(colors: [tint.opacity(0.54 * visibility * flutter), .clear]),
                center: projected.point, startRadius: 0.6, endRadius: glow
            ))
            context.fill(circle(at: projected.point, radius: highlighted ? 3.7 : size * 0.72),
                         with: .color(tint.opacity(visibility)))
            if selected {
                let pulse = (sin(time * 2.1) + 1) * 2
                context.stroke(circle(at: projected.point, radius: 8 + pulse),
                               with: .color(tint.opacity(0.60)), lineWidth: 0.8)
                context.stroke(circle(at: projected.point, radius: 15 + pulse),
                               with: .color(tint.opacity(0.23)), lineWidth: 0.8)
            }
        }
    }

    private func circle(at center: CGPoint, radius: Double) -> Path {
        Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
    }
}
