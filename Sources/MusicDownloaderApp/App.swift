import SwiftUI
import AppKit

@main
struct MusicDownloaderMacApp: App {
    @StateObject private var viewModel = AppViewModel()
    @StateObject private var player = PlayerService()
    @StateObject private var menuBarControls = MenuBarControlsController()

    var body: some Scene {
        WindowGroup("铃豆") {
            ContentView()
                .environmentObject(viewModel)
                .environmentObject(player)
                .preferredColorScheme(.dark)
                .frame(minWidth: 1080, minHeight: 720)
                .onAppear {
                    menuBarControls.attach(player: player)
                }
        }
        .defaultSize(width: 1280, height: 880)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandMenu("播放") {
                Button("播放 / 暂停") {
                    player.togglePlayPause()
                }
                .disabled(player.currentItem == nil)
                Button("上一首") {
                    player.previous()
                }
                .disabled(player.queue.isEmpty)
                Button("下一首") {
                    player.next()
                }
                .disabled(player.queue.isEmpty)
                Divider()
                Button("展开播放页") {
                    if player.currentItem != nil { player.isExpanded = true }
                }
                .disabled(player.currentItem == nil)
                Button("收起播放页") {
                    player.isExpanded = false
                }
                .disabled(!player.isExpanded)
            }
        }
    }
}