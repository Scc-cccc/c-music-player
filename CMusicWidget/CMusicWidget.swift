import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

func widgetHex(_ s: String) -> Color {
    var v: UInt64 = 0
    Scanner(string: s).scanHexInt64(&v)
    return Color(red: Double((v >> 16) & 255) / 255, green: Double((v >> 8) & 255) / 255, blue: Double(v & 255) / 255)
}

// 自定义照片：优先读 App Group 原图；自签剥掉 App Group 时，
// 回退到 ContentState 内嵌的宽幅小图。锁屏整卡背景和灵动岛小图共用。
func customPhotoImage(_ state: CMusicActivityAttributes.ContentState) -> UIImage? {
    guard !state.customCoverId.isEmpty else { return nil }
    if let dir = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "group.com.az.cmusic.player"),
       let data = try? Data(contentsOf: dir.appendingPathComponent("custom-cover.jpg")),
       let image = UIImage(data: data) {
        return image
    }
    if let data = state.coverData { return UIImage(data: data) }
    return nil
}

struct CoverView: View {
    var state: CMusicActivityAttributes.ContentState
    var size: CGFloat
    var customImage: UIImage? { customPhotoImage(state) }
    // App Group 高清封面（锁屏大图）；coverId 对不上不读，防串上一首
    var fileImage: UIImage? {
        guard !state.coverId.isEmpty,
              UserDefaults(suiteName: "group.com.az.cmusic.player")?.string(forKey: "coverSongId") == state.coverId,
              let dir = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "group.com.az.cmusic.player"),
              let data = try? Data(contentsOf: dir.appendingPathComponent("cover.jpg")) else { return nil }
        return UIImage(data: data)
    }
    var body: some View {
        Group {
            if let ui = customImage ?? (size >= 64 ? fileImage : nil) {
                Image(uiImage: ui).resizable().scaledToFill()
            } else if let data = state.coverData, let ui = UIImage(data: data) {
                Image(uiImage: ui).resizable().scaledToFit()
            } else {
                RoundedRectangle(cornerRadius: size * 0.22)
                    .fill(LinearGradient(colors: (state.colors.isEmpty ? ["7C3AED"] : state.colors).map(widgetHex),
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                    .overlay(
                        Image(systemName: "music.note")
                            .font(.system(size: size * 0.42, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.92))
                    )
            }
        }
        .frame(width: size, height: size)
        .background(Color.black)
        // 圆角只切一点点：之前 0.22 的大圆角把封面四角切掉，看起来像被遮挡
        .clipShape(RoundedRectangle(cornerRadius: size * 0.12))
    }
}

struct StateIcon: View {
    var playing: Bool
    var body: some View {
        Image(systemName: playing ? "pause.fill" : "play.fill")
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(.white)
            .contentTransition(.symbolEffect(.replace))
    }
}

struct ProgressLine: View {
    var state: CMusicActivityAttributes.ContentState
    var body: some View {
        if state.playing, let end = state.endDate, end > Date() {
            ProgressView(timerInterval: Date()...end, countsDown: false) {
                EmptyView()
            } currentValueLabel: {
                EmptyView()
            }
            .progressViewStyle(.linear)
            .tint(.white)
        } else {
            ProgressView(value: min(1, max(0, state.progress)))
                .progressViewStyle(.linear)
                .tint(.white.opacity(0.85))
        }
    }
}

// 上一首 / 播放暂停 / 下一首
struct ControlsView: View {
    var state: CMusicActivityAttributes.ContentState
    var big: CGFloat = 30
    var body: some View {
        HStack(spacing: 26) {
            Button(intent: CMusicPrevIntent()) {
                Image(systemName: "backward.fill").font(.system(size: big * 0.72)).foregroundStyle(.white)
            }
            .buttonStyle(.plain)
            Button(intent: CMusicPlayPauseIntent()) {
                Image(systemName: state.playing ? "pause.circle.fill" : "play.circle.fill")
                    .font(.system(size: big)).foregroundStyle(.white)
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(.plain)
            Button(intent: CMusicNextIntent()) {
                Image(systemName: "forward.fill").font(.system(size: big * 0.72)).foregroundStyle(.white)
            }
            .buttonStyle(.plain)
        }
    }
}

struct LockScreenView: View {
    var state: CMusicActivityAttributes.ContentState
    // 自定义照片铺满整张蓝色锁屏卡作背景，不再只当左侧小封面
    var backgroundImage: UIImage? { customPhotoImage(state) }
    var body: some View {
        // 适配 Live Activity 高度：内容区 72 + 紧凑间距，总高约 140，避免上下裁切
        VStack(spacing: 6) {
            HStack(spacing: 12) {
                // 有自定义背景时去掉左侧小封面，避免同一张照片重复出现；
                // 没设/读不到照片时仍显示歌曲封面和默认底色
                if backgroundImage == nil {
                    CoverView(state: state, size: 72)
                        .shadow(color: .black.opacity(0.35), radius: 6, y: 2)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(state.title).font(.headline.bold()).lineLimit(1)
                        .foregroundStyle(.white)
                    Text(state.album.isEmpty ? state.artist : "\(state.artist) · \(state.album)")
                        .font(.caption)
                        .foregroundStyle(backgroundImage == nil ? Color.secondary : Color.white.opacity(0.78))
                        .lineLimit(1)
                    if !state.lyric.isEmpty {
                        Text(state.lyric).font(.caption).foregroundStyle(.white.opacity(0.92)).lineLimit(1)
                            .contentTransition(.opacity)
                            .animation(.easeInOut(duration: 0.25), value: state.lyric)
                    }
                }
                .shadow(color: .black.opacity(backgroundImage == nil ? 0 : 0.45), radius: 3, y: 1)
                Spacer(minLength: 0)
            }
            .frame(height: 72)
            ProgressLine(state: state)
                .shadow(color: .black.opacity(backgroundImage == nil ? 0 : 0.35), radius: 2, y: 1)
            ControlsView(state: state, big: 28)
                .shadow(color: .black.opacity(backgroundImage == nil ? 0 : 0.45), radius: 3, y: 1)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity)
        .background {
            if let backgroundImage {
                GeometryReader { geo in
                    ZStack {
                        Image(uiImage: backgroundImage)
                            .resizable()
                            .scaledToFill()
                            .frame(width: geo.size.width, height: geo.size.height)
                            .scaleEffect(min(4, max(1, state.coverScale)))
                            .offset(x: state.coverOffsetX * geo.size.width,
                                    y: state.coverOffsetY * geo.size.height)
                            .clipped()
                        // 暗色遮罩：照片保留可见，歌名/歌词/进度/按钮压在上面也读得清
                        LinearGradient(
                            colors: [.black.opacity(0.18), .black.opacity(0.34), .black.opacity(0.58)],
                            startPoint: .top, endPoint: .bottom)
                        LinearGradient(
                            colors: [.black.opacity(0.34), .black.opacity(0.04)],
                            startPoint: .leading, endPoint: .trailing)
                    }
                    .frame(width: geo.size.width, height: geo.size.height)
                    .clipped()
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .activityBackgroundTint(backgroundImage == nil
            ? widgetHex(state.colors.first ?? "312E81").opacity(0.55)
            : Color.black.opacity(0.35))
        .activitySystemActionForegroundColor(.white)
    }
}

struct CMusicLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: CMusicActivityAttributes.self) { context in
            // stale（后台定时器被系统挂起/更新被节流）也显示最后状态，
            // 不许清空成空白空壳；残留靠 App 启动清活动兜底
            LockScreenView(state: context.state)
        } dynamicIsland: { context in
            DynamicIsland {
                // 展开态封面不放 leading 侧翼：那块会被灵动岛摄像头/边缘遮挡裁切。
                // 封面进底部全宽区，和歌名歌手歌词一排，完整显示
                DynamicIslandExpandedRegion(.leading) {
                    if true {
                        Image(systemName: "music.note")
                        .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.85))
                            .padding(.leading, 6)
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if true {
                        StateIcon(playing: context.state.playing)
                            .padding(.trailing, 6)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    if true {
                        VStack(spacing: 8) {
                        HStack(spacing: 12) {
                            CoverView(state: context.state, size: 52)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(context.state.title).font(.headline).lineLimit(1)
                                Text(context.state.artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                if !context.state.lyric.isEmpty {
                                    Text(context.state.lyric)
                                        .font(.caption).foregroundStyle(.white.opacity(0.9))
                                        .lineLimit(1)
                                        .contentTransition(.opacity)
                                        .animation(.easeInOut(duration: 0.25), value: context.state.lyric)
                                }
                            }
                            Spacer()
                        }
                            ControlsView(state: context.state, big: 32)
                            ProgressLine(state: context.state)
                        }
                        .padding(.horizontal, 6)
                    }
                }
            } compactLeading: {
                if true {
                    // 紧凑态封面缩小一点并留边距，不贴摄像头/岛边缘被裁
                    CoverView(state: context.state, size: 20)
                        .padding(.leading, 2)
                }
            } compactTrailing: {
                if true {
                    StateIcon(playing: context.state.playing)
                }
            } minimal: {
                if true {
                    Image(systemName: context.state.playing ? "pause.fill" : "play.fill")
                        .foregroundStyle(widgetHex(context.state.colors.first ?? "7C3AED"))
                }
            }
            .keylineTint(widgetHex(context.state.colors.first ?? "7C3AED"))
        }
    }
}

@main
struct CMusicWidgetBundle: WidgetBundle {
    var body: some Widget {
        CMusicLiveActivity()
        CMusicLyricsWidget()
    }
}

// MARK: - 桌面歌词小组件（主屏幕/锁屏）
// 数据来自 App Group 共享区的快照（当前歌 + 整首歌词时间轴）。
// 系统限制小组件刷新次数：把接下来每一句歌词按句首时间预排成 timeline
// entries，系统到点自动换句，不靠频繁 reload，做到逐句实时。
// 切歌/暂停/拖进度时 App 主动 reload 重排。
struct LyricsSnapshot {
    var title = ""
    var artist = ""
    var playing = false
    var baseDate: Double = 0
    var basePlayhead: Double = 0
    var duration: Double = 0
    var colors: [String] = []
    var lines: [(time: Double, text: String)] = []
    static func load() -> LyricsSnapshot? {
        guard let data = UserDefaults(suiteName: "group.com.az.cmusic.player")?.data(forKey: "widgetSnapshot"),
              let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        var snap = LyricsSnapshot()
        snap.title = obj["title"] as? String ?? ""
        snap.artist = obj["artist"] as? String ?? ""
        snap.playing = obj["playing"] as? Bool ?? false
        snap.baseDate = (obj["baseDate"] as? NSNumber)?.doubleValue ?? 0
        snap.basePlayhead = (obj["basePlayhead"] as? NSNumber)?.doubleValue ?? 0
        snap.duration = (obj["duration"] as? NSNumber)?.doubleValue ?? 0
        snap.colors = obj["colors"] as? [String] ?? []
        if let raw = obj["lines"] as? [[String: Any]] {
            snap.lines = raw.compactMap { d in
                guard let t = (d["t"] as? NSNumber)?.doubleValue else { return nil }
                return (time: t, text: d["x"] as? String ?? "")
            }.sorted { $0.time < $1.time }
        }
        return snap.title.isEmpty ? nil : snap
    }
    func playhead(at date: Date) -> Double {
        playing ? basePlayhead + max(0, date.timeIntervalSince1970 - baseDate) : basePlayhead
    }
    func lineIndex(at date: Date) -> Int {
        let now = playhead(at: date)
        var idx = -1
        for (i, line) in lines.enumerated() where line.time <= now { idx = i }
        return idx
    }
}

struct LyricsEntry: TimelineEntry {
    var date: Date
    var snap: LyricsSnapshot?
    var lineIndex: Int
}

struct LyricsProvider: TimelineProvider {
    func placeholder(in context: Context) -> LyricsEntry {
        LyricsEntry(date: Date(), snap: nil, lineIndex: -1)
    }
    func getSnapshot(in context: Context, completion: @escaping (LyricsEntry) -> Void) {
        let snap = LyricsSnapshot.load()
        completion(LyricsEntry(date: Date(), snap: snap, lineIndex: snap?.lineIndex(at: Date()) ?? -1))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<LyricsEntry>) -> Void) {
        let now = Date()
        guard let snap = LyricsSnapshot.load() else {
            let next = now.addingTimeInterval(900)
            completion(Timeline(entries: [LyricsEntry(date: now, snap: nil, lineIndex: -1)], policy: .after(next)))
            return
        }
        var entries = [LyricsEntry(date: now, snap: snap, lineIndex: snap.lineIndex(at: now))]
        if snap.playing {
            // 接下来每一句预排一个 entry（最多 40 句），到点系统自动换句
            let head = snap.playhead(at: now)
            for (i, line) in snap.lines.enumerated() where line.time > head + 0.05 {
                entries.append(LyricsEntry(date: now.addingTimeInterval(line.time - head), snap: snap, lineIndex: i))
                if entries.count >= 41 { break }
            }
        }
        let reloadAt = (entries.last?.date ?? now).addingTimeInterval(5)
        completion(Timeline(entries: entries, policy: .after(reloadAt)))
    }
}

struct LyricsWidgetView: View {
    var entry: LyricsEntry
    @Environment(\.widgetFamily) var family
    var current: String {
        guard let snap = entry.snap else { return "还没有播放" }
        if entry.lineIndex >= 0, entry.lineIndex < snap.lines.count {
            let text = snap.lines[entry.lineIndex].text
            return text.isEmpty ? snap.title : text
        }
        return snap.lines.first?.text ?? snap.title
    }
    var nextLine: String {
        guard let snap = entry.snap else { return "" }
        let i = entry.lineIndex + 1
        return i >= 0 && i < snap.lines.count ? snap.lines[i].text : ""
    }
    var body: some View {
        Group {
            switch family {
            case .accessoryInline:
                Text(current)
            case .accessoryCircular:
                VStack(spacing: 1) {
                    Image(systemName: entry.snap?.playing == true ? "waveform" : "music.note")
                        .font(.system(size: 16, weight: .semibold))
                    Text(entry.snap?.title ?? "C Music").font(.system(size: 9)).lineLimit(1)
                }
            case .accessoryRectangular:
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.snap?.title ?? "C Music").font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                    Text(current).font(.system(size: 15, weight: .semibold)).lineLimit(2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            case .systemMedium:
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Image(systemName: entry.snap?.playing == true ? "waveform" : "pause.fill")
                            .font(.caption).foregroundStyle(.white.opacity(0.85))
                        Text(entry.snap.map { "\($0.title) · \($0.artist)" } ?? "C Music")
                            .font(.caption).foregroundStyle(.white.opacity(0.85)).lineLimit(1)
                    }
                    Text(current).font(.system(size: 22, weight: .bold)).foregroundStyle(.white).lineLimit(2)
                    if !nextLine.isEmpty {
                        Text(nextLine).font(.system(size: 15)).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            default:
                VStack(alignment: .leading, spacing: 6) {
                    Text(entry.snap?.title ?? "C Music").font(.caption).foregroundStyle(.white.opacity(0.85)).lineLimit(1)
                    Text(current).font(.system(size: 19, weight: .bold)).foregroundStyle(.white).lineLimit(3)
                    Spacer(minLength: 0)
                    Image(systemName: entry.snap?.playing == true ? "waveform" : "pause.fill")
                        .font(.caption).foregroundStyle(.white.opacity(0.85))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            }
        }
        .containerBackground(for: .widget) {
            if family == .accessoryInline || family == .accessoryCircular || family == .accessoryRectangular {
                Color.clear
            } else {
                LinearGradient(colors: (entry.snap?.colors.isEmpty == false ? entry.snap!.colors : ["312E81", "7C3AED"]).map(widgetHex),
                               startPoint: .topLeading, endPoint: .bottomTrailing)
            }
        }
    }
}

struct CMusicLyricsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "CMusicLyricsWidget", provider: LyricsProvider()) { entry in
            LyricsWidgetView(entry: entry)
        }
        .configurationDisplayName("桌面歌词")
        .description("主屏幕/锁屏显示当前歌词，逐句更新")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryInline, .accessoryCircular])
    }
}
