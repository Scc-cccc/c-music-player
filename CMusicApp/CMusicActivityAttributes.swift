import ActivityKit
import Foundation

// Shared between the main app and the widget extension (both targets compile this file).
struct CMusicActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var title: String
        var artist: String
        var album: String
        var colors: [String]
        var playing: Bool
        var progress: Double
        var endDate: Date?
        var lyric: String = ""
        // Downscaled cover JPEG (kept under ~2.8KB; Activity content state is capped near 4KB).
        var coverData: Data? = nil
        // App Group 高清封面文件对应的歌曲 id（锁屏大封面用；对不上就不读文件，防串上一首）
        var coverId: String = ""
        // 自定义封面版本（App Group custom-cover.jpg）；非空时优先于歌曲封面，
        // 版本变化也逼 Live Activity 真更新，不吃旧图缓存
        var customCoverId: String = ""
    }
    var appName: String = "C Music"
}
