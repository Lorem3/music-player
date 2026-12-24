import AppKit
import Combine

@MainActor
final class MenuBarControlsController: ObservableObject {
    private static let itemWidth: CGFloat = 76

    private weak var player: PlayerService?
    private var cancellables = Set<AnyCancellable>()
    private var controlItem: NSStatusItem?
    private var lastIsPlaying: Bool?

    func attach(player: PlayerService) {
        guard controlItem == nil else { return }
        self.player = player

        let item = NSStatusBar.system.statusItem(withLength: Self.itemWidth)
        item.autosaveName = "LingDou.PlaybackControls"
        controlItem = item
        guard let button = item.button else { return }
        button.imagePosition = .imageOnly
        button.imageScaling = .scaleProportionallyDown
        button.image = controlsImage(isPlaying: false)
        button.toolTip = "上一首 / 播放暂停 / 下一首"
        button.setAccessibilityLabel("播放控制：上一首、播放 / 暂停、下一首")
        button.target = self
        button.action = #selector(handleClick)
        button.sendAction(on: [.leftMouseUp])

        player.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                DispatchQueue.main.async { self?.refresh() }
            }
            .store(in: &cancellables)
        refresh()
    }

    private func controlsImage(isPlaying: Bool) -> NSImage {
        let size = NSSize(width: Self.itemWidth, height: 20)
        let symbols = ["backward.fill", isPlaying ? "pause.fill" : "play.fill", "forward.fill"]
        let slot = size.width / CGFloat(symbols.count)
        let image = NSImage(size: size, flipped: false) { rect in
            NSColor.black.set()
            for (index, symbol) in symbols.enumerated() {
                guard let icon = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
                    .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 11.5, weight: .semibold)) else { continue }
                let iconSize = icon.size
                let origin = NSPoint(
                    x: CGFloat(index) * slot + (slot - iconSize.width) / 2,
                    y: (rect.height - iconSize.height) / 2
                )
                icon.draw(in: NSRect(origin: origin, size: iconSize), from: .zero, operation: .sourceOver, fraction: 1)
            }
            return true
        }
        image.isTemplate = true
        return image
    }

    private func refresh() {
        guard let player else { return }
        guard lastIsPlaying != player.isPlaying else { return }
        lastIsPlaying = player.isPlaying
        controlItem?.button?.image = controlsImage(isPlaying: player.isPlaying)
    }

    @objc private func handleClick(_ sender: NSStatusBarButton) {
        let slot = sender.bounds.width / 3
        let x: CGFloat
        if let event = NSApp.currentEvent {
            x = sender.convert(event.locationInWindow, from: nil).x
        } else {
            x = slot * 1.5
        }
        if x < slot {
            player?.previous()
        } else if x < slot * 2 {
            player?.togglePlayPause()
        } else {
            player?.next()
        }
    }
}