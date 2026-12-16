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
    var colors: [String]
    var size: CGFloat
    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.22)
            .fill(LinearGradient(colors: (colors.isEmpty ? ["7C3AED"] : colors).map(widgetHex),
                                 startPoint: .topLeading, endPoint: .bottomTrailing))
            .frame(width: size, height: size)
            .overlay(
                Image(systemName: "music.note")
                    .font(.system(size: size * 0.42, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.92))
            )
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

struct LockScreenView: View {
    var state: CMusicActivityAttributes.ContentState
    var body: some View {
        HStack(spacing: 12) {
            CoverView(colors: state.colors, size: 52)
            VStack(alignment: .leading, spacing: 2) {
                Text(state.title).font(.headline).lineLimit(1)
                Text(state.album.isEmpty ? state.artist : "\(state.artist) · \(state.album)")
                    .font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                ProgressLine(state: state)
            }
            Button(intent: CMusicPlayPauseIntent()) {
                Image(systemName: state.playing ? "pause.circle.fill" : "play.circle.fill")
                    .font(.system(size: 34))
                    .foregroundStyle(.white)
            }
            .buttonStyle(.plain)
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
                    CoverView(colors: context.state.colors, size: 44)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Button(intent: CMusicPlayPauseIntent()) {
                        Image(systemName: context.state.playing ? "pause.circle.fill" : "play.circle.fill")
                            .font(.system(size: 30))
                            .foregroundStyle(.white)
                    }
                    .buttonStyle(.plain)
                    .padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(spacing: 1) {
                        Text(context.state.title).font(.headline).lineLimit(1)
                        Text(context.state.artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    ProgressLine(state: context.state)
                        .padding(.horizontal, 4)
                }
            } compactLeading: {
                CoverView(colors: context.state.colors, size: 22)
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
