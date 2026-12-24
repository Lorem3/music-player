import AppKit
import SwiftUI

/// SwiftUI 的 ScrollView 底层是 NSScrollView。系统使用鼠标或「始终显示滚动条」时，
/// 滚动条会走 legacy 样式常驻显示；这里统一切换为 overlay：静止时隐藏，滚动时浮现，
/// 停止滚动后由 AppKit 自动渐隐。
enum ScrollbarStyler {
    static func apply(to window: NSWindow?) {
        guard let window, let content = window.contentView else { return }
        apply(in: content)
    }

    static func applyToAllWindows() {
        for window in NSApplication.shared.windows where window.isVisible {
            apply(to: window)
        }
    }

    static func apply(in view: NSView) {
        if let scrollView = view as? NSScrollView {
            if scrollView.scrollerStyle != .overlay {
                scrollView.scrollerStyle = .overlay
            }
            if !scrollView.autohidesScrollers {
                scrollView.autohidesScrollers = true
            }
            if scrollView.verticalScroller?.knobStyle != .light {
                scrollView.verticalScroller?.knobStyle = .light
            }
            if scrollView.horizontalScroller?.knobStyle != .light {
                scrollView.horizontalScroller?.knobStyle = .light
            }
        }
        for child in view.subviews {
            apply(in: child)
        }
    }
}

struct ScrollbarStyleInstaller: NSViewRepresentable {
    func makeNSView(context: Context) -> ScrollbarStyleInstallerView {
        ScrollbarStyleInstallerView()
    }

    func updateNSView(_ nsView: ScrollbarStyleInstallerView, context: Context) {}
}

final class ScrollbarStyleInstallerView: NSView {
    private var observers: [NSObjectProtocol] = []
    private var isApplyScheduled = false
    private var lastApplyTime: TimeInterval = 0

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        installObservers()
        scheduleApply()
        for delay in [0.15, 0.6, 1.5] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                self?.scheduleApply()
            }
        }
    }

    deinit {
        for observer in observers {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    private func installObservers() {
        guard observers.isEmpty else { return }
        let center = NotificationCenter.default
        let names: [Notification.Name] = [
            NSWindow.didUpdateNotification,
            NSWindow.didBecomeKeyNotification,
            NSWindow.didExposeNotification,
        ]
        for name in names {
            let observer = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                guard let self, let window = note.object as? NSWindow, window.isVisible else { return }
                self.scheduleApply(to: window)
            }
            observers.append(observer)
        }
    }

    private func scheduleApply(to window: NSWindow? = nil) {
        guard !isApplyScheduled else { return }
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastApplyTime >= 0.2 else { return }
        lastApplyTime = now
        isApplyScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.isApplyScheduled = false
            if let window {
                ScrollbarStyler.apply(to: window)
            } else {
                ScrollbarStyler.applyToAllWindows()
            }
        }
    }
}