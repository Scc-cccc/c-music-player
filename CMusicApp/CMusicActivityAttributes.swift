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
        // 自定义背景版本（App Group custom-cover.jpg）；非空时照片铺满整张
        // 蓝色锁屏卡，coverData 内嵌宽幅小图兜底；版本变化逼真更新不吃旧图
        var customCoverId: String = ""
        // 背景预览调节：缩放 1-4x，偏移为卡宽/卡高比例，widget 按此显示
        var coverScale: Double = 1
        var coverOffsetX: Double = 0
        var coverOffsetY: Double = 0
    }
    var appName: String = "C Music"
}
