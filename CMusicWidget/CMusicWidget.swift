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
                Image(uiImage: ui).resizable().scaledToFill()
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
        .clipShape(RoundedRectangle(cornerRadius: size * 0.22))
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
                DynamicIslandExpandedRegion(.leading) {
                    CoverView(state: context.state, size: 44)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    StateIcon(playing: context.state.playing)
                        .padding(.trailing, 6)
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(spacing: 1) {
                        Text(context.state.title).font(.headline).lineLimit(1)
                        Text(context.state.artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 7) {
                        if !context.state.lyric.isEmpty {
                            Text(context.state.lyric)
                                .font(.caption).foregroundStyle(.white.opacity(0.9))
                                .lineLimit(1).multilineTextAlignment(.center)
                        }
                        ControlsView(state: context.state, big: 32)
                        ProgressLine(state: context.state)
                    }
                    .padding(.horizontal, 4)
                }
            } compactLeading: {
                CoverView(state: context.state, size: 22)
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
