import AppIntents
import Foundation

// Shared between the main app and the widget extension (both targets compile this file).
// LiveActivityIntent runs in the main app process, so it can drive the shared Player.
struct CMusicPlayPauseIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "播放/暂停"
    static var description = IntentDescription("播放或暂停当前歌曲")

    func perform() async throws -> some IntentResult {
        #if CMUSIC_APP
        await MainActor.run { Player.shared.toggle() }
        #endif
        return .result()
    }
}
