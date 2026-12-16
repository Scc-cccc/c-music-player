import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

func widgetHex(_ s: String) -> Color {
    var v: UInt64 = 0
    Scanner(string: s).scanHexInt64(&v)
    return Color(red: Double((v >> 16) & 255) / 255, green: Double((v >> 8) & 255) / 255, blue: Double(v & 255) / 255)
}

struct CoverView: View {
    var state: CMusicActivityAttributes.ContentState
    var size: CGFloat
    var body: some View {
        Group {
            if let data = state.coverData, let ui = UIImage(data: data) {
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
        Image(systemName: playing ? "waveform" : "pause.fill")
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(.white)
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
    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 12) {
                CoverView(state: state, size: 52)
                VStack(alignment: .leading, spacing: 2) {
                    Text(state.title).font(.headline).lineLimit(1)
                    Text(state.album.isEmpty ? state.artist : "\(state.artist) · \(state.album)")
                        .font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                    if !state.lyric.isEmpty {
                        Text(state.lyric).font(.caption).foregroundStyle(.white.opacity(0.85)).lineLimit(1)
                            .contentTransition(.opacity)
                            .animation(.easeInOut(duration: 0.25), value: state.lyric)
                    }
                }
                Spacer()
            }
            ProgressLine(state: state)
            ControlsView(state: state, big: 34)
        }
        .padding(14)
        .activityBackgroundTint(widgetHex(state.colors.first ?? "312E81").opacity(0.55))
        .activitySystemActionForegroundColor(.white)
    }
}

struct CMusicLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: CMusicActivityAttributes.self) { context in
            LockScreenView(state: context.state)
        } dynamicIsland: { context in
            DynamicIsland {
                // 展开态封面不放 leading 侧翼：那块会被灵动岛摄像头/边缘遮挡裁切。
                // 封面进底部全宽区，和歌名歌手歌词一排，完整显示
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: "music.note")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.85))
                        .padding(.leading, 6)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    StateIcon(playing: context.state.playing)
                        .padding(.trailing, 6)
                }
                DynamicIslandExpandedRegion(.bottom) {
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
            } compactLeading: {
                // 紧凑态封面缩小一点并留边距，不贴摄像头/岛边缘被裁
                CoverView(state: context.state, size: 20)
                    .padding(.leading, 2)
            } compactTrailing: {
                StateIcon(playing: context.state.playing)
            } minimal: {
                Image(systemName: context.state.playing ? "music.note" : "pause.fill")
                    .foregroundStyle(widgetHex(context.state.colors.first ?? "7C3AED"))
            }
            .keylineTint(widgetHex(context.state.colors.first ?? "7C3AED"))
        }
    }
}

@main
struct CMusicWidgetBundle: WidgetBundle {
    var body: some Widget {
        CMusicLiveActivity()
    }
}
