import AppIntents
import Foundation

// Shared between the main app and the widget extension (both targets compile this file).
// LiveActivityIntent + AudioPlaybackIntent: Apple 要求起/停媒体播放的
// Live Activity 按钮同时遵循 AudioPlaybackIntent，系统才会在 App 进程里
// 后台执行 perform（不打开 App、不弹会打断音频的对话），锁屏/Face ID
// 已认证状态下点按直接生效。只遵循 LiveActivityIntent 时系统按普通
// 活动按钮处理，未认证锁屏下不执行、要先解锁。
// openAppWhenRun=false + authenticationPolicy=.alwaysAllowed 显式写死：
// 不打开 App、不额外要求鉴权（默认值不写出来容易被模板/后续改动带偏）。
// 注意系统硬限制：设备完全未认证（Face ID 没匹配）时，Live Activity
// 自定义按钮一律不执行（Apple 文档明示，代码绕不过）。0.4.6 起按用户
// 选择去掉系统 Now Playing 磁贴、只留蓝色卡，未认证状态下锁屏按钮
// 可能要先 Face ID 认证才生效，这是去掉系统卡的取舍。
struct CMusicPlayPauseIntent: LiveActivityIntent, AudioPlaybackIntent {
    static var title: LocalizedStringResource = "播放/暂停"
    static var description = IntentDescription("播放或暂停当前歌曲")
    static var openAppWhenRun: Bool = false
    static var authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed

    func perform() async throws -> some IntentResult {
        #if CMUSIC_APP
        await Player.shared.toggleAndWait()
        #endif
        return .result()
    }
}

struct CMusicNextIntent: LiveActivityIntent, AudioPlaybackIntent {
    static var title: LocalizedStringResource = "下一首"
    static var description = IntentDescription("切换到下一首")
    static var openAppWhenRun: Bool = false
    static var authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed

    func perform() async throws -> some IntentResult {
        #if CMUSIC_APP
        await Player.shared.skipNextAndWait()
        #endif
        return .result()
    }
}

struct CMusicPrevIntent: LiveActivityIntent, AudioPlaybackIntent {
    static var title: LocalizedStringResource = "上一首"
    static var description = IntentDescription("切换到上一首")
    static var openAppWhenRun: Bool = false
    static var authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed

    func perform() async throws -> some IntentResult {
        #if CMUSIC_APP
        await Player.shared.skipPrevAndWait()
        #endif
        return .result()
    }
}
