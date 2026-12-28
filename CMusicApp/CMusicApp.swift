import SwiftUI
import ActivityKit
import UIKit
import AVFoundation
import JavaScriptCore
import WebKit
import CryptoKit
import CoreImage.CIFilterBuiltins
import WidgetKit
import MediaToolbox
import MediaPlayer
import PhotosUI
import Photos
import ImageIO
import UniformTypeIdentifiers

struct Song: Identifiable, Codable, Hashable {
    var id: String; var title: String; var artist: String; var album: String
    var colors: [String]; var lyrics: [String]; var platform: String = ""
    var url: String? = nil
    var source: String = ""
    var rawId: String = ""
    var hash: String = ""
    var img: String = ""
    var durationSec: Double = 0
    // 添加日期（epoch 秒）：平台歌单接口有就填，收藏时记收藏时间；没有为 nil，
    // 排序时退回歌单原顺序（平台默认顺序本身就是添加顺序）
    var addedAt: Double? = nil
    // 进待放的先后序号（epoch 秒 + 位置小数），待放恢复默认顺序用
    var queueSeq: Double? = nil
}

// 歌曲排序：默认顺序 / 添加日期 / 歌名，升降序可切换，选择存本地
enum SongSortMode: String {
    case original, addedDate, title
    var label: String {
        switch self {
        case .original: return "默认顺序"
        case .addedDate: return "添加日期"
        case .title: return "歌名"
        }
    }
}

// 锁屏/灵动岛显示方式：App 蓝色卡 = 自有 Live Activity（大封面/歌词），
// 系统卡 = iOS Now Playing 元数据驱动的系统播放卡/灵动岛媒体显示，
// 都显示 = 两套并存（会重复）。默认 App 蓝色，设置里可改，立即生效。
enum LockScreenDisplayMode: String, CaseIterable, Identifiable {
    case app, system, both
    var id: String { rawValue }
    var label: String {
        switch self {
        case .app: return "App 蓝色卡"
        case .system: return "系统卡"
        case .both: return "都显示"
        }
    }
    var showsLiveActivity: Bool { self != .system }
    var showsSystemCard: Bool { self != .app }
}

func sortedSongs(_ songs: [Song], mode: SongSortMode, ascending: Bool) -> [Song] {
    let indexed = Array(songs.enumerated())
    func finish(_ items: [(offset: Int, element: Song)]) -> [Song] { items.map { $0.element } }
    switch mode {
    case .original:
        return songs
    case .title:
        return finish(indexed.sorted { a, b in
            let c = a.element.title.localizedStandardCompare(b.element.title)
            if c != .orderedSame { return ascending ? c == .orderedAscending : c == .orderedDescending }
            let d = a.element.artist.localizedStandardCompare(b.element.artist)
            if d != .orderedSame { return ascending ? d == .orderedAscending : d == .orderedDescending }
            return a.offset < b.offset
        })
    case .addedDate:
        // 多数歌有真实添加日期才按日期排；没有就按歌单原顺序（添加顺序）正/反排
        let dated = songs.filter { $0.addedAt != nil }.count
        if dated >= max(2, songs.count / 2) {
            return finish(indexed.sorted { a, b in
                let da = a.element.addedAt ?? 0
                let db = b.element.addedAt ?? 0
                if da != db { return ascending ? da < db : da > db }
                return a.offset < b.offset
            })
        }
        return ascending ? songs : Array(songs.reversed())
    }
}

// 排序菜单：默认顺序 / 添加日期升序降序 / 歌名升序降序，选中打勾
struct SongSortMenu: View {
    @Binding var modeRaw: String
    @Binding var ascending: Bool
    var onPick: (SongSortMode, Bool) -> Void = { _, _ in }
    @State private var taps = 0
    private var currentLabel: String {
        let mode = SongSortMode(rawValue: modeRaw) ?? .original
        if mode == .original { return mode.label }
        return mode.label + (ascending ? " ↑" : " ↓")
    }
    var body: some View {
        Menu {
            Button { pick(.original, true) } label: {
                Label("默认顺序", systemImage: modeRaw == SongSortMode.original.rawValue ? "checkmark" : "list.number")
            }
            Button { pick(.addedDate, true) } label: {
                Label("添加日期升序", systemImage: isPicked(.addedDate, true) ? "checkmark" : "calendar")
            }
            Button { pick(.addedDate, false) } label: {
                Label("添加日期降序", systemImage: isPicked(.addedDate, false) ? "checkmark" : "calendar")
            }
            Button { pick(.title, true) } label: {
                Label("歌名升序", systemImage: isPicked(.title, true) ? "checkmark" : "textformat")
            }
            Button { pick(.title, false) } label: {
                Label("歌名降序", systemImage: isPicked(.title, false) ? "checkmark" : "textformat")
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "arrow.up.arrow.down")
                    .symbolEffect(.bounce, value: taps)
                Text(currentLabel).font(.caption)
            }
        }
    }
    private func isPicked(_ mode: SongSortMode, _ asc: Bool) -> Bool {
        modeRaw == mode.rawValue && ascending == asc
    }
    private func pick(_ mode: SongSortMode, _ asc: Bool) {
        Haptics.tap()
        taps += 1
        modeRaw = mode.rawValue
        ascending = asc
        onPick(mode, asc)
    }
}

let emptySong = Song(id: "empty", title: "还没有选歌", artist: "去歌单或搜索选一首", album: "", colors: ["312E81", "7C3AED", "0EA5E9"], lyrics: [], platform: "")

// 封面链接归一化：网易云 picUrl 是 http（ATS 直接拦，AsyncImage/取色全失败）、酷狗带 {size} 占位、有的协议相对
func coverURL(_ raw: String) -> URL? {
    var t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    if t.isEmpty { return nil }
    t = t.replacingOccurrences(of: "{size}", with: "300")
    if t.hasPrefix("//") { t = "https:" + t }
    if t.hasPrefix("http://") { t = "https://" + String(t.dropFirst(7)) }
    if t.contains("music.126.net"), !t.contains("?") { t += "?param=300y300" }
    return URL(string: t)
}


func hex(_ s:String)->Color{
    var v:UInt64=0; Scanner(string:s).scanHexInt64(&v)
    return Color(red:Double((v>>16)&255)/255,green:Double((v>>8)&255)/255,blue:Double(v&255)/255)
}

// 按钮触感：主要按钮点按震动。80ms 内去重，避免按压+动作重复震
@MainActor enum Haptics {
    private static var last = Date.distantPast
    static func tap(_ style: UIImpactFeedbackGenerator.FeedbackStyle = .light) {
        let now = Date()
        guard now.timeIntervalSince(last) > 0.08 else { return }
        last = now
        let g = UIImpactFeedbackGenerator(style: style)
        g.prepare()
        g.impactOccurred()
    }
}


// 歌曲缓存：播放过的歌曲下载到本地（Caches/songcache），下次播同一首直接走本地文件，
// 不再走音源解析/流式。设置里可开关、看占用、调上限、一键清理。关掉后不读不写，已缓存文件保留。
// 上限默认不限（0），可选 200MB/500MB/1GB/2GB/5GB/8GB/10GB；超限自动删最久没播的（播放命中会刷新文件时间）
@MainActor final class SongCache: ObservableObject {
    static let shared = SongCache()
    static let limitOptions: [Int] = [200, 500, 1024, 2048, 5120, 8192, 10240, 0]
    @Published var enabled: Bool = UserDefaults.standard.object(forKey: "cacheEnabled") as? Bool ?? true
    @Published var limitMB: Int = UserDefaults.standard.integer(forKey: "cacheLimitMB")
    @Published var totalBytes: Int64 = 0
    @Published var songCount: Int = 0
    private var downloading: Set<String> = []
    // 等同一首歌下载完的回调（点歌词等本地精确 seek 用）：下载已在飞时
    // 不重复下，挂到这里，下好统一通知
    private var downloadWaiters: [String: [@MainActor (URL?) -> Void]] = [:]
    // 缓存关着时点歌词定位用的临时文件目录：不算缓存、不占缓存统计，
    // 只为 seek 落点精确，系统随时可清
    private var seekDir: URL {
        let d = FileManager.default.temporaryDirectory.appendingPathComponent("seekcache", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }
    private var dir: URL {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first!
        let d = base.appendingPathComponent("songcache", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }
    init() { refreshStats(); enforceLimit() }
    func setEnabled(_ on: Bool) {
        enabled = on
        applyEnabled()
    }
    func applyEnabled() {
        UserDefaults.standard.set(enabled, forKey: "cacheEnabled")
    }
    func setLimitMB(_ mb: Int) {
        limitMB = mb
        applyLimitMB()
    }
    func applyLimitMB() {
        UserDefaults.standard.set(limitMB, forKey: "cacheLimitMB")
        enforceLimit()
    }
    static func limitLabel(_ mb: Int) -> String {
        if mb == 0 { return "不限" }
        if mb >= 1024 { return "\(mb / 1024) GB（\(mb) MB）" }
        return "\(mb) MB"
    }
    // 超过上限就从最久没播的开始删，直到回到上限内；刚下好的那首不删（单首比上限还大则不缓存）
    func enforceLimit(protecting protectedKey: String? = nil) {
        guard limitMB > 0 else { refreshStats(); return }
        let limitBytes = Int64(limitMB) * 1024 * 1024
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey])) ?? []
        var items: [(url: URL, size: Int64, date: Date)] = files.map { f in
            let v = try? f.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
            return (f, Int64(v?.fileSize ?? 0), v?.contentModificationDate ?? .distantPast)
        }
        var total = items.reduce(Int64(0)) { $0 + $1.size }
        if total > limitBytes {
            items.sort { $0.date < $1.date }
            for item in items {
                if total <= limitBytes { break }
                if let pk = protectedKey, item.url.deletingPathExtension().lastPathComponent == pk { continue }
                try? FileManager.default.removeItem(at: item.url)
                total -= item.size
            }
        }
        refreshStats()
    }
    // 歌曲 id 已带平台前缀（wy/tx/kg/qs），做缓存键；非法字符换 _
    private func key(_ song: Song) -> String {
        song.id.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? String($0) : "_" }.joined()
    }
    private func findFile(in folder: URL, key k: String) -> URL? {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        return files.first {
            $0.deletingPathExtension().lastPathComponent == k &&
                ((try? $0.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0) > 10240
        }
    }
    // 缓存键带音质：选了无损不能命中之前缓存的 128k 文件，反之亦然
    func localURL(for song: Song, quality: String = "320k") -> URL? {
        guard enabled else { return nil }
        let k = key(song) + "_" + quality
        guard !k.isEmpty, k != "empty" else { return nil }
        let hit = findFile(in: dir, key: k)
        // 命中播放就刷新文件时间，超限清理时按最久没播的先删
        if let hit = hit {
            try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: hit.path)
        }
        return hit
    }
    // 任一音质的缓存文件（优先当前音质）：解析降级时缓存按实际音质存，
    // 只查当前音质会漏掉已下好的文件，点歌词就没法切本地精确 seek
    func localURLAnyQuality(for song: Song, preferred: String) -> URL? {
        for q in [preferred, "flac", "320k", "128k"] {
            if let u = localURL(for: song, quality: q) { return u }
        }
        return nil
    }
    // 点歌词定位用的本地文件：缓存文件优先，缓存关着时用临时下载文件。
    // 不受缓存开关限制——开关管的是要不要长期存歌，不是 seek 要不要准
    func seekLocalURL(for song: Song, preferred: String) -> URL? {
        if let u = localURLAnyQuality(for: song, preferred: preferred) { return u }
        for q in [preferred, "flac", "320k", "128k"] {
            if let u = findFile(in: seekDir, key: key(song) + "_" + q) { return u }
        }
        return nil
    }
    // 播放时后台下载一份到缓存；已缓存/正在下/开关关则跳过
    func cache(song: Song, from urlString: String, quality: String = "320k") {
        guard enabled else { return }
        downloadForSeek(song: song, from: urlString, quality: quality) { _ in }
    }
    // 下载整首到本地（缓存开着进缓存目录，关着进临时目录），下好回调本地
    // 文件，失败回调 nil。点歌词等它下好再本地精确 seek，落点才准。
    // 旧逻辑只用桌面 UA 下一次、失败静默：音源链接常对 UA 敏感（流式能播、
    // 桌面 UA 下载却 403），下载永远失败，切本地校正就永远不触发，点歌词
    // 一直是流式估算落点（内容滞后报时，歌词偏快，越靠后偏越多）。
    // 现在桌面 UA / 无 UA / iPhone UA 轮流试，200/206 都收，文件太小不收。
    func downloadForSeek(song: Song, from urlString: String, quality: String = "320k",
                         completion: @escaping @MainActor (URL?) -> Void) {
        if let local = seekLocalURL(for: song, preferred: quality) { completion(local); return }
        guard !urlString.hasPrefix("file:"), let url = URL(string: urlString) else { completion(nil); return }
        let k = key(song) + "_" + quality
        let kbase = key(song)
        guard !k.isEmpty, k != "empty" else { completion(nil); return }
        if downloading.contains(where: { $0 == kbase + "_flac" || $0 == kbase + "_320k" || $0 == kbase + "_128k" }) {
            downloadWaiters[kbase, default: []].append(completion)
            return
        }
        downloading.insert(k)
        let destDir = enabled ? dir : seekDir
        Task {
            var saved: URL? = nil
            let uas: [String?] = [PlatformAPI.desktopUA, nil,
                "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"]
            for ua in uas {
                var req = URLRequest(url: url)
                if let ua = ua { req.setValue(ua, forHTTPHeaderField: "User-Agent") }
                guard let (tmp, resp) = try? await URLSession.shared.download(for: req) else { continue }
                let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
                let size = Int64((try? tmp.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0)
                guard code == 200 || code == 206, size > 10240 else {
                    try? FileManager.default.removeItem(at: tmp)
                    continue
                }
                let dest = destDir.appendingPathComponent("\(k).\(Self.audioExt(url: url, mime: resp.mimeType))")
                try? FileManager.default.removeItem(at: dest)
                do { try FileManager.default.moveItem(at: tmp, to: dest) } catch { continue }
                // 单首就比缓存上限还大：不进缓存（临时定位文件不受上限管）
                if enabled, limitMB > 0, size > Int64(limitMB) * 1024 * 1024 {
                    try? FileManager.default.removeItem(at: dest)
                    refreshStats()
                    break
                }
                if enabled { enforceLimit(protecting: k) }
                saved = dest
                break
            }
            downloading.remove(k)
            let waiters = downloadWaiters.removeValue(forKey: kbase) ?? []
            completion(saved)
            for w in waiters { w(saved) }
        }
    }
    private static func audioExt(url: URL, mime: String?) -> String {
        let e = url.pathExtension.lowercased()
        if ["mp3", "m4a", "aac", "flac", "wav", "ogg", "opus"].contains(e) { return e }
        switch mime ?? "" {
        case "audio/mpeg": return "mp3"
        case "audio/mp4", "audio/x-m4a": return "m4a"
        case "audio/aac": return "aac"
        case "audio/flac", "audio/x-flac": return "flac"
        case "audio/ogg": return "ogg"
        default: return "mp3"
        }
    }
    func clear() {
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        for f in files { try? FileManager.default.removeItem(at: f) }
        refreshStats()
    }
    func refreshStats() {
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        var total: Int64 = 0
        for f in files { total += Int64((try? f.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0) }
        totalBytes = total
        songCount = files.count
    }
    var sizeText: String { ByteCountFormatter.string(fromByteCount: totalBytes, countStyle: .file) }
}

// 音效（均衡器）：10 段 peaking EQ，挂在每个 AVPlayerItem 的 audioMix 处理 tap 上。
// 预设/开关改的是共享增益表，正在播的歌（包括 Crossfade 淡出层）立即生效，
// 不用重建播放器，不碰缓存/解析/过渡。原声或关掉时 tap 直接透传。
struct EQPreset: Identifiable {
    let id: String
    let label: String
    let gains: [Float]
    // 声场参数（全景环绕/HIFI现场/演唱会现场用）：width = 立体声展宽强度，
    // reverb = 模拟混响量，decay = 混响尾巴长度。普通均衡预设三项都是 0，
    // 只调频段增益。注意这是声场模拟，不是真环绕声道。
    var width: Float = 0
    var reverb: Float = 0
    var decay: Float = 0
}

enum EQShared {
    static let frequencies: [Double] = [32, 64, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]
    static var bandCount: Int { frequencies.count }
    // 增益表用裸指针：音频线程实时读，主线程写，不走 Swift 数组避免并发改写崩溃
    static let gainsPtr: UnsafeMutablePointer<Float> = {
        let p = UnsafeMutablePointer<Float>.allocate(capacity: 10)
        p.initialize(repeating: 0, count: 10)
        return p
    }()
    static let versionPtr: UnsafeMutablePointer<Int32> = {
        let p = UnsafeMutablePointer<Int32>.allocate(capacity: 1)
        p.initialize(to: 0)
        return p
    }()
    static let enabledPtr: UnsafeMutablePointer<Int32> = {
        let p = UnsafeMutablePointer<Int32>.allocate(capacity: 1)
        p.initialize(to: 1)
        return p
    }()
    // 声场参数表：[0] 立体声展宽 [1] 混响量 [2] 混响衰减，同样裸指针给音频线程读
    static let paramsPtr: UnsafeMutablePointer<Float> = {
        let p = UnsafeMutablePointer<Float>.allocate(capacity: 3)
        p.initialize(repeating: 0, count: 3)
        return p
    }()
    // 实时音频电平（波浪进度条随节奏起伏用）：音频线程在 tap 里算 RMS 后写，
    // 主线程读。同样裸指针，避免音频线程碰 Swift 对象。level 已归一化 0...1
    // 并做过快攻慢放平滑；stamp 是最后一次写入的 systemUptime，主线程靠它
    // 判断电平是否新鲜（tap 被系统旁路时电平会停更）。
    static let levelPtr: UnsafeMutablePointer<Float> = {
        let p = UnsafeMutablePointer<Float>.allocate(capacity: 1)
        p.initialize(to: 0)
        return p
    }()
    static let levelStampPtr: UnsafeMutablePointer<Double> = {
        let p = UnsafeMutablePointer<Double>.allocate(capacity: 1)
        p.initialize(to: 0)
        return p
    }()
    static var level: Float { levelPtr.pointee }
    static var levelStamp: Double { levelStampPtr.pointee }
    // 歌词自动校准的人声能量包络：0.1 秒一个 bin，覆盖 15 分钟。音频线程在
    // tap 里按媒体时间（timeRange，不是墙钟，seek 后自动对齐）写人声频段
    // 均方功率，主线程读出来和歌词句首做相关对齐。每个 bin 带代次标记：
    // 切歌换代次，旧歌（含 Crossfade 淡出层）的能量不会记到新歌头上，
    // 也不用清数组。同样裸指针，音频线程不分配、不加锁。
    static let envCapacity = 9000
    static let envPowerPtr: UnsafeMutablePointer<Float> = {
        let p = UnsafeMutablePointer<Float>.allocate(capacity: envCapacity)
        p.initialize(repeating: 0, count: envCapacity)
        return p
    }()
    static let envCountPtr: UnsafeMutablePointer<Int32> = {
        let p = UnsafeMutablePointer<Int32>.allocate(capacity: envCapacity)
        p.initialize(repeating: 0, count: envCapacity)
        return p
    }()
    static let envGenPtr: UnsafeMutablePointer<Int32> = {
        let p = UnsafeMutablePointer<Int32>.allocate(capacity: envCapacity)
        p.initialize(repeating: 0, count: envCapacity)
        return p
    }()
    static let activeGenPtr: UnsafeMutablePointer<Int32> = {
        let p = UnsafeMutablePointer<Int32>.allocate(capacity: 1)
        p.initialize(to: 0)
        return p
    }()
    static var activeGen: Int32 { activeGenPtr.pointee }
    static func setActiveGen(_ gen: Int32) { activeGenPtr.pointee = gen }
    // 音频线程调用：只有当前歌的 tap 能写，淡出层/旧 item 的 tap 直接丢弃
    static func writeEnv(gen: Int32, time: Double, power: Float) {
        guard gen != 0, gen == activeGenPtr.pointee, time.isFinite, time >= 0 else { return }
        let bin = Int(time * 10)
        guard bin < envCapacity else { return }
        if envGenPtr[bin] != gen {
            envGenPtr[bin] = gen
            envPowerPtr[bin] = power
            envCountPtr[bin] = 1
        } else {
            envPowerPtr[bin] += power
            envCountPtr[bin] += 1
        }
    }
    // 主线程读：bin 的人声能量 dB，没覆盖到（没播过/seek 跳过/旧代次）返回 nil
    static func envDB(bin: Int, gen: Int32) -> Double? {
        guard bin >= 0, bin < envCapacity, envGenPtr[bin] == gen, envCountPtr[bin] > 0 else { return nil }
        let mean = Double(envPowerPtr[bin]) / Double(envCountPtr[bin])
        return max(-70, 10 * log10(max(mean, 0.000000001)))
    }
    static func envCoveredBins(gen: Int32) -> Int {
        var n = 0
        for bin in 0..<envCapacity where envGenPtr[bin] == gen && envCountPtr[bin] > 0 { n += 1 }
        return n
    }
    // 重新校准时清掉当前代次包络，逼着用新听到的音频重新算，不拿旧数据算出同一个结果
    static func clearEnv(gen: Int32) {
        for bin in 0..<envCapacity where envGenPtr[bin] == gen { envGenPtr[bin] = 0; envCountPtr[bin] = 0 }
    }
    // 音频线程调用：RMS 转 dB 再映射到 0...1（-45dB 以下算静音，-5dB 左右拉满），
    // 涨得快（跟鼓点）、落得慢（不抖），波浪起伏才跟得上节奏又不毛躁
    static func publishLevel(rms: Float) {
        let db = 20 * log10(max(rms, 0.00001))
        let norm = min(1, max(0, (db + 45) / 40))
        let prev = levelPtr.pointee
        let coeff: Float = norm > prev ? 0.55 : 0.18
        levelPtr.pointee = prev + (norm - prev) * coeff
        levelStampPtr.pointee = ProcessInfo.processInfo.systemUptime
    }
    static func update(gains: [Float], enabled: Bool, width: Float = 0, reverb: Float = 0, decay: Float = 0) {
        for i in 0..<10 { gainsPtr[i] = i < gains.count ? gains[i] : 0 }
        paramsPtr[0] = width
        paramsPtr[1] = reverb
        paramsPtr[2] = decay
        enabledPtr.pointee = enabled ? 1 : 0
        versionPtr.pointee &+= 1
    }
    static var isEnabled: Bool { enabledPtr.pointee != 0 }
    static var version: Int32 { versionPtr.pointee }
    static func gain(_ i: Int) -> Float { gainsPtr[i] }
    static func param(_ i: Int) -> Float { paramsPtr[i] }
}

final class EQTapContext {
    // 这个 tap 属于哪一代播放项（歌词自动校准包络归属 + 波浪电平归属）：
    // Crossfade 时旧歌 tap 代次不是当前代次，它的能量/电平一律不记
    var calibGen: Int32 = 0
    var sampleRate: Double = 44100
    var channels: Int = 2
    var interleaved = true
    var coeffs: [Float] = []
    var state: [Float] = []
    var version: Int32 = -1
    var flat = true
    var scale: Float = 1
    // 声场：立体声展宽 + Schroeder 模拟混响（4 路并联梳状 + 2 级全通，左右声道
    // 延迟错开去相关）。全景环绕/HIFI现场/演唱会现场三档靠这组参数拉开差距。
    var width: Float = 0
    var reverbMix: Float = 0
    var reverbDecay: Float = 0.8
    // 延迟线用一整块扁平数组 + 偏移/长度，音频线程逐采样改元素不触发数组拷贝
    private var combData: [Float] = []
    private var combOff: [Int] = []
    private var combLen: [Int] = []
    private var combIdx: [Int] = []
    private var combLP: [Float] = []
    private var apData: [Float] = []
    private var apOff: [Int] = []
    private var apLen: [Int] = []
    private var apIdx: [Int] = []
    // 人声频段（约 250Hz-3.4kHz）一阶高通+低通状态，自动校准包络用：
    // 全频 RMS 被鼓/贝斯主导，人声进入不明显；人声带能量在句首的上升才可测
    private var hpAlpha: Float = 0.966
    private var lpAlpha: Float = 0.38
    private var hpPrevIn: Float = 0
    private var hpPrevOut: Float = 0
    private var lpPrevOut: Float = 0
    func prepare(format: UnsafePointer<AudioStreamBasicDescription>) {
        let f = format.pointee
        sampleRate = f.mSampleRate > 0 ? f.mSampleRate : 44100
        hpAlpha = Float(1 / (1 + 2 * Double.pi * 250 / sampleRate))
        lpAlpha = Float(1 - exp(-2 * Double.pi * 3400 / sampleRate))
        hpPrevIn = 0; hpPrevOut = 0; lpPrevOut = 0
        channels = max(1, Int(f.mChannelsPerFrame))
        interleaved = (f.mFormatFlags & AudioFormatFlags(kAudioFormatFlagIsNonInterleaved)) == 0
        state = [Float](repeating: 0, count: channels * EQShared.bandCount * 4)
        // 混响延迟按采样率缩放（基准 44.1k 的经典 Schroeder 尺寸），左右各一套
        let ratio = sampleRate / 44100.0
        combData = []; combOff = []; combLen = []; combIdx = []; combLP = []
        for ch in 0..<2 {
            for base in [1557, 1617, 1491, 1422] {
                let len = max(16, Int(Double(base + ch * 23) * ratio))
                combOff.append(combData.count)
                combLen.append(len)
                combIdx.append(0)
                combLP.append(0)
                combData += [Float](repeating: 0, count: len)
            }
        }
        apData = []; apOff = []; apLen = []; apIdx = []
        for ch in 0..<2 {
            for base in [225, 556] {
                let len = max(8, Int(Double(base + ch * 17) * ratio))
                apOff.append(apData.count)
                apLen.append(len)
                apIdx.append(0)
                apData += [Float](repeating: 0, count: len)
            }
        }
        version = -1
    }
    // 单声道混响湿声：输入单声道和，输出该声道的湿信号
    private func reverbWet(_ input: Float, channel: Int) -> Float {
        var sum: Float = 0
        for c in 0..<4 {
            let i = channel * 4 + c
            let pos = combOff[i] + combIdx[i]
            let out = combData[pos]
            // 反馈回路里串一阶低通，尾巴越拖越暗，像真实房间
            combLP[i] = out * 0.3 + combLP[i] * 0.7
            combData[pos] = input + combLP[i] * reverbDecay
            combIdx[i] = combIdx[i] + 1 >= combLen[i] ? 0 : combIdx[i] + 1
            sum += out
        }
        var y = sum * 0.25
        for a in 0..<2 {
            let i = channel * 2 + a
            let pos = apOff[i] + apIdx[i]
            let delayed = apData[pos]
            let out = -y + delayed
            apData[pos] = y + delayed * 0.5
            apIdx[i] = apIdx[i] + 1 >= apLen[i] ? 0 : apIdx[i] + 1
            y = out
        }
        return y
    }
    // 增益变了才重算系数（RBJ peaking，Q = 1）；增强档位略降整体音量防破音
    func refreshIfNeeded() {
        let v = EQShared.version
        guard v != version else { return }
        version = v
        coeffs = [Float](repeating: 0, count: EQShared.bandCount * 5)
        var maxGain: Float = 0
        flat = true
        for band in 0..<EQShared.bandCount {
            let g = EQShared.gain(band)
            if g != 0 { flat = false }
            if g > maxGain { maxGain = g }
            let freq = EQShared.frequencies[band]
            let a = pow(10.0, Double(g) / 40.0)
            let w = 2.0 * Double.pi * freq / sampleRate
            let alpha = sin(w) / 2.0
            let cosw = cos(w)
            let b0 = 1 + alpha * a
            let b1 = -2 * cosw
            let b2 = 1 - alpha * a
            let a0 = 1 + alpha / a
            let a1 = -2 * cosw
            let a2 = 1 - alpha / a
            coeffs[band * 5] = Float(b0 / a0)
            coeffs[band * 5 + 1] = Float(b1 / a0)
            coeffs[band * 5 + 2] = Float(b2 / a0)
            coeffs[band * 5 + 3] = Float(a1 / a0)
            coeffs[band * 5 + 4] = Float(a2 / a0)
        }
        width = EQShared.param(0)
        reverbMix = EQShared.param(1)
        reverbDecay = EQShared.param(2) > 0 ? EQShared.param(2) : 0.8
        if width != 0 || reverbMix != 0 { flat = false }
        scale = maxGain > 0 ? Float(pow(10.0, -Double(maxGain) / 20.0 * 0.5)) : 1
        // 展宽/混响会抬高峰值，再略降一点防破音
        if width > 0 || reverbMix > 0 { scale *= 1 - min(0.25, width * 0.12 + reverbMix * 0.35) }
    }
    func filter(_ input: Float, channel: Int) -> Float {
        var x = input * scale
        for band in 0..<EQShared.bandCount {
            let c = band * 5
            let s = (channel * EQShared.bandCount + band) * 4
            let y = coeffs[c] * x + coeffs[c + 1] * state[s] + coeffs[c + 2] * state[s + 1]
                - coeffs[c + 3] * state[s + 2] - coeffs[c + 4] * state[s + 3]
            state[s + 1] = state[s]
            state[s] = x
            state[s + 3] = state[s + 2]
            state[s + 2] = y
            x = y
        }
        return x
    }
    // 一帧立体声：先各声道过 EQ，再做展宽（中/边）和混响湿声叠加；
    // 单声道只过 EQ + 一点混响。width/reverb 都为 0 时就是纯均衡。
    private func processFrame(_ lIn: Float, _ rIn: Float, stereo: Bool) -> (Float, Float) {
        var l = filter(lIn, channel: 0)
        var r = stereo ? filter(rIn, channel: 1) : l
        if stereo, width != 0 {
            let mid = (l + r) * 0.5
            let side = (l - r) * 0.5 * (1 + width)
            l = mid + side
            r = mid - side
        }
        if reverbMix != 0, !combData.isEmpty {
            let mono = (l + r) * 0.5
            l += reverbWet(mono, channel: 0) * reverbMix
            if stereo { r += reverbWet(mono, channel: 1) * reverbMix }
        }
        return (l, r)
    }
    // 算这一块音频的电平：全频 RMS 喂波浪进度条，人声频段均方功率按媒体
    // 时间写进自动校准包络。独立于均衡处理：音效关掉或原声（flat）时
    // process 会提前透传，但电平/包络照样要报；包络取 EQ 前的原声，
    // 换音效预设不影响校准。逐帧算（一块最多几千帧，音频线程开销可忽略），
    // 只看前两个声道。startTime 是这块音频在媒体时间轴上的起点（tap 的
    // timeRange），负数 = 拿不到时间，这块就不进包络。
    private func vocalPower(_ x: Float) -> Float {
        let hp = hpAlpha * (hpPrevOut + x - hpPrevIn)
        hpPrevIn = x
        hpPrevOut = hp
        lpPrevOut += lpAlpha * (hp - lpPrevOut)
        return lpPrevOut * lpPrevOut
    }
    private func meter(frames: Int, bufferList: UnsafeMutablePointer<AudioBufferList>, startTime: Double) {
        let abl = UnsafeMutableAudioBufferListPointer(bufferList)
        var sum: Float = 0
        var count = 0
        var vocalSum: Float = 0
        if interleaved, abl.count == 1 {
            let chs = max(1, Int(abl[0].mNumberChannels))
            guard let data = abl[0].mData else { return }
            let ptr = data.assumingMemoryBound(to: Float.self)
            for frame in 0..<frames {
                let base = frame * chs
                let l = ptr[base]
                let r = chs >= 2 ? ptr[base + 1] : l
                sum += l * l
                count += 1
                if chs >= 2 {
                    sum += r * r
                    count += 1
                }
                vocalSum += vocalPower((l + r) * 0.5)
            }
        } else {
            guard abl.count >= 1, let data0 = abl[0].mData else { return }
            let ptr0 = data0.assumingMemoryBound(to: Float.self)
            var ptr1: UnsafeMutablePointer<Float>? = nil
            if abl.count >= 2, let data1 = abl[1].mData {
                ptr1 = data1.assumingMemoryBound(to: Float.self)
            }
            for frame in 0..<frames {
                let l = ptr0[frame]
                let r = ptr1?[frame] ?? l
                sum += l * l
                count += 1
                if ptr1 != nil {
                    sum += r * r
                    count += 1
                }
                vocalSum += vocalPower((l + r) * 0.5)
            }
        }
        guard count > 0, frames > 0 else { return }
        // 只有当前歌的 tap 报电平/写包络：Crossfade 淡出层不许污染新歌
        guard calibGen != 0, calibGen == EQShared.activeGen else { return }
        EQShared.publishLevel(rms: sqrt(sum / Float(count)))
        if startTime >= 0 {
            EQShared.writeEnv(gen: calibGen,
                              time: startTime + Double(frames) / sampleRate / 2,
                              power: vocalSum / Float(frames))
        }
    }
    func process(frames: Int, bufferList: UnsafeMutablePointer<AudioBufferList>, startTime: Double) {
        guard frames > 0 else { return }
        meter(frames: frames, bufferList: bufferList, startTime: startTime)
        guard EQShared.isEnabled else { return }
        refreshIfNeeded()
        guard !flat, state.count >= channels * EQShared.bandCount * 4 else { return }
        let abl = UnsafeMutableAudioBufferListPointer(bufferList)
        if interleaved, abl.count == 1 {
            let chs = max(1, Int(abl[0].mNumberChannels))
            guard let data = abl[0].mData else { return }
            let ptr = data.assumingMemoryBound(to: Float.self)
            let stereo = chs >= 2 && channels >= 2
            for frame in 0..<frames {
                let base = frame * chs
                let out = processFrame(ptr[base], stereo ? ptr[base + 1] : ptr[base], stereo: stereo)
                ptr[base] = out.0
                if stereo { ptr[base + 1] = out.1 }
                // 2 声道以上的多余声道只过 EQ，不参与声场
                if chs > 2 {
                    for ch in 2..<min(chs, channels) {
                        ptr[base + ch] = filter(ptr[base + ch], channel: ch)
                    }
                }
            }
        } else {
            let stereo = abl.count >= 2 && channels >= 2
            guard abl.count >= 1, let data0 = abl[0].mData else { return }
            let ptr0 = data0.assumingMemoryBound(to: Float.self)
            var ptr1: UnsafeMutablePointer<Float>? = nil
            if stereo, let data1 = abl[1].mData {
                ptr1 = data1.assumingMemoryBound(to: Float.self)
            }
            for frame in 0..<frames {
                let out = processFrame(ptr0[frame], ptr1?[frame] ?? ptr0[frame], stereo: ptr1 != nil)
                ptr0[frame] = out.0
                if let ptr1 = ptr1 { ptr1[frame] = out.1 }
            }
            if abl.count > 2 {
                for ch in 2..<min(abl.count, channels) {
                    guard let data = abl[ch].mData else { continue }
                    let ptr = data.assumingMemoryBound(to: Float.self)
                    for frame in 0..<frames {
                        ptr[frame] = filter(ptr[frame], channel: ch)
                    }
                }
            }
        }
    }
    static func makeTap(gen: Int32) -> MTAudioProcessingTap? {
        let ctx = EQTapContext()
        ctx.calibGen = gen
        let opaque = Unmanaged.passRetained(ctx).toOpaque()
        var callbacks = MTAudioProcessingTapCallbacks(
            version: kMTAudioProcessingTapCallbacksVersion_0,
            clientInfo: opaque,
            init: { _, clientInfo, tapStorageOut in
                tapStorageOut.pointee = clientInfo
            },
            finalize: { tap in
                Unmanaged<EQTapContext>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).release()
            },
            prepare: { tap, _, processingFormat in
                let c = Unmanaged<EQTapContext>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
                c.prepare(format: processingFormat)
            },
            unprepare: { _ in },
            process: { tap, numberFrames, _, bufferListInOut, numberFramesOut, flagsOut in
                // timeRange 是这块音频在媒体时间轴上的位置，自动校准包络靠它
                // 对齐播放位置（seek/缓冲后仍准，不用墙钟推）
                var timeRange = CMTimeRange(start: .invalid, duration: .invalid)
                let status = MTAudioProcessingTapGetSourceAudio(tap, numberFrames, bufferListInOut, flagsOut, &timeRange, numberFramesOut)
                guard status == noErr else { return }
                let c = Unmanaged<EQTapContext>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
                let start = timeRange.start.seconds
                c.process(frames: Int(numberFramesOut.pointee), bufferList: bufferListInOut,
                          startTime: start.isFinite ? start : -1)
            }
        )
        var tap: MTAudioProcessingTap?
        let status = MTAudioProcessingTapCreate(kCFAllocatorDefault, &callbacks, kMTAudioProcessingTapCreationFlag_PostEffects, &tap)
        guard status == noErr, let tap = tap else {
            Unmanaged<EQTapContext>.fromOpaque(opaque).release()
            return nil
        }
        return tap
    }
}

// 播放进度单独发布：以前 progress 和听歌时长挂在 Player 上每 0.1 秒发布，
// 所有观察 Player 的页面（设置/待放/歌单/主页）被迫 10fps 整页重绘，
// Form 里的开关/Picker/Menu 点按中途被重绘打断，表现为切换要点好几次才生效。
// 现在只有进度条和歌词两个小视图观察 clock，其余页面不再被进度刷新牵连。
@MainActor final class PlaybackClock: ObservableObject {
    @Published var progress: Double = 0
    // 真实播放秒数（定时器从 AVPlayer 读）：歌词判定用它，不用 progress * duration
    // 反推（duration 在标注时长/实际时长间切换时反推会跳，歌词就错位）
    @Published var seconds: Double = 0
}

// 分段校准的一段：start 是歌词时间轴上的段首（第一段 0），advance 是
// 这一段的提前量。音源版本间奏长短不同时偏移会在某段突然跳变，整首
// 一个偏移必然一段对一段错，分段后每段各测各的
struct LyricCalibSegment: Codable, Equatable {
    var start: Double
    var advance: Double
}
// 一段锚点的测量结果（锚点下标区间 + 提前量 + 平均上升）
struct CalibSegMeasure {
    var lo: Int
    var hi: Int
    var advance: Double
    var avgRise: Double
    var bestIndex: Int
}

// 后台任务保活盒：begin 同步拿到 id，end 幂等，过期回调自结束。
// 后台切歌解析/锁屏远程命令都靠它撑到真出声，否则当前歌一停、
// 没有音频在播，系统立刻挂起进程，解析 Task 被冻住要等回前台。
final class BackgroundTaskBox: @unchecked Sendable {
    private var id: UIBackgroundTaskIdentifier = .invalid
    private let lock = NSLock()
    init(name: String) {
        id = UIApplication.shared.beginBackgroundTask(withName: name) { [weak self] in
            self?.end()
        }
    }
    func end() {
        lock.lock()
        let cur = id
        id = .invalid
        lock.unlock()
        if cur != .invalid { UIApplication.shared.endBackgroundTask(cur) }
    }
}

@MainActor final class Player: ObservableObject {
    static let shared = Player()
    @Published var queue: [Song] = []
    @Published var index = 0
    @Published var playing = false
    let clock = PlaybackClock()
    var progress: Double {
        get { clock.progress }
        set { clock.progress = newValue }
    }
    @Published var msg = ""
    @Published var coverColors: [String] = []
    @Published var lyricLines: [LyricLine] = []
    @Published var lyricMsg = ""
    private var colorCache: [String: [String]] = [:]
    @Published var coverThumb: Data? = nil
    private var thumbCache: [String: Data] = [:]
    // App Group 高清封面文件当前对应的歌曲 id（锁屏大封面）
    private var coverFileId = ""
    // 系统卡封面缓存（比灵动岛 2.8KB 缩略图清楚）：下载封面时顺手留一份，
    // 或从 App Group 高清封面文件读；按歌曲 id 校验，防串上一首
    private var nowPlayingArtwork: UIImage?
    private var nowPlayingArtworkSongId = ""
    private var lastSentLyric = "\u{1}"
    private var lyricCache: [String: [LyricLine]] = [:]
    private var lyricCacheAt: [String: Date] = [:]
    // 歌词抓取代次：快速切歌 A→B→A 时旧 A 的迟到结果不能覆盖新 A，
    // 只比 song.id 挡不住这种同 id 竞态
    private var lyricFetchGeneration = 0
    private var lyricFetchTask: Task<Void, Never>?
    @Published var favorites: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "favs") ?? [])
    @Published var favSongs: [Song] = Player.loadFavSongs()
    @Published var sources: [String] = UserDefaults.standard.stringArray(forKey: "sources") ?? []
    @Published var repeatMode: Int = UserDefaults.standard.integer(forKey: "repeatMode")
    @Published var shuffle: Bool = UserDefaults.standard.bool(forKey: "shuffle")
    // 允许和其他应用同时播放（mixWithOthers），默认关，设置里单独开关
    @Published var mixWithOthers: Bool = UserDefaults.standard.bool(forKey: "mixWithOthers")
    // 切歌过渡（Crossfade）秒数：0 = 关，1-8 秒可调，默认 3 秒，设置里改
    @Published var crossfadeSec: Int = UserDefaults.standard.object(forKey: "crossfadeSec") as? Int ?? 3
    // 音质：128k 标准 / 320k 高 / flac 无损，默认 320k，设置里改；解析失败自动降级
    @Published var quality: String = UserDefaults.standard.string(forKey: "audioQuality") ?? "320k"
    // 桌面歌词小组件（主屏幕/锁屏 WidgetKit），默认开，设置里可关，状态保存
    @Published var desktopLyrics: Bool = UserDefaults.standard.object(forKey: "desktopLyrics") as? Bool ?? true
    // 悬浮歌词（灵动岛/锁屏实时活动）：iOS 不允许第三方 App 在其他 App 上方
    // 真悬浮窗，退出 App 后歌词只能显示在灵动岛和锁屏。默认开，设置里可关；
    // 关掉后灵动岛/锁屏只显示歌名歌手和控制按钮，不显示歌词
    @Published var floatingLyrics: Bool = UserDefaults.standard.object(forKey: "floatingLyrics") as? Bool ?? true
    // 锁屏显示选择：App 蓝色卡 / 系统卡 / 都显示，默认 App 蓝色；
    // 存本地重启保留，设置里切换立即启停 Live Activity 与系统元数据
    @Published var lockScreenDisplayMode: LockScreenDisplayMode =
        LockScreenDisplayMode(rawValue: UserDefaults.standard.string(forKey: "lockScreenDisplayMode") ?? "") ?? .app
    // 蓝色卡自定义照片背景版本：照片存 App Group custom-cover.jpg，
    // 版本存共享区，widget 按版本读图铺满整张锁屏卡；清除即恢复默认
    @Published var customCoverVersion: String =
        UserDefaults(suiteName: "group.com.az.cmusic.player")?.string(forKey: "customCoverVersion") ?? UserDefaults.standard.string(forKey: "customCoverVersion") ?? ""
    // 自定义背景宽幅小图兜底：自签可能剥掉 App Group，widget 读不到共享文件时
    // 靠 ContentState.coverData 内嵌这张小图铺背景，不至于设置了没显示
    var customCoverThumb: Data? = UserDefaults.standard.data(forKey: "customCoverThumb")
    // 蓝色卡背景预览调节：缩放 1-4x，偏移为卡宽/卡高的比例（-0.5~0.5），
    // 预览和锁屏卡同比例换算，调成什么样锁屏就是什么样；本地+共享区都存
    @Published var customCoverScale: Double = UserDefaults.standard.object(forKey: "customCoverScale") as? Double ?? 1
    @Published var customCoverOffsetX: Double = UserDefaults.standard.double(forKey: "customCoverOffsetX")
    @Published var customCoverOffsetY: Double = UserDefaults.standard.double(forKey: "customCoverOffsetY")
    // 歌词进度颜色（当前句已唱部分染色）：存 hex，设置里预设色 + 自定义取色，保存
    @Published var lyricColorHex: String = UserDefaults.standard.string(forKey: "lyricColorHex") ?? "34D399"
    // 歌词自动校准：播放时听人声能量包络与歌词句首对齐，测出这首歌的
    // 偏移（正 = 歌词提前显示，负 = 延后），按歌曲 id 持久化，下次直接用。
    // 不再有手动滑杆，也不再有全局校准（旧全局值会让每首歌一起错位，已弃用）。
    // 0.3.8 起分段校准：音源版本间奏长短不同时偏移会在某段突然跳变
    // （az 的 h3r3 从「掏空」开始偏），整首一个偏移必然一段对一段错；
    // 现在按锚点分段测偏移（最多 3 段），段界落在间奏后第一句。
    // lyricCalibSegments 是分段结果，lyricAdvanceOverrides 是旧版整首
    // 一个偏移（读时当一段用，测出分段后被分段结果取代）。测量要过
    // 严门槛且两次独立测量一致才存，宁可不校准不可校错。
    @Published var autoCalibEnabled: Bool = UserDefaults.standard.object(forKey: "lyricAutoCalib") as? Bool ?? true
    @Published var lyricAdvanceOverrides: [String: Double] = Player.loadLyricAdvanceOverrides()
    @Published var lyricCalibSegments: [String: [LyricCalibSegment]] = Player.loadLyricCalibSegments()
    // 当前生效的校准提前量（当前段的值；App 内歌词/岛判定读它，
    // 点歌词/小组件/岛调度按句所属段取已存值，同一口径）。
    // 播放中测出新值时它以 0.5 秒/秒平滑逼近目标，不跳行闪烁；
    // 切歌/跨段界直接到位。
    @Published var lyricAdvance: Double = 0
    private var lyricAdvanceTarget: Double = 0
    // 已认真听过但测不出可信偏移的歌（歌曲 id -> 时间戳）：不再反复试，
    // 避免每首歌每播一次都白算；重新校准按钮可清掉
    private var lyricCalibTried: [String: Double] = Player.loadLyricCalibTried()
    // 待确认的校准候选：第一次测出只记候选不应用，隔一段时间锚点变多后
    // 第二次测出且两者接近才存下应用；不一致就换新候选重新等确认
    private var calibCandidateSongId = ""
    private var calibCandidateSegments: [LyricCalibSegment] = []
    private var calibCandidateAt = Date.distantPast
    private var calibCandidateAnchors = 0
    // 上次测量时的歌曲 + 已覆盖锚点数：只在新锚点被包络覆盖时才测，
    // 已存校准也继续听后段（前段先存下整首偏移，后段跳变出现时改分段）
    private var lastCalibAnchorKey = ""
    // 当前播放位置落在第几段：跨段界直接切新段提前量，不平滑
    private var calibSegmentIndexAtPlayhead = 0
    // 当前播放项代次：tap 包络归属靠它区分新旧歌（Crossfade 淡出层不记账）
    private var calibGen: Int32 = 0
    private var lastCalibCheckAt = Date.distantPast
    // 歌词原始时间轴（未缩放）与对齐缩放：实际音频时长和平台标注时长差很多
    // （不同版本/剪辑）时按时长比整体缩放，原始轴留着避免反复缩放叠加漂移
    private var lyricBaseLines: [LyricLine] = []
    private var lyricScale: Double = 1
    private var lyricAlignSongId = ""
    private var lyricAlignCheckedDuration: Double = 0
    // 精确 seek 代次：新 seek/切歌作废旧 seek 的重试，免得旧目标后到把位置拽回去
    private var seekGeneration = 0
    private var lastSeekAttemptAt = Date.distantPast
    // pendingSeek 的出发位置与补跳期限：区分「seek 没落稳」和「已落稳并播过去了」，
    // 免得定时器把已经播过去的位置又拽回旧目标
    private var pendingSeekFrom: Double = 0
    private var pendingSeekDeadline = Date.distantPast
    // 一次 seek 是否还在飞（completion 没回来）。在飞时不许补跳重发
    // （重发会取消在飞的 seek 从头缓冲，零容差 seek 慢时被反复打断
    // 永远落不稳），歌词高亮也冻结在 seek 前位置，不抢跑到目标句
    private var seekInFlight = false
    // 流式 VBR seek 落点校正：远程 MP3/AAC 没有精确时间索引，AVPlayer 按
    // 平均码率估算字节位置落点，实际唱到的内容和 currentTime 报的时间
    // 差一段，且目标越靠后误差越大（点后面的歌词错得越多；顺序播放是
    // 逐帧解码所以正常）。落点验证也验不出来：currentTime 报的就是
    // 目标值。修法：点歌词先流式跳过去（不等待），同时确保整首下载到
    // 缓存，下载好就切本地文件（精确时长/时序资产）按当前应到位置
    // 重新精确 seek 一次，把内容真正对齐。seekCorrectionSongId 非空
    // 表示等缓存校正中，期限内每秒查一次缓存。
    private var seekCorrectionSongId = ""
    private var seekCorrectionDeadline = Date.distantPast
    private var lastSeekCorrectionCheckAt = Date.distantPast
    // 流式估算落点后，包络按报的时间打戳但内容偏了：这首歌本次播放的
    // 包络不能拿去自动校准并持久化（会把 seek 误差学成歌词偏移，
    // 下次顺序播也错）。切本地校正/切歌/重播后清除。
    private var calibSeekContaminatedSongId = ""
    // 点歌词防重复触发：滚动手势和按钮点击冲突时同一句可能连触发两次，
    // 0.6 秒内同歌同句的重复点击忽略（真想重听这句隔一下再点）
    private var lastLyricSeekKey = ""
    private var lastLyricSeekAt = Date.distantPast
    // 等下载后本地精确跳的代次：新 seek/切歌/暂停作废旧等待，免得下好后
    // 把位置拽到已经不要了的目标
    private var seekWaitGeneration = 0
    // 音效（均衡器预设）：默认开 + 原声（平直不调整），设置里改，切换立即生效
    @Published var eqEnabled: Bool = UserDefaults.standard.object(forKey: "eqEnabled") as? Bool ?? true
    @Published var eqPreset: String = UserDefaults.standard.string(forKey: "eqPreset") ?? "original"
    // 定时关闭（睡眠定时器）：选时长，到点淡出暂停。0 = 关；只在本次运行有效，
    // 不跨重启（重启后自动关，避免隔天莫名暂停）
    @Published var sleepMinutes = 0
    @Published var sleepEndText = ""
    private var sleepTask: Task<Void, Never>? = nil
    // 自定义背景：default = 封面取色，image / video = 相册选的图片/视频（文件存 App 支持目录，
    // 模式和文件名存本地，重启保留；设置里可恢复默认）
    @Published var bgMode: String = UserDefaults.standard.string(forKey: "bgMode") ?? "default"
    @Published var bgFileName: String = UserDefaults.standard.string(forKey: "bgFileName") ?? ""
    // 自定义背景调节：模糊 0-60、亮度 -1..1（负 = 变暗）滑杆调；
    // 缩放 0.5-4、位置偏移（pt）在设置预览上双指捏合缩放+双指拖动移动，
    // 实时预览（主页同源跟随），存本地重启保留。
    @Published var bgBlur: Double = UserDefaults.standard.double(forKey: "bgBlur")
    @Published var bgBrightness: Double = UserDefaults.standard.double(forKey: "bgBrightness")
    @Published var bgScale: Double = UserDefaults.standard.object(forKey: "bgScale") as? Double ?? 1
    @Published var bgOffsetX: Double = UserDefaults.standard.double(forKey: "bgOffsetX")
    @Published var bgOffsetY: Double = UserDefaults.standard.double(forKey: "bgOffsetY")
    static let eqPresets: [EQPreset] = [
        EQPreset(id: "original", label: "原声", gains: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]),
        EQPreset(id: "pop", label: "流行", gains: [-1, 2, 4, 4, 1, -1, -1, 0, 2, 3]),
        EQPreset(id: "rock", label: "摇滚", gains: [5, 4, 2, 0, -1, 0, 2, 3, 4, 5]),
        EQPreset(id: "jazz", label: "爵士", gains: [4, 3, 1, 2, -1, -1, 0, 1, 3, 4]),
        EQPreset(id: "classical", label: "古典", gains: [4, 3, 2, 0, -1, -1, 0, 2, 3, 4]),
        EQPreset(id: "bass", label: "低音增强", gains: [7, 6, 5, 3, 1, 0, 0, 0, 0, 0]),
        EQPreset(id: "vocal", label: "人声", gains: [-2, -1, 0, 2, 4, 4, 3, 1, 0, -1]),
        EQPreset(id: "electronic", label: "电子", gains: [6, 5, 2, 0, -1, 1, 0, 2, 4, 5]),
        // 声场三档：均衡曲线 + 立体声展宽 + 模拟混响（不是真环绕声道）
        EQPreset(id: "surround", label: "全景环绕", gains: [4, 3, 1, 0, -1, -2, -1, 1, 3, 4],
                 width: 0.9, reverb: 0.18, decay: 0.80),
        EQPreset(id: "hifi", label: "HIFI现场", gains: [3, 2, 1, 0, 0, 1, 2, 3, 4, 3],
                 width: 0.35, reverb: 0.10, decay: 0.72),
        EQPreset(id: "concert", label: "演唱会现场", gains: [6, 5, 3, 1, 0, 0, 1, 2, 3, 2],
                 width: 0.6, reverb: 0.38, decay: 0.88),
    ]
    // 累计听歌时长（秒）：本地统计真出声的播放时间，账户页置顶显示
    var totalListenSec: Double = UserDefaults.standard.double(forKey: "totalListenSec")
    @Published var totalListenDisplay: Double = UserDefaults.standard.double(forKey: "totalListenSec")
    private var lastTickAt: Date? = nil
    private var unsavedListenSec: Double = 0
    private var lastWidgetKey = ""
    private var lastWidgetBaseDate: Double = 0
    private var lastWidgetBasePlayhead: Double = 0
    struct QualityOption: Identifiable { let id: String; let label: String }
    static let qualityOptions: [QualityOption] = [
        QualityOption(id: "128k", label: "标准 128k"),
        QualityOption(id: "320k", label: "高 320k"),
        QualityOption(id: "flac", label: "无损 FLAC"),
    ]
    private var av: AVPlayer?
    private var loadedURL = ""
    private var loadedSongId = ""
    // Crossfade 时正在淡出的上一首播放器（新歌淡入的同时它淡出，淡完停掉）
    private var outgoing: AVPlayer?
    private var fadeTask: Task<Void, Never>?
    // 被占用/被其他应用打断时记下当前歌和位置：恢复时点播放继续这首同位置，
    // 不许自动跳下一首（自动跳歌只用于正常播放时解析失败）
    private var interruptedSongId = ""
    private var interruptedPosition: Double = 0
    private var pendingSeek: Double? = nil
    private var timer: Timer?
    private var liveActivity: Activity<CMusicActivityAttributes>?
    // 启动时上一进程残留的活动 id（正在结束，不许领养）和正在结束的
    // 多余活动 id（防每句歌词同步都重复发结束）
    private var leftoverActivityIds: Set<String> = []
    private var endingActivityIds: Set<String> = []
    // 灵动岛心跳：播放中每 30 秒同步一次刷新 staleDate（15 分钟）
    private var lastActivityHeartbeatAt = Date.distantPast
    private var rateObs: NSKeyValueObservation?
    private var endObs: NSObjectProtocol?
    private var lastEndedItem: ObjectIdentifier?
    private var preloadTask: Task<Void, Never>?
    private var preloadingSongId = ""
    // 预选的下一首（随机模式提前抽定，预解析和真正切歌用同一首；
    // 不提前抽定就没法预解析，后台播完才现抽现解析必然卡/冻）。
    // 存下标+歌曲 id 双校验：待放被删歌/清空/重排后对不上就作废重抽
    private var plannedNextIndex: Int? = nil
    private var plannedNextSongId = ""
    private var statusObs: NSKeyValueObservation?
    private var itemObs: NSKeyValueObservation?
    private var wasPlayingBeforeInterruption = false
    private var lastPlayAt = Date.distantPast
    // 当前这首是否真的出过声（rate > 0 过）。没出过声就停（解析/缓冲/灵动岛切歌）
    // 不是被其他应用占用，不许误报打断
    private var playerDidPlay = false
    private var sessionRetryTask: Task<Void, Never>?
    // 灵动岛强制播放：点播放/切歌强制激活音频会话并执行，不被占用状态拦住；
    // 强制窗口内 rate 还没起来不许误判被打断暂停
    private var forcePlayUntil = Date.distantPast
    private var forceNextPlay = false
    private var lyricTask: Task<Void, Never>?
    // 刚进 App 还没选歌：点播放先播最近播放的歌单，没有最近记录才随机抽；
    // 选过歌后关闭，之后没歌只提示（仅限刚进 App 未选歌时）
    private var launchRandomAvailable = true
    private var randomLoading = false
    // 解析/播放失败自动跳下一首的连续次数（真出声后清零），防整张歌单解析不到时无限跳
    private var autoSkipCount = 0
    // 当前待放队列来自哪张歌单（单曲播放时清空，不覆盖最近歌单记录）
    private var currentPlaylistInfo: PlaylistInfo?
    private var currentPlaylistName = ""
    private var pendingActivityState: (state: CMusicActivityAttributes.ContentState, stale: Date)?
    private var lastSentPlaying: Bool? = nil
    private var playingConfirmTask: Task<Void, Never>? = nil
    private var activityUpdateTask: Task<Void, Never>?
    init() {
        // 随机与循环互斥：旧版本存下的双开状态启动时清掉（保留随机）
        if shuffle, repeatMode != 0 {
            repeatMode = 0
            UserDefaults.standard.set(repeatMode, forKey: "repeatMode")
        }
        // 旧版全局手动校准弃用：它会给每首歌叠加同一个偏移，是系统性错位来源之一
        UserDefaults.standard.removeObject(forKey: "lyricAdvanceGlobal")
        // 0.3.4 自动校准门槛太松，已存偏移可能校错且永久锁定：版本标记
        // 不到 2 就把已存校准和「测不出」记录全部清掉，按新门槛重新测
        if UserDefaults.standard.integer(forKey: "lyricCalibVersion") < 3 {
            UserDefaults.standard.removeObject(forKey: "lyricAdvanceOverrides")
            UserDefaults.standard.removeObject(forKey: "lyricAutoCalibTried")
            UserDefaults.standard.set(3, forKey: "lyricCalibVersion")
            lyricAdvanceOverrides = [:]
            lyricCalibTried = [:]
        }
        registerAudioObservers()
        // 远程命令启动就注册：只在 start() 里注册的话，暂停后进程被
        // 系统回收/重启时锁屏磁贴点了没人接（Now Playing 还挂着）
        setupRemoteCommands()
        // 按锁屏显示选择同步系统 Now Playing 元数据（默认 App 蓝色 = 清掉，
        // 选了系统卡/都显示且有歌时发布；启动还没选歌时统一清残留）
        updateNowPlaying()
        // 上一进程被杀（划掉后台）时灵动岛活动不会自己结束，staleDate
        // 之前是 nil，残留能挂几个小时。新进程启动时还没选歌，系统里
        // 已有的活动必然是上一进程的残留，全部结束；桌面歌词快照一并清。
        // 残留 id 记下来，syncLiveActivity 不许把正在结束的残留又领养回来
        let leftovers = Activity<CMusicActivityAttributes>.activities
        leftoverActivityIds = Set(leftovers.map { $0.id })
        if !leftovers.isEmpty {
            let empty = CMusicActivityAttributes.ContentState(title: "", artist: "", album: "", colors: [], playing: false, progress: 0, endDate: nil, lyric: "", coverData: nil)
            Task {
                for act in leftovers {
                    await act.end(ActivityContent(state: empty, staleDate: nil), dismissalPolicy: .immediate)
                }
            }
        }
        writeWidgetSnapshot(force: true)
        applyEQ()
        // 自定义背景文件丢了（被系统清理等）就回默认，不留坏状态
        if bgMode != "default", bgURL == nil {
            bgMode = "default"; bgFileName = ""
            UserDefaults.standard.set(bgMode, forKey: "bgMode")
            UserDefaults.standard.set(bgFileName, forKey: "bgFileName")
        }
        // 自定义背景文件丢了就清版本，回默认锁屏卡，不留坏状态
        if !customCoverVersion.isEmpty, customCoverImage() == nil, customCoverThumb == nil {
            customCoverVersion = ""
            UserDefaults(suiteName: "group.com.az.cmusic.player")?.removeObject(forKey: "customCoverVersion")
        }
    }
    // 音频会话统一入口：同时播放开 -> mixWithOthers，不打断其他应用；
    // 关 -> 独占。activate 为 false 时只设类别不激活（暂停时切换不抢音频）
    private func applyAudioSession(activate: Bool) throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .default, options: mixWithOthers ? [.mixWithOthers] : [])
        if activate { try session.setActive(true) }
    }
    func setMixWithOthers(_ on: Bool) {
        mixWithOthers = on
        applyMixWithOthers()
    }
    func applyMixWithOthers() {
        UserDefaults.standard.set(mixWithOthers, forKey: "mixWithOthers")
        // 立即生效：播放中直接换类别并重新激活；没播放先停用会话再换类别，
        // 不抢正在播的其他应用，下次播放按新设置走
        if playing {
            try? applyAudioSession(activate: true)
            if let av = av, av.rate == 0 { av.play() }
        } else {
            try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
            try? applyAudioSession(activate: false)
        }
    }
    func setCrossfade(_ sec: Int) {
        crossfadeSec = min(8, max(0, sec))
        applyCrossfade()
    }
    func applyCrossfade() {
        UserDefaults.standard.set(crossfadeSec, forKey: "crossfadeSec")
        if crossfadeSec == 0 { finishFade() }
    }
    func setQuality(_ q: String) {
        guard Self.qualityOptions.contains(where: { $0.id == q }) else { return }
        quality = q
        applyQuality()
    }
    func applyQuality() {
        UserDefaults.standard.set(quality, forKey: "audioQuality")
        // 已解析的链接是旧音质，清掉让下次播放按新音质重新解析（缓存也按音质分开存）；
        // 正在播的这首不打断，暂停后恢复仍走已加载的播放器同位置继续
        for i in queue.indices { queue[i].url = nil }
    }
    // 音效开关/预设：只改共享增益表，正在播的歌立即生效，不重建播放器
    func setEQEnabled(_ on: Bool) {
        eqEnabled = on
        applyEQSettings()
    }
    func setEQPreset(_ id: String) {
        guard Self.eqPresets.contains(where: { $0.id == id }) else { return }
        eqPreset = id
        applyEQSettings()
    }
    func applyEQSettings() {
        UserDefaults.standard.set(eqEnabled, forKey: "eqEnabled")
        UserDefaults.standard.set(eqPreset, forKey: "eqPreset")
        applyEQ()
    }
    private func applyEQ() {
        let preset = Self.eqPresets.first(where: { $0.id == eqPreset }) ?? Self.eqPresets[0]
        EQShared.update(gains: preset.gains, enabled: eqEnabled,
                        width: preset.width, reverb: preset.reverb, decay: preset.decay)
    }
    // 给播放项挂均衡器 tap（音轨加载完再挂；挂不上就原样播，不影响播放）
    private func attachEQ(to item: AVPlayerItem, generation: Int32) {
        Task {
            guard let tracks = try? await item.asset.loadTracks(withMediaType: .audio),
                  let track = tracks.first,
                  let tap = EQTapContext.makeTap(gen: generation) else { return }
            let params = AVMutableAudioMixInputParameters(track: track)
            params.audioTapProcessor = tap
            let mix = AVMutableAudioMix()
            mix.inputParameters = [params]
            item.audioMix = mix
        }
    }
    func setDesktopLyrics(_ on: Bool) {
        desktopLyrics = on
        applyDesktopLyrics()
    }
    func applyDesktopLyrics() {
        UserDefaults.standard.set(desktopLyrics, forKey: "desktopLyrics")
        lastWidgetKey = ""
        writeWidgetSnapshot(force: true)
    }
    // 悬浮歌词开关：切换立即同步灵动岛/锁屏（关掉马上清歌词，开了马上恢复当前句）
    func setFloatingLyrics(_ on: Bool) {
        floatingLyrics = on
        applyFloatingLyrics()
    }
    func applyFloatingLyrics() {
        UserDefaults.standard.set(floatingLyrics, forKey: "floatingLyrics")
        if !floatingLyrics { lyricTask?.cancel(); lyricTask = nil }
        syncLiveActivity()
    }
    // 锁屏显示切换立即生效：选系统卡马上结束蓝色 Live Activity 并发布
    // 系统元数据；选 App 蓝色马上清系统元数据并同步/重建蓝色卡；
    // 都显示两套一起同步。没选歌时两边都清干净，下次选歌按选择走。
    func setLockScreenDisplayMode(_ mode: LockScreenDisplayMode) {
        lockScreenDisplayMode = mode
        applyLockScreenDisplayMode()
    }
    func applyLockScreenDisplayMode() {
        UserDefaults.standard.set(lockScreenDisplayMode.rawValue, forKey: "lockScreenDisplayMode")
        // 切到 App 蓝色先彻底清系统卡再同步蓝色卡，防切换瞬间系统卡残留
        if !lockScreenDisplayMode.showsSystemCard { clearSystemNowPlaying() }
        if lockScreenDisplayMode.showsLiveActivity {
            syncLiveActivity()
        } else {
            endLiveActivity()
        }
        updateNowPlaying()
    }
    // 自定义照片背景（整张蓝色锁屏卡，灵动岛用小图）：保留原比例存
    // App Group，显示时 scaledToFill 居中裁切铺满；系统卡仍用歌曲封面
    func customCoverImage() -> UIImage? {
        if !customCoverVersion.isEmpty,
           let dir = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "group.com.az.cmusic.player"),
           let img = UIImage(contentsOfFile: dir.appendingPathComponent("custom-cover.jpg").path) {
            return img
        }
        if let thumb = customCoverThumb { return UIImage(data: thumb) }
        return nil
    }
    // 返回 nil=成功，否则是给用户看的失败原因。解码走 ImageIO 缩略图
    // （HEIC/方向/大图都稳），App Group 写不了也不算失败：小图内嵌兜底
    func setCustomCoverImage(data: Data) -> String? {
        guard !data.isEmpty else { return "照片数据为空，换一张试试" }
        let image: UIImage?
        if let src = CGImageSourceCreateWithData(data as CFData, nil),
           let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, [
               kCGImageSourceCreateThumbnailFromImageAlways: true,
               kCGImageSourceCreateThumbnailWithTransform: true,
               kCGImageSourceThumbnailMaxPixelSize: 1200] as CFDictionary) {
            image = UIImage(cgImage: cg)
        } else {
            image = UIImage(data: data)
        }
        guard let image = image, image.size.width > 0, image.size.height > 0 else {
            return "这张照片解码失败（格式不支持），换一张 JPG/PNG/HEIC 试试"
        }
        // 不再裁成方形：整卡是宽幅，保留照片原比例（解码时已限长边 1200px），
        // 锁屏 scaledToFill 居中铺满，横图不被方图先裁掉一截
        guard let jpeg = image.jpegData(compressionQuality: 0.85) else {
            return "照片转码失败，换一张试试"
        }
        if let dir = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "group.com.az.cmusic.player") {
            _ = try? jpeg.write(to: dir.appendingPathComponent("custom-cover.jpg"), options: .atomic)
        }
        // 换新照片重置调节，避免上一张的缩放偏移套到新图上
        customCoverScale = 1; customCoverOffsetX = 0; customCoverOffsetY = 0
        persistCustomCoverTransform()
        customCoverThumb = Player.makeBackgroundThumb(image)
        UserDefaults.standard.set(customCoverThumb, forKey: "customCoverThumb")
        customCoverVersion = UUID().uuidString
        UserDefaults.standard.set(customCoverVersion, forKey: "customCoverVersion")
        if let shared = UserDefaults(suiteName: "group.com.az.cmusic.player") {
            shared.set(customCoverVersion, forKey: "customCoverVersion")
            shared.synchronize()
        }
        syncLiveActivity()
        return nil
    }
    func persistCustomCoverTransform() {
        let d = UserDefaults.standard
        d.set(customCoverScale, forKey: "customCoverScale")
        d.set(customCoverOffsetX, forKey: "customCoverOffsetX")
        d.set(customCoverOffsetY, forKey: "customCoverOffsetY")
        if let shared = UserDefaults(suiteName: "group.com.az.cmusic.player") {
            shared.set(customCoverScale, forKey: "customCoverScale")
            shared.set(customCoverOffsetX, forKey: "customCoverOffsetX")
            shared.set(customCoverOffsetY, forKey: "customCoverOffsetY")
            shared.synchronize()
        }
    }
    // 预览手势回调：offset 是锁屏卡 pt，换成比例存；立即同步锁屏卡
    func setCustomCoverTransform(scale: Double, offsetX: Double, offsetY: Double, cardSize: CGSize) {
        customCoverScale = min(4, max(1, scale))
        customCoverOffsetX = min(0.5, max(-0.5, cardSize.width > 0 ? offsetX / cardSize.width : 0))
        customCoverOffsetY = min(0.5, max(-0.5, cardSize.height > 0 ? offsetY / cardSize.height : 0))
        persistCustomCoverTransform()
        syncLiveActivity()
    }
    func clearCustomCover() {
        if let dir = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "group.com.az.cmusic.player") {
            try? FileManager.default.removeItem(at: dir.appendingPathComponent("custom-cover.jpg"))
        }
        customCoverThumb = nil
        customCoverScale = 1; customCoverOffsetX = 0; customCoverOffsetY = 0
        persistCustomCoverTransform()
        UserDefaults.standard.removeObject(forKey: "customCoverThumb")
        UserDefaults.standard.removeObject(forKey: "customCoverVersion")
        customCoverVersion = ""
        if let shared = UserDefaults(suiteName: "group.com.az.cmusic.player") {
            shared.removeObject(forKey: "customCoverVersion")
            shared.synchronize()
        }
        syncLiveActivity()
    }
    var lyricAdvanceIsPerSong: Bool {
        guard let id = song?.id else { return false }
        return lyricCalibSegments[id] != nil || lyricAdvanceOverrides[id] != nil
    }
    static func loadLyricAdvanceOverrides() -> [String: Double] {
        guard let raw = UserDefaults.standard.dictionary(forKey: "lyricAdvanceOverrides") else { return [:] }
        var out: [String: Double] = [:]
        for (k, v) in raw {
            if let n = v as? NSNumber { out[k] = n.doubleValue }
        }
        return out
    }
    static func loadLyricCalibSegments() -> [String: [LyricCalibSegment]] {
        guard let data = UserDefaults.standard.data(forKey: "lyricCalibSegments"),
              let decoded = try? JSONDecoder().decode([String: [LyricCalibSegment]].self, from: data) else { return [:] }
        return decoded
    }
    private func saveLyricCalibSegments() {
        if let data = try? JSONEncoder().encode(lyricCalibSegments) {
            UserDefaults.standard.set(data, forKey: "lyricCalibSegments")
        }
    }
    static func loadLyricCalibTried() -> [String: Double] {
        guard let raw = UserDefaults.standard.dictionary(forKey: "lyricAutoCalibTried") else { return [:] }
        var out: [String: Double] = [:]
        for (k, v) in raw {
            if let n = v as? NSNumber { out[k] = n.doubleValue }
        }
        return out
    }
    // 已存校准统一读成段列表：旧版整首一个偏移 = 一段（段首 0）
    private func storedCalibSegments(for id: String) -> [LyricCalibSegment] {
        if let segs = lyricCalibSegments[id], !segs.isEmpty { return segs }
        if let v = lyricAdvanceOverrides[id] { return [LyricCalibSegment(start: 0, advance: v)] }
        return []
    }
    // 某句歌词所属段的提前量（点歌词落点/小组件句首换算/岛调度用）
    func calibAdvance(atLyricTime t: Double) -> Double {
        guard autoCalibEnabled, let id = song?.id else { return 0 }
        let segs = storedCalibSegments(for: id)
        guard !segs.isEmpty else { return 0 }
        var v = segs[0].advance
        for seg in segs where t >= seg.start { v = seg.advance }
        return v
    }
    // 当前播放位置落在第几段：段界在音频时间上是段首减本段提前量
    // （段首那句实际唱到的时刻）；段界单调夹紧，防跳变量比间奏还大
    // 时段界倒序
    private func calibSegmentIndex(atPlayhead p: Double) -> Int {
        guard autoCalibEnabled, let id = song?.id else { return 0 }
        let segs = storedCalibSegments(for: id)
        guard segs.count > 1 else { return 0 }
        var idx = 0
        var threshold = segs[0].start - segs[0].advance
        for i in 1..<segs.count {
            threshold = max(threshold + 0.1, segs[i].start - segs[i].advance)
            if p >= threshold { idx = i }
        }
        return idx
    }
    private func calibAdvance(atPlayhead p: Double) -> Double {
        guard autoCalibEnabled, let id = song?.id else { return 0 }
        let segs = storedCalibSegments(for: id)
        guard !segs.isEmpty else { return 0 }
        return segs[min(calibSegmentIndex(atPlayhead: p), segs.count - 1)].advance
    }
    // 设置页只读状态：已校准显示偏移值（分段显示每段），没测出来显示
    // 校准中/未校准，不给手动调
    var lyricCalibStatusText: String {
        if !autoCalibEnabled { return "已关闭" }
        guard let id = song?.id else { return "未校准" }
        let segs = storedCalibSegments(for: id)
        if segs.count > 1 {
            let parts = segs.map { String(format: "%+.1f", $0.advance) }.joined(separator: " / ")
            return "自动校准：分段 \(segs.count) 段（\(parts) 秒）"
        }
        if let v = segs.first?.advance {
            return v == 0 ? "自动校准：0 秒（已对齐）" : String(format: "自动校准：%+.1f 秒", v)
        }
        if lyricCalibTried[id] != nil || calibSeekContaminatedSongId == id { return "未校准" }
        return "校准中…"
    }
    func applyAutoCalib() {
        UserDefaults.standard.set(autoCalibEnabled, forKey: "lyricAutoCalib")
        lastCalibCheckAt = .distantPast
        updateCalibTarget(snap: false)
        applyLyricCalibration()
    }
    // 重新校准当前歌曲：清掉这首已存偏移（分段 + 旧整首）和「测不出」
    // 记录，并清掉已听包络，接下来听到的音频重新测（不是手动调偏移）。
    // 偏移先平滑回 0
    func recalibrateCurrentLyric() {
        guard let id = song?.id else { return }
        lyricCalibSegments.removeValue(forKey: id)
        saveLyricCalibSegments()
        lyricAdvanceOverrides.removeValue(forKey: id)
        UserDefaults.standard.set(lyricAdvanceOverrides, forKey: "lyricAdvanceOverrides")
        lyricCalibTried.removeValue(forKey: id)
        UserDefaults.standard.set(lyricCalibTried, forKey: "lyricAutoCalibTried")
        EQShared.clearEnv(gen: calibGen)
        calibCandidateSongId = ""; calibCandidateSegments = []; calibCandidateAnchors = 0
        lastCalibAnchorKey = ""
        lastCalibCheckAt = .distantPast
        updateCalibTarget(snap: false)
        applyLyricCalibration()
    }
    // 目标偏移 = 当前播放位置所在段的已存提前量（开关关/没存过为 0）。
    // snap = 切歌直接到位；不 snap 时由定时器平滑逼近（播放中应用不跳行）。
    // 切歌时传 atPlayhead 0：旧歌播放位置不能拿来定新歌的段
    private func updateCalibTarget(snap: Bool, atPlayhead p: Double? = nil) {
        let pos = p ?? playhead
        lyricAdvanceTarget = calibAdvance(atPlayhead: pos)
        calibSegmentIndexAtPlayhead = calibSegmentIndex(atPlayhead: pos)
        if snap || !playing { lyricAdvance = lyricAdvanceTarget }
    }
    func applyLyricCalibration() {
        lastWidgetKey = ""
        syncLiveActivity()
    }
    // 自动校准主循环（播放定时器里节流调用）：新锚点被包络覆盖时测
    // 一次分段偏移。第一次测出只记候选不应用；至少 15 秒后、锚点又
    // 多了 2 个以上再测，两次段界相同且每段提前量差 <= 0.15 秒才存下
    // 并平滑应用。已存校准也继续测：前段先测出整首偏移存下、后段
    // 间奏跳变才出现时，要能改成分段；但只听到前段测出的单段结果
    // 不许冲掉已存分段（见下方防覆盖）。测不出且听满 2 分钟记
    // 「测不出」只影响状态显示，后段新锚点出现仍会再测。
    private func maybeAutoCalibrate() {
        guard autoCalibEnabled, playing, let cur = song, loadedSongId == cur.id,
              calibSeekContaminatedSongId != cur.id, lyricLines.count >= 8 else { return }
        let now = Date()
        guard now.timeIntervalSince(lastCalibCheckAt) >= 2 else { return }
        lastCalibCheckAt = now
        let anchors = coveredCalibAnchors()
        let key = cur.id + "|" + String(anchors.count)
        guard key != lastCalibAnchorKey else { return }
        lastCalibAnchorKey = key
        guard let measured = measureAutoCalibSegments(anchors: anchors) else {
            if storedCalibSegments(for: cur.id).isEmpty, playhead >= 120,
               EQShared.envCoveredBins(gen: calibGen) >= 1200 {
                lyricCalibTried[cur.id] = now.timeIntervalSince1970
                UserDefaults.standard.set(lyricCalibTried, forKey: "lyricAutoCalibTried")
            }
            return
        }
        let stored = storedCalibSegments(for: cur.id)
        if calibSegmentsMatch(measured, stored, advanceTol: 0.25, boundaryTol: 5) {
            calibCandidateSongId = ""; calibCandidateSegments = []; calibCandidateAnchors = 0
            return
        }
        // 防只听到前段就覆盖已存分段：新结果段数没变多时，必须已听到
        // 已存最后一段界之后至少 4 个锚点才许改（重播时前段测出的
        // 单段结果不能把后段分段冲掉，唱到后段又错）
        if stored.count > 1, measured.count <= stored.count, let lastSeg = stored.last {
            let after = anchors.filter { $0 >= lastSeg.start }.count
            if after < 4 { return }
        }
        // 已存整首一段时，锚点太少测出的不同单段值不许覆盖（前奏几句
        // 测的和整首测的不是一回事）；测出分段则不受此限
        if stored.count == 1, measured.count == 1, anchors.count < 12 { return }
        if calibCandidateSongId == cur.id,
           calibSegmentsMatch(measured, calibCandidateSegments, advanceTol: 0.15, boundaryTol: 0.01),
           now.timeIntervalSince(calibCandidateAt) >= 15,
           anchors.count >= calibCandidateAnchors + 2 {
            lyricCalibSegments[cur.id] = measured
            saveLyricCalibSegments()
            lyricAdvanceOverrides.removeValue(forKey: cur.id)
            UserDefaults.standard.set(lyricAdvanceOverrides, forKey: "lyricAdvanceOverrides")
            lyricCalibTried.removeValue(forKey: cur.id)
            UserDefaults.standard.set(lyricCalibTried, forKey: "lyricAutoCalibTried")
            calibCandidateSongId = ""; calibCandidateSegments = []; calibCandidateAnchors = 0
            updateCalibTarget(snap: false)
            applyLyricCalibration()
        } else if calibCandidateSongId != cur.id
                    || !calibSegmentsMatch(measured, calibCandidateSegments, advanceTol: 0.15, boundaryTol: 0.01) {
            calibCandidateSongId = cur.id
            calibCandidateSegments = measured
            calibCandidateAt = now
            calibCandidateAnchors = anchors.count
        }
    }
    private func calibSegmentsMatch(_ a: [LyricCalibSegment], _ b: [LyricCalibSegment],
                                    advanceTol: Double, boundaryTol: Double) -> Bool {
        guard a.count == b.count, !a.isEmpty else { return false }
        for i in a.indices {
            if abs(a[i].advance - b[i].advance) > advanceTol { return false }
            if abs(a[i].start - b[i].start) > boundaryTol { return false }
        }
        return true
    }
    // 锚点句：句首前确有停顿的句子（首句，或上一句有已知唱完时刻且
    // 隔了 1 秒以上），这类句子的人声进入在能量包络上最可测；制作
    // 信息行不算锚点。上一句唱完时刻未知时不用「句首间隔 >= 6 秒」
    // 猜停顿：长句可能一直唱到下一句句首，那种锚点测的是句中能量。
    // 句首太靠前（<2.5 秒）不用
    private func lyricAnchorTimes() -> [Double] {
        var out: [Double] = []
        var prev: LyricLine? = nil
        for line in lyricLines {
            if LyricsAPI.isCreditLine(line.text) { continue }
            let t = line.time
            if t >= 2.5 {
                if prev == nil {
                    out.append(t)
                } else if let p = prev {
                    let wordEnd = p.words.last?.end ?? 0
                    var knownEnd: Double = 0
                    if wordEnd > p.time { knownEnd = wordEnd }
                    else if p.end > p.time, p.end < t { knownEnd = p.end }
                    if knownEnd > 0, t - knownEnd >= 1.0 { out.append(t) }
                }
            }
            prev = line
        }
        return out
    }
    // 包络已完整覆盖候选偏移范围（-3...+3 秒）的锚点，间隔 >= 5 秒
    // （不重复数同一乐句）
    private func coveredCalibAnchors() -> [Double] {
        let gen = calibGen
        guard gen != 0 else { return [] }
        var anchors: [Double] = []
        for t in lyricAnchorTimes() {
            if let last = anchors.last, t - last < 5 { continue }
            let lo = Int(((t - 3.45) * 10).rounded())
            let hi = Int(((t + 3.35) * 10).rounded())
            var covered = true
            for bin in lo...hi where EQShared.envDB(bin: bin, gen: gen) == nil { covered = false; break }
            if covered { anchors.append(t) }
        }
        return anchors
    }
    // 分段能量对齐：候选偏移 d = 人声实际进入时刻 - 歌词句首时刻，
    // 范围 -3...+3 秒步长 0.1，提前量 advance = -d。对每个锚点算
    // 句首后 0.4 秒与句首前 0.5 秒的人声带能量差（dB，单锚点夹幅
    // 防一声巨响主导）。一段锚点的测量门槛：最佳平均上升扣 |d| 惩罚
    // 后 >= 3.2dB、比次峰（0.5 秒外）高 >= 1.4dB、偏移明显时比
    // d = 0 高 >= 1.4dB、>= 75% 锚点确有上升。在锚点序列上找最优
    // 分段（最多 3 段，每段 >= 4 个锚点且跨度 >= 15 秒，相邻段提前量
    // 差 >= 0.4 秒）：分段的加权平均上升要比整段测高 0.8dB 以上才
    // 接受分段（防正常歌被硬拆）；整首一段时沿用旧严格门槛（锚点
    // >= 8、跨度 >= 45 秒、前后两半一致、正提前量封顶 0.6 秒——
    // 句首前鼓点最容易被测成人声提前）。分段的每段提前量不封顶
    // 0.6：间奏剪短时后段人声确实比歌词早几秒，靠段间跳变 + 两次
    // 测量一致防误判。
    private func measureAutoCalibSegments(anchors: [Double]) -> [LyricCalibSegment]? {
        let gen = calibGen
        guard gen != 0, anchors.count >= 8,
              let first = anchors.first, let last = anchors.last, last - first >= 35 else { return nil }
        var rises: [[Double]] = []
        var prefix: [[Double]] = []
        for i in 0...60 {
            let d = -3 + Double(i) * 0.1
            var row: [Double] = []
            var pref: [Double] = [0]
            for t in anchors {
                let center = Int(((t + d) * 10).rounded())
                var post: Double = 0
                var pre: Double = 0
                for bin in center...(center + 3) { post += EQShared.envDB(bin: bin, gen: gen) ?? -70 }
                for bin in (center - 5)...(center - 1) { pre += EQShared.envDB(bin: bin, gen: gen) ?? -70 }
                let rise = min(14, max(-8, post / 4 - pre / 5))
                row.append(rise)
                pref.append(pref[pref.count - 1] + rise)
            }
            rises.append(row)
            prefix.append(pref)
        }
        var measureCache: [Int: CalibSegMeasure] = [:]
        var measureFailed: Set<Int> = []
        func segMeasure(_ lo: Int, _ hi: Int) -> CalibSegMeasure? {
            let cacheKey = lo * 1000 + hi
            if let hit = measureCache[cacheKey] { return hit }
            if measureFailed.contains(cacheKey) { return nil }
            let n = hi - lo
            var result: CalibSegMeasure? = nil
            if n >= 4 {
                var scores: [Double] = []
                var avgs: [Double] = []
                for i in 0...60 {
                    let d = -3 + Double(i) * 0.1
                    let avg = (prefix[i][hi] - prefix[i][lo]) / Double(n)
                    avgs.append(avg)
                    scores.append(avg - 0.4 * abs(d))
                }
                var best = 0
                for i in scores.indices where scores[i] > scores[best] { best = i }
                let bestD = -3 + Double(best) * 0.1
                var second = -Double.infinity
                for i in scores.indices where abs(i - best) >= 5 {
                    if scores[i] > second { second = scores[i] }
                }
                var risen = 0
                for j in lo..<hi where rises[best][j] > 1 { risen += 1 }
                if scores[best] >= 3.2, scores[best] - second >= 1.4,
                   Double(risen) / Double(n) >= 0.75,
                   abs(bestD) <= 0.2 || scores[best] - scores[30] >= 1.4 {
                    var refined = bestD
                    if best > 0, best < 60 {
                        let denom = scores[best - 1] - 2 * scores[best] + scores[best + 1]
                        if denom < 0 {
                            let delta = 0.5 * (scores[best - 1] - scores[best + 1]) / denom * 0.1
                            refined = bestD + min(0.1, max(-0.1, delta))
                        }
                    }
                    var advance = (-refined * 20).rounded() / 20
                    if abs(advance) < 0.2 { advance = 0 }
                    result = CalibSegMeasure(lo: lo, hi: hi,
                                             advance: min(3, max(-3, advance)),
                                             avgRise: avgs[best], bestIndex: best)
                }
            }
            if let result = result { measureCache[cacheKey] = result } else { measureFailed.insert(cacheKey) }
            return result
        }
        var explainCache: [Int: (segs: [CalibSegMeasure], avg: Double)] = [:]
        var explainFailed: Set<Int> = []
        func explain(_ lo: Int, _ hi: Int, _ budget: Int) -> (segs: [CalibSegMeasure], avg: Double)? {
            let cacheKey = (lo * 1000 + hi) * 10 + budget
            if let hit = explainCache[cacheKey] { return hit }
            if explainFailed.contains(cacheKey) { return nil }
            var bestSplit: (segs: [CalibSegMeasure], avg: Double)? = nil
            if budget >= 2, hi - lo >= 8 {
                for splitAt in (lo + 4)...(hi - 4) {
                    if anchors[splitAt - 1] - anchors[lo] < 15 { continue }
                    if anchors[hi - 1] - anchors[splitAt] < 15 { continue }
                    for leftBudget in 1..<budget {
                        guard let left = explain(lo, splitAt, leftBudget),
                              let right = explain(splitAt, hi, budget - leftBudget) else { continue }
                        let segs = left.segs + right.segs
                        var jumpOK = true
                        for i in 1..<segs.count where abs(segs[i].advance - segs[i - 1].advance) < 0.4 { jumpOK = false }
                        if !jumpOK { continue }
                        let avg = segs.reduce(0.0) { $0 + $1.avgRise * Double($1.hi - $1.lo) } / Double(hi - lo)
                        if bestSplit == nil || avg > (bestSplit?.avg ?? -Double.infinity) {
                            bestSplit = (segs: segs, avg: avg)
                        }
                    }
                }
            }
            let base = segMeasure(lo, hi)
            var result: (segs: [CalibSegMeasure], avg: Double)? = nil
            if let split = bestSplit, base == nil || split.avg >= (base?.avgRise ?? 0) + 0.8 {
                result = split
            } else if let base = base {
                result = (segs: [base], avg: base.avgRise)
            } else {
                result = bestSplit
            }
            if let result = result { explainCache[cacheKey] = result } else { explainFailed.insert(cacheKey) }
            return result
        }
        guard let explained = explain(0, anchors.count, 3) else { return nil }
        if explained.segs.count == 1 {
            guard last - first >= 45, let only = explained.segs.first else { return nil }
            let half = anchors.count / 2
            for range in [0..<half, half..<anchors.count] {
                var halfBest = 0
                var halfBestScore = -Double.infinity
                for i in 0...60 {
                    let d = -3 + Double(i) * 0.1
                    let avg = (prefix[i][range.upperBound] - prefix[i][range.lowerBound]) / Double(range.count)
                        - 0.4 * abs(d)
                    if avg > halfBestScore { halfBestScore = avg; halfBest = i }
                }
                let halfAtBest = (prefix[only.bestIndex][range.upperBound] - prefix[only.bestIndex][range.lowerBound]) / Double(range.count)
                if abs(halfBest - only.bestIndex) > 3 || halfAtBest < 2.2 { return nil }
            }
            return [LyricCalibSegment(start: 0, advance: min(0.6, max(-3, only.advance)))]
        }
        var out: [LyricCalibSegment] = []
        for (i, seg) in explained.segs.enumerated() {
            var start: Double = 0
            if i > 0 {
                start = calibBoundaryTime(prevAnchor: anchors[seg.lo - 1], splitAnchor: anchors[seg.lo])
                if let prev = out.last, start <= prev.start { start = anchors[seg.lo] }
            }
            out.append(LyricCalibSegment(start: start, advance: seg.advance))
        }
        return out
    }
    // 段界落在间奏之后的第一句：两个锚点之间找歌词时间轴上最大的
    // 空档，空档后那句就是新段段首（偏移跳变发生在间奏里）；没有
    // 明显空档就用新段第一个锚点句首
    private func calibBoundaryTime(prevAnchor: Double, splitAnchor: Double) -> Double {
        var bestGap: Double = 0
        var boundary = splitAnchor
        var prev: LyricLine? = nil
        for line in lyricLines {
            if let p = prev, line.time > prevAnchor, line.time <= splitAnchor {
                var prevEnd = p.time
                if p.end > p.time, p.end < line.time { prevEnd = p.end }
                let gap = line.time - prevEnd
                if gap > bestGap { bestGap = gap; boundary = line.time }
            }
            prev = line
        }
        return bestGap >= 1 ? boundary : splitAnchor
    }
    static let lyricColorPresets: [LyricColorPreset] = [
        LyricColorPreset(name: "翠绿", hex: "34D399"),
        LyricColorPreset(name: "天蓝", hex: "38BDF8"),
        LyricColorPreset(name: "紫罗兰", hex: "A78BFA"),
        LyricColorPreset(name: "粉红", hex: "EC4899"),
        LyricColorPreset(name: "橙色", hex: "FB923C"),
        LyricColorPreset(name: "黄色", hex: "FACC15"),
        LyricColorPreset(name: "红色", hex: "F87171"),
        LyricColorPreset(name: "青色", hex: "2DD4BF"),
    ]
    func setLyricColorHex(_ hexText: String) {
        let cleaned = hexText.uppercased().filter { "0123456789ABCDEF".contains($0) }
        guard cleaned.count == 6 else { return }
        lyricColorHex = cleaned
        UserDefaults.standard.set(lyricColorHex, forKey: "lyricColorHex")
    }
    func setLyricColor(_ color: Color) {
        var r: CGFloat = 0
        var g: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 0
        guard UIColor(color).getRed(&r, green: &g, blue: &b, alpha: &a) else { return }
        setLyricColorHex(String(format: "%02X%02X%02X",
                                Int((r * 255).rounded()),
                                Int((g * 255).rounded()),
                                Int((b * 255).rounded())))
    }
    static var bgDir: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("CustomBackground", isDirectory: true)
    }
    var bgURL: URL? {
        guard bgMode != "default", !bgFileName.isEmpty else { return nil }
        let u = Self.bgDir.appendingPathComponent(bgFileName)
        return FileManager.default.fileExists(atPath: u.path) ? u : nil
    }
    // 装上新背景文件（图片/视频共用）：写到支持目录、删旧文件、存模式，重启保留
    private func installBackground(data: Data?, fileURL: URL?, ext: String, mode: String) -> Bool {
        do {
            try FileManager.default.createDirectory(at: Self.bgDir, withIntermediateDirectories: true)
            let name = "bg-\(Int(Date().timeIntervalSince1970)).\(ext)"
            let dest = Self.bgDir.appendingPathComponent(name)
            if let data = data {
                try data.write(to: dest, options: .atomic)
            } else if let fileURL = fileURL {
                try FileManager.default.copyItem(at: fileURL, to: dest)
            } else {
                return false
            }
            let old = bgFileName
            bgMode = mode; bgFileName = name
            // 换新背景：缩放/位置是按上一张调的，重置避免新图被裁偏；
            // 模糊/亮度保留（是整体氛围偏好）
            setBgScale(1); setBgOffsetX(0); setBgOffsetY(0)
            UserDefaults.standard.set(bgMode, forKey: "bgMode")
            UserDefaults.standard.set(bgFileName, forKey: "bgFileName")
            if !old.isEmpty, old != name {
                try? FileManager.default.removeItem(at: Self.bgDir.appendingPathComponent(old))
            }
            return true
        } catch {
            return false
        }
    }
    func setCustomBackgroundImage(data: Data) -> Bool {
        // 压到最长边 1800 的 JPEG 存，不占太多空间；解不了图就原样存
        var out = data
        if let img = UIImage(data: data) {
            let maxSide = max(img.size.width, img.size.height)
            if maxSide > 1800 {
                let scale = 1800 / maxSide
                let size = CGSize(width: img.size.width * scale, height: img.size.height * scale)
                let scaled = UIGraphicsImageRenderer(size: size).image { _ in
                    img.draw(in: CGRect(origin: .zero, size: size))
                }
                out = scaled.jpegData(compressionQuality: 0.85) ?? data
            } else {
                out = img.jpegData(compressionQuality: 0.85) ?? data
            }
        }
        return installBackground(data: out, fileURL: nil, ext: "jpg", mode: "image")
    }
    func setCustomBackgroundVideo(fileURL: URL) -> Bool {
        let ext = fileURL.pathExtension.isEmpty ? "mov" : fileURL.pathExtension.lowercased()
        return installBackground(data: nil, fileURL: fileURL, ext: ext, mode: "video")
    }
    // 背景调节 setters：夹范围 + 存本地，滑杆拖动实时生效（主页和设置预览同源）
    func setBgBlur(_ v: Double) {
        bgBlur = min(60, max(0, v))
        UserDefaults.standard.set(bgBlur, forKey: "bgBlur")
    }
    func setBgBrightness(_ v: Double) {
        bgBrightness = min(1, max(-1, v))
        UserDefaults.standard.set(bgBrightness, forKey: "bgBrightness")
    }
    func setBgScale(_ v: Double) {
        bgScale = min(4, max(0.5, v))
        UserDefaults.standard.set(bgScale, forKey: "bgScale")
    }
    func setBgOffsetX(_ v: Double) {
        bgOffsetX = min(400, max(-400, v))
        UserDefaults.standard.set(bgOffsetX, forKey: "bgOffsetX")
    }
    func setBgOffsetY(_ v: Double) {
        bgOffsetY = min(600, max(-600, v))
        UserDefaults.standard.set(bgOffsetY, forKey: "bgOffsetY")
    }
    // 双指手势一次给全缩放+位置：夹范围后一起存，避免手势每帧写三次
    func setBgTransform(scale: Double, offsetX: Double, offsetY: Double) {
        bgScale = min(4, max(0.5, scale))
        bgOffsetX = min(400, max(-400, offsetX))
        bgOffsetY = min(600, max(-600, offsetY))
        let d = UserDefaults.standard
        d.set(bgScale, forKey: "bgScale")
        d.set(bgOffsetX, forKey: "bgOffsetX")
        d.set(bgOffsetY, forKey: "bgOffsetY")
    }
    func resetBgAdjust() {
        setBgBlur(0); setBgBrightness(0); setBgScale(1); setBgOffsetX(0); setBgOffsetY(0)
    }
    func clearCustomBackground() {
        if !bgFileName.isEmpty {
            try? FileManager.default.removeItem(at: Self.bgDir.appendingPathComponent(bgFileName))
        }
        bgMode = "default"; bgFileName = ""
        UserDefaults.standard.set(bgMode, forKey: "bgMode")
        UserDefaults.standard.set(bgFileName, forKey: "bgFileName")
    }
    // 累计听歌时长精确到秒：X 小时 Y 分 Z 秒 / X 分 Z 秒 / Z 秒
    static func listenTimeText(_ sec: Double) -> String {
        let total = max(0, Int(sec))
        if total < 60 { return "\(total) 秒" }
        if total < 3600 { return "\(total / 60) 分 \(total % 60) 秒" }
        return "\(total / 3600) 小时 \(total % 3600 / 60) 分 \(total % 60) 秒"
    }
    // 桌面歌词：把当前歌 + 整首歌词时间轴写进 App Group 共享区，小组件按句首时间
    // 预排 timeline 逐句更新。系统对小组件刷新次数有限制，靠预排做到逐句实时；
    // 切歌/暂停/拖进度/歌词加载完时由 syncLiveActivity 顺带重写并 reload。
    func writeWidgetSnapshot(force: Bool = false) {
        let suite = UserDefaults(suiteName: "group.com.az.cmusic.player")
        guard desktopLyrics, let cur = song else {
            suite?.removeObject(forKey: "widgetSnapshot")
            if force { WidgetCenter.shared.reloadTimelines(ofKind: "CMusicLyricsWidget") }
            return
        }
        let segKey = autoCalibEnabled
            ? storedCalibSegments(for: cur.id).map { String(format: "%.1f:%+.2f", $0.start, $0.advance) }.joined(separator: ",")
            : "off"
        let key = [cur.id, playing ? "1" : "0", String(lyricLines.count),
                   segKey, String(format: "%.4f", lyricScale),
                   coverColors.joined(separator: ",")].joined(separator: "|")
        // 歌词逐句变化不重写（小组件已按时间轴预排）；只有切歌/暂停/恢复/
        // 歌词加载完/拖进度（playhead 和预期差 >2.5 秒）才重写，省系统刷新额度
        let expected = lastWidgetBasePlayhead
            + (playing ? Date().timeIntervalSince1970 - lastWidgetBaseDate : 0)
        if !force, key == lastWidgetKey, abs(playhead - expected) <= 2.5 { return }
        lastWidgetKey = key
        lastWidgetBaseDate = Date().timeIntervalSince1970
        lastWidgetBasePlayhead = playhead
        // 小组件按真实播放时间查句：句首先减所属段的校准提前量，
        // 和 App 内亮起时刻一致（分段后每句减自己那段的）
        var widgetLines: [[String: Any]] = []
        for line in lyricLines {
            widgetLines.append(["t": max(0, line.time - calibAdvance(atLyricTime: line.time)), "x": line.text])
        }
        let snap: [String: Any] = [
            "title": cur.title, "artist": cur.artist, "playing": playing,
            "baseDate": Date().timeIntervalSince1970, "basePlayhead": playhead,
            "duration": duration, "colors": coverColors.isEmpty ? cur.colors : coverColors,
            "lines": widgetLines,
        ]
        if let data = try? JSONSerialization.data(withJSONObject: snap) {
            suite?.set(data, forKey: "widgetSnapshot")
        }
        WidgetCenter.shared.reloadTimelines(ofKind: "CMusicLyricsWidget")
    }
    // 被其他软件打断（来电/其他播放器抢音频/耳机拔出）时，playing 必须跟着真停，
    // 所有播放按钮和灵动岛都读 playing，不许假装在播
    private func registerAudioObservers() {
        let nc = NotificationCenter.default
        // 进程要终止时结束灵动岛活动（划掉后台时系统不保证回调，
        // 这只是多一层；真正的兜底是 staleDate + 启动清残留）
        nc.addObserver(forName: UIApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.endLiveActivity() }
        }
        // 回前台校验并刷新灵动岛：后台期间心跳可能被挂起，活动可能
        // 已 stale 或被系统结束，syncLiveActivity 会领养/重建
        nc.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in if self?.song != nil { self?.syncLiveActivity() } }
        }
        nc.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            let typeRaw = (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? NSNumber)?.uintValue ?? 0
            let optRaw = (note.userInfo?[AVAudioSessionInterruptionOptionKey] as? NSNumber)?.uintValue ?? 0
            Task { @MainActor in self?.handleInterruption(typeRaw: typeRaw, optRaw: optRaw) }
        }
        nc.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] note in
            let reasonRaw = (note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? NSNumber)?.uintValue ?? 0
            Task { @MainActor in self?.handleRouteChange(reasonRaw: reasonRaw) }
        }
        nc.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard let self = self else { return }
                self.wasPlayingBeforeInterruption = false
                if let cur = self.song {
                    self.interruptedSongId = cur.id
                    self.interruptedPosition = self.progress * self.duration
                }
                self.finishFade()
                self.av?.pause(); self.av = nil; self.loadedURL = ""; self.loadedSongId = ""
                self.playing = false; self.timer?.invalidate(); self.lyricTask?.cancel()
                self.syncLiveActivity()
            }
        }
    }
    private func handleInterruption(typeRaw: UInt, optRaw: UInt) {
        guard let type = AVAudioSession.InterruptionType(rawValue: typeRaw) else { return }
        if type == .began {
            if playing { wasPlayingBeforeInterruption = true }
            systemPause()
        } else if type == .ended {
            let shouldResume = AVAudioSession.InterruptionOptions(rawValue: optRaw).contains(.shouldResume)
            let resume = wasPlayingBeforeInterruption && shouldResume && song != nil
            wasPlayingBeforeInterruption = false
            if resume { forceResumeCurrent() } else if playing { systemPause() } else { syncLiveActivity() }
        }
    }
    private func handleRouteChange(reasonRaw: UInt) {
        guard let reason = AVAudioSession.RouteChangeReason(rawValue: reasonRaw) else { return }
        // 耳机/蓝牙断开：系统惯例暂停，不自动恢复
        if reason == .oldDeviceUnavailable, playing { pause() }
    }
    private func systemPause() {
        // 记下被打断的歌和位置，恢复点播放时继续这首同位置，不跳下一首
        if let cur = song {
            interruptedSongId = cur.id
            let t = av?.currentTime().seconds ?? 0
            interruptedPosition = (t.isFinite && t > 0) ? t : progress * duration
        }
        finishFade()
        av?.pause(); playing = false; timer?.invalidate(); lyricTask?.cancel()
        syncLiveActivity(); updateNowPlaying()
    }
    // 当前是不是在恢复被占用/打断的那首：是的话失败也不许自动跳下一首，
    // 停在当前歌让用户再点播放重试（自动跳歌只用于正常播放解析失败）
    private var resumingInterrupted: Bool {
        !interruptedSongId.isEmpty && song?.id == interruptedSongId
    }
    // 解析不到/链接播不了时自动跳下一首（最多连跳 5 首），整张待放不卡在一首上
    private func autoSkipAfterFailure() -> Bool {
        guard !resumingInterrupted else { return false }
        guard queue.count > 1, autoSkipCount < min(5, queue.count - 1) else { return false }
        autoSkipCount += 1
        msg = "这首播不了，自动下一首…"
        clearPlannedNext()
        index = (index + 1) % queue.count
        playing = true
        restart()
        return true
    }
    private func observePlayer(_ player: AVPlayer) {
        rateObs?.invalidate(); statusObs?.invalidate(); itemObs?.invalidate()
        itemObs = player.currentItem?.observe(\.status, options: [.new]) { [weak self] item, _ in
            if item.status == .readyToPlay {
                Task { @MainActor in
                    guard let self = self, self.av?.currentItem === item else { return }
                    // item ready 前发的精确 seek 可能没落稳，ready 后补跳；
                    // 实际时长这时才可信，顺带做歌词版本对齐检查
                    self.applyPendingSeekIfNeeded()
                    self.maybeAlignLyrics()
                    // 真实时长这时才可信，系统卡时长/进度同步一次
                    self.updateNowPlaying()
                }
                return
            }
            guard item.status == .failed else { return }
            Task { @MainActor in
                guard let self = self, self.playing, self.av?.currentItem === item else { return }
                if !self.autoSkipAfterFailure() {
                    self.finishFade()
                    self.playing = false
                    self.msg = self.resumingInterrupted ? "当前歌曲恢复失败，点播放再试" : "这首播不了，换一首试试"
                    self.syncLiveActivity()
                }
            }
        }
        // 后台/锁屏自动下一首：不能只靠 0.05 秒 Timer（后台被系统挂起，
        // 播完没人切歌）。播完通知在后台音频模式下照样送达，在这里兜底切歌；
        // 前台 Timer 提前 crossfade 切走后旧 item 不再是 currentItem，不会重复切
        if let item = player.currentItem {
            if let old = endObs { NotificationCenter.default.removeObserver(old) }
            endObs = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.handleTrackEnded(item) }
            }
        }
        rateObs = player.observe(\.rate, options: [.new]) { [weak self] pl, _ in
            Task { @MainActor in self?.checkPlayerStopped(pl) }
        }
        statusObs = player.observe(\.timeControlStatus, options: [.new]) { [weak self] pl, _ in
            Task { @MainActor in self?.checkPlayerStopped(pl) }
        }
    }
    private func handleTrackEnded(_ item: AVPlayerItem) {
        guard playing, av?.currentItem === item else { return }
        let oid = ObjectIdentifier(item)
        guard lastEndedItem != oid else { return }
        lastEndedItem = oid
        autoNext()
    }
    private func clearPlannedNext() {
        plannedNextIndex = nil
        plannedNextSongId = ""
    }
    // 下一首是哪首：单曲循环没有下一首；随机模式提前抽定并记住
    // （预解析的就是切歌时真播的那首）；顺序/列表循环按下标推。
    // 计划失效（待放删歌/清空/重排、计划正好是当前歌）就作废重抽
    private func plannedNextIndexValue() -> Int? {
        guard queue.count > 1, repeatMode != 1 else { return nil }
        if shuffle {
            if let pi = plannedNextIndex, queue.indices.contains(pi),
               pi != index, queue[pi].id == plannedNextSongId {
                return pi
            }
            var i = index
            while i == index { i = Int.random(in: 0..<queue.count) }
            plannedNextIndex = i
            plannedNextSongId = queue[i].id
            return i
        }
        let ni = index + 1 < queue.count ? index + 1 : (repeatMode == 2 ? 0 : -1)
        return (ni >= 0 && ni != index) ? ni : nil
    }
    // 预解析下一首链接（顺序/列表循环/随机都预解析）：后台播完切歌时
    // 直接 start，不用现解析。解析全程挂后台任务：当前歌播完/被暂停的
    // 瞬间没有音频保活，没挂任务解析会被系统挂起冻住、等回前台才继续
    private func preloadNext() {
        guard let ni = plannedNextIndexValue() else { return }
        let nxt = queue[ni]
        guard (nxt.url ?? "").isEmpty, SongCache.shared.localURL(for: nxt, quality: quality) == nil else { return }
        guard preloadingSongId != nxt.id else { return }
        preloadingSongId = nxt.id
        preloadTask?.cancel()
        let targetId = nxt.id
        let bg = BackgroundTaskBox(name: "cmusic-preload-next")
        preloadTask = Task {
            defer { bg.end() }
            if let r = try? await SourceEngine.shared.resolve(song: nxt, sources: sources, quality: quality),
               let i = queue.firstIndex(where: { $0.id == targetId }) {
                queue[i].url = r.url
            }
            if preloadingSongId == targetId { preloadingSongId = "" }
        }
    }
    // 系统卡由 Now Playing 元数据驱动：选系统卡/都显示才发布歌名/歌手/
    // 专辑/封面/时长/进度/速率，锁屏系统播放卡、系统灵动岛媒体显示、
    // 控制中心和耳机/车载都读它；选 App 蓝色卡则元数据清 nil 且
    // playbackState 停报（.stopped）——只清元数据、还上报 playing/paused
    // 时系统仍认这个 App 是当前播放源，照样在锁屏生成系统卡（0.5.2
    // 实测：选 App 显示仍能看到系统卡，根因就是先无条件报了状态）。
    // 代价：App 蓝色模式下耳机/车载/控制中心远程控制可能不被系统路由，
    // 蓝色卡按钮走 Intent 不受影响。远程命令 handler 始终注册保留。
    // 切歌/播放/暂停/seek 落稳/封面下载完都经 syncLiveActivity 或
    // 直接调用走到这里刷新，进度靠 elapsed + rate 由系统外推，
    // 不用每秒重发。
    private func clearSystemNowPlaying() {
        let center = MPNowPlayingInfoCenter.default()
        center.playbackState = .stopped
        center.nowPlayingInfo = nil
    }
    private func updateNowPlaying() {
        guard lockScreenDisplayMode.showsSystemCard, let cur = song else {
            clearSystemNowPlaying()
            return
        }
        let center = MPNowPlayingInfoCenter.default()
        center.playbackState = playing ? .playing : .paused
        // 时长/进度只认当前歌的播放器：切歌解析期间 av 还是上一首，
        // 拿它的时长/位置发系统卡会串歌，这时退回标注时长 + progress
        let isCurrentPlayer = loadedSongId == cur.id && !loadedURL.isEmpty
        let total = isCurrentPlayer && duration > 0 ? duration : cur.durationSec
        var elapsed = isCurrentPlayer ? playhead : progress * total
        if !elapsed.isFinite || elapsed < 0 { elapsed = 0 }
        if total > 0 { elapsed = min(elapsed, total) }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: cur.title,
            MPMediaItemPropertyArtist: cur.artist,
            MPMediaItemPropertyAlbumTitle: cur.album,
            MPMediaItemPropertyMediaType: MPMediaType.music.rawValue,
            MPNowPlayingInfoPropertyIsLiveStream: false,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: elapsed,
            MPNowPlayingInfoPropertyPlaybackRate: playing ? 1.0 : 0.0,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: 1.0,
        ]
        if total > 0 { info[MPMediaItemPropertyPlaybackDuration] = total }
        if let artwork = nowPlayingArtworkImage(for: cur) {
            info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: artwork.size) { _ in artwork }
        }
        center.nowPlayingInfo = info
    }
    // 系统卡封面：优先内存缓存的高清图，其次 App Group 封面文件，
    // 再退回灵动岛小缩略图；都按歌曲 id 对上才用，防串上一首
    private func nowPlayingArtworkImage(for cur: Song) -> UIImage? {
        if nowPlayingArtworkSongId == cur.id, let img = nowPlayingArtwork { return img }
        if coverFileId == cur.id,
           let dir = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "group.com.az.cmusic.player"),
           let img = UIImage(contentsOfFile: dir.appendingPathComponent("cover.jpg").path) {
            nowPlayingArtwork = img
            nowPlayingArtworkSongId = cur.id
            return img
        }
        if let thumb = coverThumb, let img = UIImage(data: thumb) { return img }
        return nil
    }
    private var remoteCommandsSet = false
    // 远程命令 handler 是同步返回的：必须在返回前同步 beginBackgroundTask
    // 并等真出声再 end。旧写法起个 Task 就 return .success，暂停状态下
    // 没有音频保活，系统随即挂起进程，Task/解析被冻住——锁屏暂停后点
    // 播放不继续、切歌要解锁进 App 才动，就是这么来的
    private func remoteTarget(_ action: @escaping @MainActor (Player) async -> Void)
        -> (MPRemoteCommandEvent) -> MPRemoteCommandHandlerStatus {
        { [weak self] _ in
            guard let self = self else { return .commandFailed }
            let bg = BackgroundTaskBox(name: "cmusic-remote-command")
            Task { @MainActor in
                await action(self)
                bg.end()
            }
            return .success
        }
    }
    private func setupRemoteCommands() {
        guard !remoteCommandsSet else { return }
        remoteCommandsSet = true
        let c = MPRemoteCommandCenter.shared()
        // play 是显式「播放」不是切换：旧写法接 toggleAndWait，playing
        // 标记与真实 rate 对不上时点播放反而暂停。toggle 单独接
        // togglePlayPauseCommand（耳机/锁屏磁贴的切换走这条，之前没注册）
        c.playCommand.isEnabled = true
        c.playCommand.addTarget(handler: remoteTarget { await $0.resumeAndWait() })
        c.pauseCommand.isEnabled = true
        c.pauseCommand.addTarget(handler: remoteTarget { $0.pause() })
        c.togglePlayPauseCommand.isEnabled = true
        c.togglePlayPauseCommand.addTarget(handler: remoteTarget { await $0.toggleAndWait() })
        c.nextTrackCommand.isEnabled = true
        c.nextTrackCommand.addTarget(handler: remoteTarget { await $0.skipNextAndWait() })
        c.previousTrackCommand.isEnabled = true
        c.previousTrackCommand.addTarget(handler: remoteTarget { await $0.skipPrevAndWait() })
        // 没实现的命令明确禁用，不让系统磁贴显示点了没反应的控件
        c.seekForwardCommand.isEnabled = false
        c.seekBackwardCommand.isEnabled = false
        c.skipForwardCommand.isEnabled = false
        c.skipBackwardCommand.isEnabled = false
        c.changePlaybackPositionCommand.isEnabled = false
        c.ratingCommand.isEnabled = false
        c.likeCommand.isEnabled = false
        c.dislikeCommand.isEnabled = false
        c.bookmarkCommand.isEnabled = false
    }
    // rate 变 0 且状态 paused（不是缓冲 waiting、不是播完、不是刚按下播放）= 被系统/其他软件停了。
    // 灵动岛切歌后新歌还在解析/缓冲、没真正出过声时 rate 也是 0，那不是被占用，
    // 必须 playerDidPlay 为真才判定，避免进 App 看到「被占用」误报
    private func checkPlayerStopped(_ player: AVPlayer) {
        if player.rate > 0 { playerDidPlay = true; autoSkipCount = 0; interruptedSongId = "" }
        // 灵动岛强制恢复窗口内：会话/播放器还在起来，rate 暂时为 0 不是被打断
        if Date() < forcePlayUntil { return }
        guard playing, playerDidPlay, av === player, player.rate == 0, player.timeControlStatus == .paused else { return }
        guard player.currentItem?.status == .readyToPlay else { return }
        guard Date().timeIntervalSince(lastPlayAt) > 2.5 else { return }
        if duration > 0 {
            let remain = duration - player.currentTime().seconds
            if remain.isFinite, remain <= 1.0 { return }
        }
        wasPlayingBeforeInterruption = false
        msg = "已被其他应用打断，暂停中"
        systemPause()
    }
    static func loadFavSongs() -> [Song] {
        guard let d = UserDefaults.standard.data(forKey: "favSongs"),
              let v = try? JSONDecoder().decode([Song].self, from: d) else { return [] }
        return v
    }
    var song: Song? { queue.indices.contains(index) ? queue[index] : nil }
    var duration: Double {
        if let d = av?.currentItem?.duration.seconds, d.isFinite, d > 0 { return d }
        return song?.durationSec ?? 0
    }
    func toggle() {
        if playing { pause(); return }
        if song == nil, launchRandomAvailable { launchPlay(); return }
        play()
    }
    // 刚进 App 未选歌点播放：优先播最近播放的歌单（整张歌单进待放，
    // 在歌单里随机选一首播，不固定上次那首/第一首）；没有最近记录才随机抽歌单/歌曲
    private func launchPlay() {
        guard !randomLoading else { return }
        if let recent = loadRecentPlaylist() {
            // 有歌单信息就重新拉整张歌单：本地快照可能只有一首（收藏只有一首时
            // 存的、或旧版本存残的），只用快照待放就只有一首。拉不到再用快照兜底
            if let pl = recent.playlist {
                randomLoading = true
                msg = "加载最近歌单…"
                Task {
                    let fresh = try? await PlatformAPI.tracks(pl)
                    randomLoading = false
                    guard song == nil, launchRandomAvailable else { return }
                    let tracks = (fresh != nil && !fresh!.isEmpty) ? fresh! : recent.tracks
                    // 整张都拉不到、快照又只有一首：别只播一首，改随机抽整张歌单
                    if tracks.count <= 1, fresh == nil { randomPlayOnLaunch(); return }
                    // 整张进待放，随机选一首播；能避开上次那首就避开，避免看起来固定
                    let songId = UserDefaults.standard.string(forKey: "recentSongId") ?? ""
                    let pool = tracks.filter { $0.id != songId }
                    let pick = (pool.isEmpty ? tracks : pool).randomElement() ?? tracks[0]
                    msg = ""
                    playSong(pick, all: tracks, playlist: pl, playlistName: recent.name)
                }
                return
            }
            if recent.tracks.count > 1 {
                // 快照整张进待放，同样随机选一首，能避开上次那首就避开
                let songId = UserDefaults.standard.string(forKey: "recentSongId") ?? ""
                let pool = recent.tracks.filter { $0.id != songId }
                let pick = (pool.isEmpty ? recent.tracks : pool).randomElement() ?? recent.tracks[0]
                playSong(pick, all: recent.tracks, playlist: recent.playlist, playlistName: recent.name)
                return
            }
            // 快照只有一首又没有歌单信息可重拉：落到随机抽整张歌单，不只播一首
        }
        randomPlayOnLaunch()
    }
    private func loadRecentPlaylist() -> RecentPlaylist? {
        guard let d = UserDefaults.standard.data(forKey: "recentPlaylist"),
              let v = try? JSONDecoder().decode(RecentPlaylist.self, from: d),
              !v.tracks.isEmpty else { return nil }
        return v
    }
    // 明确从一张歌单点播时记下整张快照（解析链接会过期，快照里去掉，下次重新解析/走缓存）
    private func saveRecentPlaylist() {
        guard !queue.isEmpty, currentPlaylistInfo != nil || !currentPlaylistName.isEmpty else { return }
        // 同一张歌单已有更大的快照时不许用小队列覆盖（待放被清空到一首后
        // 再点播会把最近歌单存成一首，下次进 App 就只有一首）
        if let old = loadRecentPlaylist(), old.tracks.count > queue.count,
           old.playlist?.id == currentPlaylistInfo?.id, currentPlaylistInfo != nil {
            if let cur = song { UserDefaults.standard.set(cur.id, forKey: "recentSongId") }
            return
        }
        let slim = queue.map { t -> Song in var c = t; c.url = nil; c.lyrics = []; return c }
        let recent = RecentPlaylist(playlist: currentPlaylistInfo,
                                    name: currentPlaylistInfo?.name ?? currentPlaylistName,
                                    tracks: slim)
        if let d = try? JSONEncoder().encode(recent) {
            UserDefaults.standard.set(d, forKey: "recentPlaylist")
        }
        if let cur = song { UserDefaults.standard.set(cur.id, forKey: "recentSongId") }
    }
    // 歌单内切歌只更新最近播到的那首，不重写整张快照
    private func recordRecentSong() {
        guard currentPlaylistInfo != nil || !currentPlaylistName.isEmpty, let cur = song else { return }
        UserDefaults.standard.set(cur.id, forKey: "recentSongId")
    }
    // 刚进 App 未选歌点播放：从本地收藏 + 已登录平台歌单里随机抽一首播，
    // 整张歌单进待放（切歌/循环/随机照常）。没有可用歌曲如实提示，不造假
    private func randomPlayOnLaunch() {
        guard !randomLoading else { return }
        randomLoading = true
        msg = "随机选歌中…"
        Task {
            defer { randomLoading = false }
            // 候选：收藏算一张，四个平台只查有 cookie 的（已登录），并发拉歌单列表
            var candidates: [(name: String, playlist: PlaylistInfo?)] = []
            if !favSongs.isEmpty { candidates.append((name: "我的收藏", playlist: nil)) }
            var errors: [String] = []
            let logged = platforms.map { $0.name }.filter { !PlatformAPI.cookie($0).isEmpty }
            let fetched = await withTaskGroup(of: (String, [PlaylistInfo], String).self) { group in
                for name in logged {
                    group.addTask {
                        do { return (name, try await PlatformAPI.playlists(name), "") }
                        catch { return (name, [], (error as? APIError)?.msg ?? error.localizedDescription) }
                    }
                }
                var out: [(String, [PlaylistInfo], String)] = []
                for await r in group { out.append(r) }
                return out
            }
            for (name, list, err) in fetched {
                if list.isEmpty, !err.isEmpty { errors.append("\(name)：\(err)") }
                for pl in list where pl.count != 0 { candidates.append((name: name, playlist: pl)) }
            }
            guard song == nil, launchRandomAvailable else { return }
            if candidates.isEmpty {
                playing = false
                msg = errors.isEmpty
                    ? "还没有可用歌曲：先登录平台或收藏歌曲，再点播放随机播"
                    : "随机选歌失败：\(errors[0])"
                return
            }
            // 随机顺序逐个试，最多试 6 张，某张拉不到/为空就换下一张；
            // 只有一首的（比如收藏只有一首）先记下兜底，优先整张歌单进待放
            var singleFallback: (Song, [Song], PlaylistInfo?, String)? = nil
            for cand in candidates.shuffled().prefix(6) {
                let tracks: [Song]
                if let pl = cand.playlist {
                    do { tracks = try await PlatformAPI.tracks(pl) }
                    catch {
                        errors.append("\(cand.name)：\((error as? APIError)?.msg ?? error.localizedDescription)")
                        continue
                    }
                } else {
                    tracks = favSongs
                }
                guard song == nil, launchRandomAvailable else { return }
                if tracks.count == 1, singleFallback == nil {
                    singleFallback = (tracks[0], tracks, cand.playlist, cand.name)
                    continue
                }
                if let pick = tracks.randomElement() {
                    msg = ""
                    playSong(pick, all: tracks, playlist: cand.playlist,
                             playlistName: cand.playlist == nil ? cand.name : nil)
                    return
                }
            }
            if let fb = singleFallback {
                msg = ""
                playSong(fb.0, all: fb.1, playlist: fb.2,
                         playlistName: fb.2 == nil ? fb.3 : nil)
                return
            }
            playing = false
            msg = errors.isEmpty ? "歌单里没有可播的歌曲，先去歌单选一首" : "随机选歌失败：\(errors[0])"
        }
    }
    func skipNext() { autoSkipCount = 0; interruptedSongId = ""; playing = true; next() }
    func skipPrev() { autoSkipCount = 0; interruptedSongId = ""; playing = true; prev() }
    // 灵动岛按钮在后台唤起 App：intent 必须等到真出声再返回，否则系统把
    // App 挂起，音源解析 Task 被冻住，切了歌却不播放
    func skipNextAndWait() async {
        guard !queue.isEmpty else { return }
        forcePlayUntil = Date().addingTimeInterval(8)
        forceNextPlay = true
        activateSessionForced()
        skipNext()
        await waitPlaybackStart(force: true)
    }
    func skipPrevAndWait() async {
        guard !queue.isEmpty else { return }
        forcePlayUntil = Date().addingTimeInterval(8)
        forceNextPlay = true
        activateSessionForced()
        skipPrev()
        await waitPlaybackStart(force: true)
    }
    // 灵动岛点播放/暂停：真正在播/缓冲才暂停；被打断停住（playing 标记还留着
    // 但 rate 已是 0）或已暂停时，强制激活会话恢复当前歌继续播，不被占用拦
    // 锁屏/控制中心显式点「播放」：只恢复、绝不暂停。已出声就什么都
    // 不做；缓冲/解析中就等它出声；暂停/被打断停住就强制恢复当前歌
    // 同位置继续（已加载播放器还在时 start 同链接直接 av.play）
    func resumeAndWait() async {
        if playing, (av?.rate ?? 0) > 0 { return }
        if playing, av?.timeControlStatus == .waitingToPlayAtSpecifiedRate {
            await waitPlaybackStart(force: true)
            return
        }
        if playing, av == nil, interruptedSongId.isEmpty {
            // 正在解析新歌：等它出声，别重复触发解析；等完还没出声且
            // playing 已被解析失败清掉，就落到下面强制恢复再试一次
            await waitPlaybackStart(force: true)
            if (av?.rate ?? 0) > 0 || playing { return }
        }
        forceResumeCurrent()
        await waitPlaybackStart(force: true)
    }
    func toggleAndWait() async {
        let buffering = av?.timeControlStatus == .waitingToPlayAtSpecifiedRate
        if playing, (av?.rate ?? 0) > 0 || buffering {
            pause()
            return
        }
        if playing, av == nil, interruptedSongId.isEmpty {
            // 正在解析新歌：等它出声，别重复触发解析；解析死了
            // （playing 被清）就强制恢复当前歌，不许点了没反应
            await waitPlaybackStart(force: true)
            if (av?.rate ?? 0) > 0 || playing { return }
        }
        forceResumeCurrent()
        await waitPlaybackStart(force: true)
    }
    // 强制激活音频会话：设类别后直接激活，失败重设类别再激活一次；
    // 实在激活不了也不拦播放，后面照样 av.play() 执行。
    // 不许先 setActive(false) 再激活：锁屏后台下停用会丢掉 Now Playing
    // 身份和后台起播资格，再激活经常直接失败，暂停后点播放就不继续。
    // .playback 独占类别 setActive(true) 本身就会打断其他应用，不用先停
    private func activateSessionForced() {
        let session = AVAudioSession.sharedInstance()
        let opts: AVAudioSession.CategoryOptions = mixWithOthers ? [.mixWithOthers] : []
        try? session.setCategory(.playback, mode: .default, options: opts)
        do {
            try session.setActive(true)
        } catch {
            try? session.setCategory(.playback, mode: .default, options: opts)
            try? session.setActive(true)
        }
    }
    private func forceResumeCurrent() {
        guard song != nil else { toggle(); return }
        sessionRetryTask?.cancel(); sessionRetryTask = nil
        wasPlayingBeforeInterruption = false
        forcePlayUntil = Date().addingTimeInterval(8)
        playing = true
        activateSessionForced()
        playAttempt(retry: 0, force: true)
    }
    private func waitPlaybackStart(force: Bool = false) async {
        let deadline = Date().addingTimeInterval(25)
        var reforce = 0
        var lastAssert = Date.distantPast
        while Date() < deadline {
            if (av?.rate ?? 0) > 0 { return }
            if !playing {
                // 强制恢复中途又被系统停掉：再强制拉起当前歌（最多两次），
                // 不让灵动岛点播放没反应
                guard force, reforce < 2, song != nil else { return }
                reforce += 1
                forceResumeCurrent()
            } else if force, av != nil, Date().timeIntervalSince(lastAssert) > 1 {
                // 还没出声就每秒重申：强制激活会话 + av.play()，直到真出声
                lastAssert = Date()
                activateSessionForced()
                av?.play()
            }
            try? await Task.sleep(nanoseconds: 200_000_000)
        }
    }
    func playAt(_ i: Int) {
        guard queue.indices.contains(i) else { return }
        autoSkipCount = 0; interruptedSongId = ""; clearPlannedNext()
        index = i; playing = true; restart()
    }
    // 播放器真实时间（progress 是 0.1 秒定时器刷的，拿它算歌词会慢一拍）
    var playhead: Double {
        if let t = av?.currentTime().seconds, t.isFinite { return t }
        return progress * duration
    }
    // 歌词判定时间 = 真实播放时间 + 校准提前量（正 = 提前显示）。
    // App 内歌词、灵动岛、小组件、点歌词落点全用同一口径，不再各算各的
    var lyricNow: Double { playhead + lyricAdvance }
    func currentLyricIndex(now: Double) -> Int {
        var lo = 0
        var hi = lyricLines.count - 1
        var ans = -1
        while lo <= hi {
            let mid = (lo + hi) / 2
            if lyricLines[mid].time <= now { ans = mid; lo = mid + 1 } else { hi = mid - 1 }
        }
        return ans
    }
    var currentLyric: String {
        let idx = currentLyricIndex(now: lyricNow)
        return idx >= 0 ? lyricLines[idx].text : ""
    }
    func playSong(_ s: Song, all: [Song]? = nil, playlist: PlaylistInfo? = nil, playlistName: String? = nil) {
        launchRandomAvailable = false
        autoSkipCount = 0; interruptedSongId = ""; clearPlannedNext()
        if let all = all, !all.isEmpty {
            let base = Date().timeIntervalSince1970
            queue = all.enumerated().map { i, t -> Song in
                var c = t
                c.queueSeq = base + Double(i) * 0.001
                return c
            }
            index = queue.firstIndex(where: { $0.id == s.id }) ?? 0
            applySavedQueueSort()
            currentPlaylistInfo = playlist
            currentPlaylistName = playlist?.name ?? playlistName ?? ""
            saveRecentPlaylist()
        } else if let i = queue.firstIndex(where: { $0.id == s.id }) {
            index = i
            recordRecentSong()
        } else {
            // 单曲播放（搜索等）：不算歌单，清掉上下文，不覆盖最近歌单记录
            currentPlaylistInfo = nil; currentPlaylistName = ""
            var one = s
            one.queueSeq = Date().timeIntervalSince1970
            queue.append(one); index = queue.count - 1
        }
        progress = 0; clock.seconds = 0; seekGeneration += 1; seekWaitGeneration += 1; loadedURL = ""; loadedSongId = ""; pendingSeek = nil; seekInFlight = false; playerDidPlay = false; seekCorrectionSongId = ""; calibSeekContaminatedSongId = ""
        handoffForCrossfade()
        refreshCoverColors(); refreshLyrics()
        playing = true; play()
    }
    // 切歌时旧播放器先不硬停：过渡开着且旧歌真在出声，就留作淡出层，
    // 等新歌开始播时淡出（解析期间旧歌继续播，不留空档）；否则直接停
    private func handoffForCrossfade() {
        let vol = av?.volume ?? 1
        finishFade()
        if crossfadeSec > 0, playing, let old = av, old.rate > 0 {
            old.volume = vol
            outgoing = old
        } else {
            av?.pause()
        }
        av = nil
    }
    // 立即结束淡出：停掉淡出层，当前播放器音量恢复满格
    private func finishFade() {
        fadeTask?.cancel(); fadeTask = nil
        outgoing?.pause(); outgoing = nil
        av?.volume = 1
    }
    // 新歌已开始播：旧歌在过渡时长内淡出、新歌淡入，淡完停旧歌
    private func beginCrossfade() {
        guard let old = outgoing, let cur = av, crossfadeSec > 0 else { finishFade(); return }
        fadeTask?.cancel()
        let steps = max(1, crossfadeSec * 20)
        let oldStart = old.volume
        cur.volume = 0
        fadeTask = Task { [weak self] in
            for i in 1...steps {
                try? await Task.sleep(nanoseconds: 50_000_000)
                if Task.isCancelled { return }
                let f = Float(i) / Float(steps)
                old.volume = oldStart * (1 - f)
                cur.volume = f
            }
            old.pause()
            cur.volume = 1
            if self?.outgoing === old { self?.outgoing = nil }
            self?.fadeTask = nil
        }
    }
    func play() { playAttempt(retry: 0) }
    private func playAttempt(retry: Int, force: Bool = false) {
        let force = force || forceNextPlay
        forceNextPlay = false
        guard let cur = song else { msg = "还没有选歌，去歌单或搜索选一首"; playing = false; endLiveActivity(); return }
        do {
            try applyAudioSession(activate: true)
        } catch {
            // 灵动岛强制播放：会话激活失败也不拦，照样恢复/开始当前歌
            if force {
                activateSessionForced()
            } else {
            // 灵动岛按钮在后台唤起 App 切歌时，激活会话偶尔瞬时失败，
            // 先隔一会儿重试两次，不要一上来就报「被占用」并暂停
            if retry < 2 {
                playing = true; msg = "正在恢复播放…"; syncLiveActivity()
                sessionRetryTask?.cancel()
                let targetId = cur.id
                sessionRetryTask = Task { [weak self] in
                    try? await Task.sleep(nanoseconds: UInt64(retry == 0 ? 500_000_000 : 1_200_000_000))
                    guard !Task.isCancelled, let self = self, self.playing, self.song?.id == targetId else { return }
                    self.playAttempt(retry: retry + 1)
                }
                return
            }
            // 被占用暂停：记下当前歌和位置，再点播放继续这首同位置，不跳下一首
            interruptedSongId = cur.id
            let t = av?.currentTime().seconds ?? 0
            interruptedPosition = (t.isFinite && t > 0) ? t : progress * duration
            finishFade()
            playing = false; timer?.invalidate(); lyricTask?.cancel()
            msg = "音频被其他应用占用，已暂停"
            syncLiveActivity(); return
            }
        }
        // 恢复被占用/打断的当前歌：已加载的播放器还在就同位置直接续播，
        // 不重新解析、不换链接；播放器被清掉/链接坏了就按记下的位置重新加载这首
        if resumingInterrupted, pendingSeek == nil, interruptedPosition > 0 {
            pendingSeekFrom = playhead
            pendingSeekDeadline = Date().addingTimeInterval(10)
            pendingSeek = interruptedPosition
        }
        if let av = av, loadedSongId == cur.id, !loadedURL.isEmpty,
           av.currentItem?.status != .failed {
            let remain = duration - av.currentTime().seconds
            if !remain.isFinite || remain > 1.0 {
                pendingSeek = nil
                start(url: loadedURL)
                return
            }
        }
        if let local = SongCache.shared.localURL(for: cur, quality: quality) {
            start(url: local.absoluteString)
        } else if let u = cur.url, !u.isEmpty {
            start(url: u)
            SongCache.shared.cache(song: cur, from: u, quality: quality)
        } else {
            playing = true; msg = "音源解析中…"; syncLiveActivity(); updateNowPlaying()
            let targetId = cur.id
            // 后台切歌解析必须挂后台任务：上一首已停、没有音频保活，
            // 不挂的话解析 Task 被系统挂起冻住，回前台才继续播
            let bg = BackgroundTaskBox(name: "cmusic-resolve-current")
            Task {
                defer { bg.end() }
                do {
                    let r = try await SourceEngine.shared.resolve(song: cur, sources: sources, quality: self.quality)
                    guard self.song?.id == targetId else { return }
                    let u = r.url
                    if let i = self.queue.firstIndex(where: { $0.id == targetId }) {
                        self.queue[i].url = u
                    }
                    SongCache.shared.cache(song: cur, from: u, quality: r.quality)
                    self.msg = ""
                    if self.playing { self.start(url: u) } else { self.syncLiveActivity() }
                } catch {
                    guard self.song?.id == targetId else { return }
                    // 正常播放解析不到才自动跳下一首；恢复被占用/打断的当前歌
                    // 解析失败也停在这首，点播放再试，不许跳歌
                    if self.autoSkipAfterFailure() { return }
                    self.finishFade()
                    self.playing = false
                    self.syncLiveActivity()
                    self.msg = self.resumingInterrupted
                        ? "当前歌曲恢复失败，点播放再试"
                        : "解析不到播放链接：\((error as? APIError)?.msg ?? error.localizedDescription)"
                }
            }
        }
    }
    private func start(url: String) {
        guard let u = URL(string: url) else { playing = false; msg = "播放链接不对"; return }
        if av == nil || loadedURL != url || av?.currentItem?.status == .failed {
            if av !== outgoing { av?.pause() }
            // 本地缓存文件用精确时长/时序资产：系统会扫帧建索引，
            // duration 和 seek 落点都按真实帧位置，不按平均码率估算
            // （流式远程文件开这个会等整首下载完才播，不能开）。
            let asset = u.isFileURL
                ? AVURLAsset(url: u, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
                : AVURLAsset(url: u)
            let item = AVPlayerItem(asset: asset)
            av = AVPlayer(playerItem: item)
            // 新播放项换一代次：包络/电平从此只记这首，旧歌淡出层不记账。
            // 缓存文件与流式走同一条 start 路径，校准同口径
            calibGen &+= 1
            if calibGen == 0 { calibGen = 1 }
            EQShared.setActiveGen(calibGen)
            attachEQ(to: item, generation: calibGen)
            loadedURL = url; loadedSongId = song?.id ?? ""; playerDidPlay = false
            if let player = av { observePlayer(player) }
        }
        if let target = pendingSeek {
            // 不先清除：item 还没 ready 时零容差 seek 可能落不稳（以前清掉就
            // 再没人补跳，点歌词/恢复位置就对不上）。落稳才清，ready 时也会补跳
            if duration > 0 { progress = min(1, target / duration) }
            preciseSeek(target)
        }
        lastPlayAt = Date(); msg = ""
        av?.play(); playing = true; startTimer(); syncLiveActivity()
        setupRemoteCommands(); updateNowPlaying(); preloadNext()
        // 新歌出声的同时旧歌淡出（没有淡出层时 finishFade 只恢复音量）
        if outgoing != nil { beginCrossfade() } else { av?.volume = 1 }
    }
    func pause() {
        seekWaitGeneration += 1
        sessionRetryTask?.cancel(); sessionRetryTask = nil
        forcePlayUntil = Date.distantPast; forceNextPlay = false
        wasPlayingBeforeInterruption = false
        finishFade()
        av?.pause(); playing = false; timer?.invalidate(); lyricTask?.cancel(); syncLiveActivity(); updateNowPlaying()
    }
    // 定时关闭：设置里选时长后调用；到点先 3 秒淡出再暂停，音量恢复，
    // 下次点播放正常出声。改选/关闭会取消上一轮计时
    func applySleepTimer() {
        sleepTask?.cancel(); sleepTask = nil
        guard sleepMinutes > 0 else { sleepEndText = ""; return }
        let mins = sleepMinutes
        let end = Date().addingTimeInterval(Double(mins) * 60)
        let f = DateFormatter(); f.dateFormat = "HH:mm"
        sleepEndText = f.string(from: end)
        msg = "定时关闭：\(mins) 分钟后（\(sleepEndText)）暂停播放"
        sleepTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(mins) * 60 * 1_000_000_000)
            if Task.isCancelled { return }
            // 淡出 3 秒再暂停，不突然断声
            for i in 1...10 {
                if Task.isCancelled { return }
                self.av?.volume = 1 - Float(i) / 10
                try? await Task.sleep(nanoseconds: 300_000_000)
            }
            if Task.isCancelled { self.av?.volume = 1; return }
            self.pause()
            self.av?.volume = 1
            self.sleepMinutes = 0
            self.sleepEndText = ""
            self.msg = "定时关闭时间到，已暂停播放"
        }
    }
    // 当前播放器是不是正在播当前这首（切歌解析中 av 可能是空的/旧的，
    // 这时 seek 旧播放器没用，要记 pendingSeek 等新歌加载完再跳）
    private var hasCurrentPlayer: Bool {
        av != nil && loadedSongId == (song?.id ?? "") && !loadedURL.isEmpty
    }
    // 精确 seek：零容差落点（默认容差在流式/VBR 音频上能差几秒，点歌词就对不上段落）。
    // 没落稳（finished = false）或落点离目标 > 0.75 秒时同代次内重试；
    // 切歌/新 seek 代次变化就放弃旧目标。落稳才清 pendingSeek，并按
    // 真实时间刷新进度与歌词（seek 完成前高亮冻结，不抢跑）。
    // 同一目标 seek 还在飞时重复调用直接返回：定时器补跳/item ready
    // 补跳若重发，会取消在飞的 seek 从头来，慢网络下永远落不稳，
    // 这是点歌词后对不上的主因之一。补跳期限只在新目标时设定，
    // 重试不许顺延，否则 10 秒上限永远到不了。
    private func preciseSeek(_ target: Double, tolerance: Double = 0, retries: Int = 3) {
        if seekInFlight, pendingSeek == target { return }
        if pendingSeek != target {
            pendingSeekFrom = playhead
            pendingSeekDeadline = Date().addingTimeInterval(10)
        }
        pendingSeek = target
        lastSeekAttemptAt = Date()
        guard let av = av else { return }
        seekGeneration += 1
        let generation = seekGeneration
        seekInFlight = true
        let tol = CMTime(seconds: tolerance, preferredTimescale: 1000)
        av.seek(to: CMTime(seconds: target, preferredTimescale: 1000),
                toleranceBefore: tol, toleranceAfter: tol) { [weak self] finished in
            Task { @MainActor in
                guard let self = self, self.seekGeneration == generation, self.av === av else { return }
                self.seekInFlight = false
                let t = av.currentTime().seconds
                // 报落稳但实际落点离目标远（流式/VBR 落点误差）：重试，
                // 不许清掉 pendingSeek 就当对齐了
                let landedFar = finished && t.isFinite && abs(t - target) > 0.75
                if finished, !landedFar {
                    if self.pendingSeek == target { self.pendingSeek = nil }
                    if t.isFinite {
                        self.clock.seconds = t
                        if self.duration > 0 { self.progress = min(1, max(0, t / self.duration)) }
                    }
                    self.syncLiveActivity()
                } else if retries > 0 {
                    try? await Task.sleep(nanoseconds: 300_000_000)
                    guard self.seekGeneration == generation, self.av === av else { return }
                    self.preciseSeek(target, tolerance: tolerance, retries: retries - 1)
                } else {
                    // 重试用完：位置已到目标附近算落稳；真没到就留着
                    // pendingSeek，定时器在期限内补跳（不在飞时才补）
                    if t.isFinite, abs(t - target) <= 0.75, self.pendingSeek == target {
                        self.pendingSeek = nil
                        self.clock.seconds = t
                    }
                    self.syncLiveActivity()
                }
            }
        }
    }
    private func applyPendingSeekIfNeeded() {
        guard let target = pendingSeek, hasCurrentPlayer, !seekInFlight else { return }
        if abs(playhead - target) <= 0.35 { pendingSeek = nil; return }
        preciseSeek(target)
    }
    // 当前加载的是不是本地缓存文件（本地 seek 精确，流式 VBR seek 是估算）
    private var loadedIsLocalFile: Bool { loadedURL.hasPrefix("file:") }
    // 流式 seek 一律按估算落点处理，包括 FLAC：远程文件没有本地索引时
    // AVPlayer 对 FLAC 同样按字节估算，旧逻辑把 flac/wav/ogg 豁免掉，
    // 无损音质点歌词永远不切本地校正，落点误差随目标位置成比例放大
    // （内容滞后报时 = 歌词偏快，越到后面越偏）。只有本地文件精确。
    private var loadedSeekIsEstimated: Bool { !loadedIsLocalFile }
    // 缓存下好后切本地文件、按当前应到位置重新精确 seek：流式估算落点
    // 的内容误差在这一步真正消除。定时器每秒查一次（查缓存要扫目录，
    // 不能每 tick 查）；换歌/已切本地/过期就放弃，不拽用户位置。
    private func maybeCorrectSeekWithCache() {
        guard !seekCorrectionSongId.isEmpty else { return }
        if song?.id != seekCorrectionSongId || loadedIsLocalFile
            || Date() > seekCorrectionDeadline {
            seekCorrectionSongId = ""
            return
        }
        guard playing, hasCurrentPlayer, !seekInFlight,
              Date().timeIntervalSince(lastSeekCorrectionCheckAt) >= 1 else { return }
        lastSeekCorrectionCheckAt = Date()
        guard let cur = song,
              let local = SongCache.shared.seekLocalURL(for: cur, preferred: quality) else { return }
        // 应到位置 = 现在报的播放位置（从点击目标按真实速度走到的地方）；
        // 切本地后精确 seek 到这里，唱到的内容和歌词高亮重新一致
        let desired = playhead
        seekCorrectionSongId = ""
        calibSeekContaminatedSongId = ""
        finishFade()
        pendingSeekFrom = desired
        pendingSeekDeadline = Date().addingTimeInterval(10)
        pendingSeek = desired
        start(url: local.absoluteString)
    }
    func seek(_ p: Double) {
        progress = min(1, max(0, p))
        // 时长口径取实际与标注的较大值：流式 VBR 的 item duration 是
        // 估算的，可能比真实短，拿它算落点/夹上限会把后面的位置算错
        let total = max(duration, song?.durationSec ?? 0)
        if total > 0 { seekToTime(progress * total) }
        syncLiveActivity()
    }
    // 点歌词跳到该句并播放。落点和显示判定同一口径：该句在
    // line.time - 所属段提前量 时亮起，点它就跳到那个真实时间，听到
    // 和亮起是同一句（只减一次，不叠加；高亮判定是 playhead + 当前
    // 段提前量）。用已存段值而不是平滑途中的 lyricAdvance，免得落点
    // 按旧值算、高亮随后平滑到新值，两边差出一段
    func seekToLyric(_ line: LyricLine) {
        let key = (song?.id ?? "") + "|" + String(line.id)
        if key == lastLyricSeekKey, Date().timeIntervalSince(lastLyricSeekAt) < 0.6 { return }
        lastLyricSeekKey = key
        lastLyricSeekAt = Date()
        seekToTime(line.time - calibAdvance(atLyricTime: line.time))
    }
    func seekToTime(_ t: Double) {
        guard let cur = song else { return }
        var target = max(0, t)
        // 夹上限用实际与标注时长的较大值：流式 VBR 的 item duration 是
        // 按平均码率估算的，可能比真实短几秒，拿它夹会把后面歌词的
        // 落点提前夹掉（越靠后错越多）；歌词真超出音频时 seek 到结尾
        // 附近由自动切歌兜底，不在这里猜
        let total = max(duration, cur.durationSec)
        if total > 0 { target = min(target, max(0, total - 0.5)) }
        if total > 0 { progress = min(1, target / total) }
        // 高亮即时跳到点中那句（等下载的远目标除外：那时歌词先跟着
        // 当前音频走，下好跳过去再亮目标句，不抢跑）
        // 点歌词/拖进度时旧歌淡出层立刻停：两首叠着唱会听起来像没跳准
        finishFade()
        // 不预先写 pendingSeek：preciseSeek 里按出发位置记
        // pendingSeekFrom（预先写了它会以为目标没变、出发位置留旧值，
        // 补跳方向判断就错）；高亮等 seek 落稳再跳，不抢跑
        seekWaitGeneration += 1
        if hasCurrentPlayer, loadedSeekIsEstimated,
           let local = SongCache.shared.seekLocalURL(for: cur, preferred: quality) {
            // 本地文件已下好：直接切本地精确资产 seek，不走流式估算落点
            clock.seconds = target
            seekCorrectionSongId = ""
            calibSeekContaminatedSongId = ""
            pendingSeekFrom = playhead
            pendingSeekDeadline = Date().addingTimeInterval(10)
            pendingSeek = target
            start(url: local.absoluteString)
        } else if hasCurrentPlayer, loadedSeekIsEstimated, target >= 45 {
            // 远目标 + 流式估算落点：先流式跳过去必然偏（内容滞后报时，
            // 歌词偏快，目标越靠后偏越多），等整首下好再跳才是准的。
            // 等待期间当前歌继续播、歌词跟着当前音频走不抢跑，显示
            // 「定位中…」；6 秒下不好就退回流式跳 + 下好后校正。
            let gen = seekWaitGeneration
            let songId = cur.id
            let streamURL = loadedURL
            msg = "定位中…"
            seekCorrectionSongId = cur.id
            seekCorrectionDeadline = Date().addingTimeInterval(600)
            lastSeekCorrectionCheckAt = Date()
            calibSeekContaminatedSongId = cur.id
            EQShared.clearEnv(gen: calibGen)
            SongCache.shared.downloadForSeek(song: cur, from: streamURL, quality: quality) { [weak self] local in
                guard let self = self, self.seekWaitGeneration == gen,
                      self.song?.id == songId else { return }
                self.seekWaitGeneration += 1
                self.msg = ""
                if let local = local {
                    self.seekCorrectionSongId = ""
                    self.calibSeekContaminatedSongId = ""
                    self.clock.seconds = target
                    self.pendingSeekFrom = self.playhead
                    self.pendingSeekDeadline = Date().addingTimeInterval(10)
                    self.pendingSeek = target
                    self.start(url: local.absoluteString)
                } else {
                    // 下载失败：退回流式跳，校正登记保留，下次下好再对齐
                    self.clock.seconds = target
                    self.preciseSeek(target)
                    self.lastPlayAt = Date()
                    self.av?.play(); self.playing = true; self.startTimer()
                }
                self.syncLiveActivity()
            }
            Task { [weak self] in
                try? await Task.sleep(nanoseconds: 6_000_000_000)
                guard let self = self, self.seekWaitGeneration == gen,
                      self.song?.id == songId else { return }
                self.seekWaitGeneration += 1
                self.msg = ""
                self.clock.seconds = target
                self.preciseSeek(target)
                self.lastPlayAt = Date()
                self.av?.play(); self.playing = true; self.startTimer()
                self.syncLiveActivity()
            }
        } else if hasCurrentPlayer {
            clock.seconds = target
            preciseSeek(target)
            lastPlayAt = Date()
            av?.play(); playing = true; startTimer()
            if loadedSeekIsEstimated {
                // 近目标流式估算误差小，先跳过去；登记等下载下好切本地
                // 校正（缓存关着也下临时文件，校正不再因开关失效）
                seekCorrectionSongId = cur.id
                seekCorrectionDeadline = Date().addingTimeInterval(600)
                lastSeekCorrectionCheckAt = Date()
                calibSeekContaminatedSongId = cur.id
                EQShared.clearEnv(gen: calibGen)
                SongCache.shared.downloadForSeek(song: cur, from: loadedURL, quality: quality) { _ in }
            }
        } else {
            // 链接还没解析出来/播放器不是当前歌：记下目标，加载完在 start 里跳；
            // 若最终走流式，同样登记等缓存校正（走本地则校正检查自动放弃）
            clock.seconds = target
            pendingSeekFrom = playhead
            pendingSeekDeadline = Date().addingTimeInterval(10)
            pendingSeek = target
            seekCorrectionSongId = cur.id
            seekCorrectionDeadline = Date().addingTimeInterval(600)
            lastSeekCorrectionCheckAt = Date()
            playing = true; play()
        }
        syncLiveActivity()
    }
    private func saveMode() {
        UserDefaults.standard.set(repeatMode, forKey: "repeatMode")
        UserDefaults.standard.set(shuffle, forKey: "shuffle")
    }
    // 随机与循环互斥：点循环进单曲/列表循环时随机自动关；点随机开时循环自动关
    func cycleRepeat() {
        repeatMode = (repeatMode + 1) % 3
        if repeatMode != 0 { shuffle = false }
        saveMode()
        // 模式变了下一首就变了：作废旧计划，按新模式立刻预解析，
        // 不等当前歌播完在后台现解析
        clearPlannedNext(); preloadNext()
    }
    func toggleShuffle() {
        shuffle.toggle()
        if shuffle { repeatMode = 0 }
        saveMode()
        clearPlannedNext(); preloadNext()
    }
    // 待放歌单一个图标按钮：循环 <-> 随机 点一下切换（顺序态先进入列表循环），与播放页同一组状态
    func toggleQueueMode() {
        if shuffle {
            shuffle = false; repeatMode = 2
        } else if repeatMode == 0 {
            repeatMode = 2
        } else {
            shuffle = true; repeatMode = 0
        }
        saveMode()
        clearPlannedNext(); preloadNext()
    }
    // 待放排序更换：按保存的选择重排待放（播放顺序跟着变），当前歌不丢、不断播
    func sortQueue(mode: SongSortMode, ascending: Bool) {
        guard queue.count > 1 else { return }
        let curOffset = index
        let indexed = Array(queue.enumerated())
        let sorted: [(offset: Int, element: Song)]
        switch mode {
        case .original:
            sorted = indexed.sorted { a, b in
                let sa = a.element.queueSeq ?? Double(a.offset)
                let sb = b.element.queueSeq ?? Double(b.offset)
                if sa != sb { return sa < sb }
                return a.offset < b.offset
            }
        case .addedDate, .title:
            let ordered = sortedSongs(queue, mode: mode, ascending: ascending)
            var used = Set<Int>()
            sorted = ordered.map { song in
                let hit = indexed.first { !used.contains($0.offset) && $0.element.id == song.id && $0.element.queueSeq == song.queueSeq } ?? indexed.first { !used.contains($0.offset) }
                let item = hit ?? (offset: 0, element: song)
                used.insert(item.offset)
                return item
            }
        }
        queue = sorted.map { $0.element }
        index = sorted.firstIndex(where: { $0.offset == curOffset }) ?? 0
        clearPlannedNext(); preloadNext()
    }
    private func applySavedQueueSort() {
        let mode = SongSortMode(rawValue: UserDefaults.standard.string(forKey: "queueSortMode") ?? "") ?? .original
        guard mode != .original else { return }
        let asc = UserDefaults.standard.object(forKey: "queueSortAscending") as? Bool ?? true
        sortQueue(mode: mode, ascending: asc)
    }
    func next() {
        guard !queue.isEmpty else { return }
        if shuffle, queue.count > 1 {
            // 用预选并预解析好的那首，不再现抽（现抽的没预解析，
            // 后台切过去还要现解析）；没计划时 plannedNextIndexValue 现抽
            index = plannedNextIndexValue() ?? index
        } else {
            index = (index + 1) % queue.count
        }
        clearPlannedNext()
        restart()
    }
    func autoNext() {
        guard !queue.isEmpty else { return }
        if repeatMode == 1 { restart(); return }
        if shuffle { next(); return }
        if index >= queue.count - 1 {
            if repeatMode == 2 { clearPlannedNext(); index = 0; restart() }
            else { pause(); progress = 0; syncLiveActivity() }
        } else {
            clearPlannedNext(); index += 1; restart()
        }
    }
    func prev() { guard !queue.isEmpty else { return }; clearPlannedNext(); index = (index - 1 + queue.count) % queue.count; restart() }
    func jump(_ i: Int) { guard queue.indices.contains(i) else { return }; interruptedSongId = ""; clearPlannedNext(); index = i; restart() }
    private func restart() {
        progress = 0; clock.seconds = 0; seekGeneration += 1; seekWaitGeneration += 1; loadedURL = ""; loadedSongId = ""; pendingSeek = nil; seekInFlight = false; playerDidPlay = false; seekCorrectionSongId = ""; calibSeekContaminatedSongId = ""
        handoffForCrossfade()
        recordRecentSong()
        refreshCoverColors(); refreshLyrics()
        if playing { play() } else { syncLiveActivity() }
        // 切完立刻预选+预解析再下一首（暂停状态切歌也预解析，
        // 锁屏点下一首/播放时链接已在手）；Now Playing 同步新歌，
        // 解析期间锁屏磁贴不还挂着上一首
        updateNowPlaying(); preloadNext()
    }
    private func startTimer() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let s = self, s.playing, let av = s.av else { return }
                if av.rate > 0 { s.playerDidPlay = true; s.autoSkipCount = 0; s.interruptedSongId = "" }
                // 累计听歌时长：只算真出声的时间，按两次 tick 的实际间隔累加
                //（后台 tick 被系统拉长也能算准；间隔封顶 5 秒防挂起后误加）
                let tickNow = Date()
                if av.rate > 0, let last = s.lastTickAt {
                    let delta = min(5, max(0, tickNow.timeIntervalSince(last)))
                    s.totalListenSec += delta
                    s.unsavedListenSec += delta
                    // 显示精确到秒：整秒变化就刷新账户页数字；落盘仍 5 秒一次
                    if Int(s.totalListenSec) != Int(s.totalListenDisplay) {
                        s.totalListenDisplay = s.totalListenSec
                    }
                    if s.unsavedListenSec >= 5 {
                        s.unsavedListenSec = 0
                        UserDefaults.standard.set(s.totalListenSec, forKey: "totalListenSec")
                    }
                }
                s.lastTickAt = tickNow
                s.checkPlayerStopped(av)
                guard s.playing else { return }
                let t = av.currentTime().seconds
                // seek 在飞时 currentTime 可能已报目标值但音频还没到，
                // 高亮冻结在 seek 前位置，落稳回调再跳到真实时间；
                // 在飞太久（completion 丢了）过期限 5 秒后解冻防卡死
                if s.seekInFlight, Date() > s.pendingSeekDeadline.addingTimeInterval(5) {
                    s.seekInFlight = false
                }
                if t.isFinite, !s.seekInFlight {
                    // 歌词判定读真实秒数（20fps 刷新，当前句/句内染色不慢半拍）
                    s.clock.seconds = t
                    if s.duration > 0 { s.progress = min(1, t / s.duration) }
                }
                // 分段校准：播放跨过段界（间奏后偏移跳变）直接切新段
                // 提前量，不平滑（平滑会让新段开头几秒又偏回去）；新测出
                // 校准应用时才平滑逼近。seek 在飞时不切段，落稳后下一
                // tick 按真实位置切
                if !s.seekInFlight, t.isFinite {
                    let segIdx = s.calibSegmentIndex(atPlayhead: t)
                    s.lyricAdvanceTarget = s.calibAdvance(atPlayhead: t)
                    if segIdx != s.calibSegmentIndexAtPlayhead {
                        s.calibSegmentIndexAtPlayhead = segIdx
                        s.lyricAdvance = s.lyricAdvanceTarget
                        s.applyLyricCalibration()
                    }
                }
                // 校准偏移平滑逼近目标（0.5 秒/秒）：播放中测出/清掉偏移时
                // 歌词判定渐进移动，不跳行闪烁；到位后同步岛/小组件同口径
                if abs(s.lyricAdvance - s.lyricAdvanceTarget) > 0.001 {
                    let diff = s.lyricAdvanceTarget - s.lyricAdvance
                    s.lyricAdvance += min(0.025, max(-0.025, diff))
                    if abs(s.lyricAdvanceTarget - s.lyricAdvance) <= 0.001 {
                        s.lyricAdvance = s.lyricAdvanceTarget
                        s.applyLyricCalibration()
                    }
                }
                s.maybeAutoCalibrate()
                s.maybeAlignLyrics()
                s.maybeCorrectSeekWithCache()
                // 精确 seek 没落稳：不在飞、过 2 秒、期限内、位置离目标
                // 还远才补跳。在飞时补跳会取消在飞的 seek 从头缓冲，
                // 零容差 seek 本来就慢，旧逻辑每 2 秒重发一次等于永远
                // 落不稳（点歌词后对不上的主因）。落稳后 pendingSeek
                // 已清，不会把播过去的位置拽回来
                if let target = s.pendingSeek, s.hasCurrentPlayer, !s.seekInFlight,
                   av.currentItem?.status == .readyToPlay,
                   Date().timeIntervalSince(s.lastSeekAttemptAt) > 2 {
                    if Date() > s.pendingSeekDeadline {
                        s.pendingSeek = nil
                    } else if abs(t - target) > 0.75 {
                        s.preciseSeek(target)
                    }
                }
                // seek 在飞时 playhead 可能已报目标值：岛歌词和自动切歌
                // 都等落稳，不抢跑（落稳回调会 syncLiveActivity）
                if !s.seekInFlight, s.currentLyric != s.lastSentLyric { s.syncLiveActivity() }
                // 灵动岛心跳：30 秒同步一次刷新 staleDate（15 分钟）
                if !s.seekInFlight, Date().timeIntervalSince(s.lastActivityHeartbeatAt) >= 30 {
                    s.lastActivityHeartbeatAt = Date()
                    s.syncLiveActivity()
                }
                if !s.seekInFlight, let item = av.currentItem, item.duration.seconds.isFinite, item.duration.seconds > 0 {
                    // 过渡开着就提前过渡时长切下一首，两首重叠淡入淡出；
                    // 顺序播放最后一首不提前切，播完正常停
                    let hasNext = s.repeatMode == 1 || s.shuffle || s.repeatMode == 2 || s.index < s.queue.count - 1
                    let lead = (s.crossfadeSec > 0 && hasNext) ? Double(s.crossfadeSec) : 0.3
                    if t >= item.duration.seconds - lead { s.autoNext() }
                }
            }
        }
    }
    func refreshLyrics() {
        // 切歌：校准偏移直接切到这首已存的值（没存过为 0，播放中自动测）
        updateCalibTarget(snap: true, atPlayhead: 0)
        lastCalibCheckAt = .distantPast
        lyricFetchGeneration += 1
        let generation = lyricFetchGeneration
        lyricFetchTask?.cancel(); lyricFetchTask = nil
        guard let cur = song else { setLyricBase([]); lyricMsg = ""; return }
        // 负缓存分级：完整歌词缓存整场会话；残缺 10 分钟；空结果只 60 秒
        // （网络抖动/接口临时空返回不能把「暂无歌词」钉死一整场）
        if let cached = lyricCache[cur.id] {
            let age = Date().timeIntervalSince(lyricCacheAt[cur.id] ?? .distantPast)
            let ttl: Double = LyricsAPI.isComplete(cached, durationSec: cur.durationSec)
                ? .infinity : (cached.isEmpty ? 60 : 600)
            if age < ttl {
                setLyricBase(cached)
                lyricMsg = cached.isEmpty ? "暂无歌词" : ""
                syncLiveActivity()
                return
            }
        }
        let stale = lyricCache[cur.id] ?? []
        setLyricBase(stale); lyricMsg = stale.isEmpty ? "歌词加载中…" : ""
        let targetId = cur.id
        let fetchSources = sources
        lyricFetchTask = Task { [weak self] in
            let fetched = await LyricsAPI.fetch(cur, sources: fetchSources)
            guard let self = self, !Task.isCancelled,
                  self.lyricFetchGeneration == generation else { return }
            // 重抓只换更全的一份，不把已有的换成更差的
            let lines = LyricsAPI.completeness(fetched, durationSec: cur.durationSec)
                >= LyricsAPI.completeness(stale, durationSec: cur.durationSec) ? fetched : stale
            self.lyricCache[targetId] = lines
            self.lyricCacheAt[targetId] = Date()
            guard self.song?.id == targetId else { return }
            self.setLyricBase(lines)
            self.lyricMsg = lines.isEmpty ? "暂无歌词" : ""
            self.syncLiveActivity()
        }
    }
    private func setLyricBase(_ lines: [LyricLine]) {
        lyricBaseLines = lines
        lyricScale = 1
        lyricAlignSongId = ""
        lyricAlignCheckedDuration = 0
        lyricLines = lines
        maybeAlignLyrics()
    }
    // 歌词时长缩放已停用（见函数内说明）：估算时长做比例缩放会让误差
    // 随进度放大。保留入口只为把旧缩放状态复位。
    func maybeAlignLyrics() {
        // 0.3.6 起不再做时长比例缩放。缩放的前提是「音频是加速/慢放版」，
        // 但实际差几秒到十几秒几乎都是前奏/尾奏静音、淡出，或流式 VBR
        // 的 item duration 本身就是估算误差——拿估算时长去除标注时长，
        // 等于把估算误差做成整轴速度差，误差随进度成比例放大，正是
        // 「越到后面越对不上」。恒定偏移交给人声能量自动校准测，
        // 版本真不一致时宁可恒定差几秒，也不越唱越偏。
        if lyricScale != 1 {
            lyricScale = 1
            lyricLines = lyricBaseLines
            lastWidgetKey = ""
            syncLiveActivity()
        }
    }
    func refreshCoverColors() {
        coverThumb = nil
        if nowPlayingArtworkSongId != song?.id {
            nowPlayingArtwork = nil
            nowPlayingArtworkSongId = ""
        }
        guard let cur = song, let url = coverURL(cur.img) else { coverColors = []; coverFileId = ""; return }
        if let cached = colorCache[cur.id] { coverColors = cached }
        if let thumb = thumbCache[cur.id] { coverThumb = thumb }
        // 高清封面文件不是这首时也要下载重写，哪怕颜色/缩略图已有缓存
        if colorCache[cur.id] != nil, thumbCache[cur.id] != nil, coverFileId == cur.id { syncLiveActivity(); return }
        if colorCache[cur.id] == nil { coverColors = [] }
        let targetId = cur.id
        Task {
            var req = URLRequest(url: url)
            req.setValue(PlatformAPI.desktopUA, forHTTPHeaderField: "User-Agent")
            req.setValue("https://music.163.com/", forHTTPHeaderField: "Referer")
            guard let (data, _) = try? await URLSession.shared.data(for: req),
                  let image = UIImage(data: data) else { return }
            guard self.song?.id == targetId else { return }
            if let thumb = Player.makeThumb(image) {
                self.thumbCache[targetId] = thumb
                self.coverThumb = thumb
            }
            if Player.writeCoverFile(image, songId: targetId) { self.coverFileId = targetId }
            // 系统卡封面留高清版（原图可能很大，压到 600px 方图够用）
            self.nowPlayingArtwork = Player.makeArtwork(image)
            self.nowPlayingArtworkSongId = targetId
            let cols = Player.extractColors(image)
            if !cols.isEmpty {
                self.colorCache[targetId] = cols
                withAnimation(.easeInOut(duration: 2.5)) { self.coverColors = cols }
            }
            self.syncLiveActivity()
        }
    }
    // 灵动岛封面缩略图：ContentState 上限约 4KB，压到 2.8KB 内
    static func makeThumb(_ image: UIImage) -> Data? {
        for side in [64.0, 52.0, 44.0, 36.0] {
            let size = CGSize(width: side, height: side)
            let renderer = UIGraphicsImageRenderer(size: size)
            let small = renderer.image { ctx in
                // 纯黑底 + 整张封面完整 fit，不裁切、不叠压暗的填满图（那看起来像封面被遮挡）
                ctx.cgContext.setFillColor(UIColor.black.cgColor)
                ctx.cgContext.fill(CGRect(x: 0, y: 0, width: side, height: side))
                let fit = min(side / image.size.width, side / image.size.height)
                let w = image.size.width * fit, h = image.size.height * fit
                image.draw(in: CGRect(x: (side - w) / 2, y: (side - h) / 2, width: w, height: h))
            }
            for q in [0.6, 0.45, 0.32] {
                if let d = small.jpegData(compressionQuality: q), d.count <= 2800 { return d }
            }
        }
        return nil
    }
    // 自定义背景兜底小图：宽幅填满裁切（和整卡同比例），压到 2.8KB 内
    // 内嵌 ContentState；App Group 读不到时 widget 靠它铺背景（会糊，但能显示）
    static func makeBackgroundThumb(_ image: UIImage) -> Data? {
        for size in [CGSize(width: 160, height: 64), CGSize(width: 128, height: 52), CGSize(width: 96, height: 40)] {
            let small = UIGraphicsImageRenderer(size: size).image { _ in
                let fill = max(size.width / image.size.width, size.height / image.size.height)
                let w = image.size.width * fill, h = image.size.height * fill
                image.draw(in: CGRect(x: (size.width - w) / 2, y: (size.height - h) / 2, width: w, height: h))
            }
            for q in [0.6, 0.45, 0.32] {
                if let d = small.jpegData(compressionQuality: q), d.count <= 2800 { return d }
            }
        }
        return nil
    }
    // 系统卡封面：600px 方图填满裁切，内存里只留当前一首
    static func makeArtwork(_ image: UIImage) -> UIImage {
        let side = 600.0
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: side, height: side))
        return renderer.image { _ in
            let fill = max(side / image.size.width, side / image.size.height)
            let w = image.size.width * fill, h = image.size.height * fill
            image.draw(in: CGRect(x: (side - w) / 2, y: (side - h) / 2, width: w, height: h))
        }
    }
    // 锁屏大封面：ContentState 塞不下高清图，写 App Group 共享文件，
    // widget 按 coverId 对上才读。压到 480px JPEG，够锁屏大图不糊
    static func writeCoverFile(_ image: UIImage, songId: String) -> Bool {
        guard let dir = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "group.com.az.cmusic.player") else { return false }
        let side = 480.0
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: side, height: side))
        let square = renderer.image { _ in
            // 填满裁切成正方形（大封面 scaledToFill 显示，不留黑边）
            let fill = max(side / image.size.width, side / image.size.height)
            let w = image.size.width * fill, h = image.size.height * fill
            image.draw(in: CGRect(x: (side - w) / 2, y: (side - h) / 2, width: w, height: h))
        }
        guard let data = square.jpegData(compressionQuality: 0.82) else { return false }
        do {
            try data.write(to: dir.appendingPathComponent("cover.jpg"), options: .atomic)
            UserDefaults(suiteName: "group.com.az.cmusic.player")?.set(songId, forKey: "coverSongId")
            return true
        } catch { return false }
    }
    static func extractColors(_ image: UIImage) -> [String] {
        guard let cg = image.cgImage else { return [] }
        let side = 24
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        guard let ctx = CGContext(data: &pixels, width: side, height: side, bitsPerComponent: 8,
                                  bytesPerRow: side * 4, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return [] }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: side, height: side))
        var buckets: [Int: (count: Int, r: Int, g: Int, b: Int)] = [:]
        for i in 0..<(side * side) {
            let r = Int(pixels[i * 4]), g = Int(pixels[i * 4 + 1]), b = Int(pixels[i * 4 + 2])
            let key = ((r >> 5) << 6) | ((g >> 5) << 3) | (b >> 5)
            var cur = buckets[key] ?? (0, 0, 0, 0)
            cur.count += 1; cur.r += r; cur.g += g; cur.b += b
            buckets[key] = cur
        }
        let sorted = buckets.values.sorted { $0.count > $1.count }
        var picked: [(Int, Int, Int)] = []
        for bucket in sorted {
            let r = bucket.r / bucket.count, g = bucket.g / bucket.count, b = bucket.b / bucket.count
            let mx = max(r, g, b), mn = min(r, g, b)
            if mx < 40 || mn > 225 { continue }
            if mx - mn < 28, !picked.isEmpty { continue }
            if picked.contains(where: { abs($0.0 - r) + abs($0.1 - g) + abs($0.2 - b) < 90 }) { continue }
            let boost = mx > 0 && mx < 190 ? min(1.7, 200.0 / Double(mx)) : 1.0
            picked.append((min(255, Int(Double(r) * boost)), min(255, Int(Double(g) * boost)), min(255, Int(Double(b) * boost))))
            if picked.count >= 4 { break }
        }
        return picked.map { String(format: "%02X%02X%02X", $0.0, $0.1, $0.2) }
    }
    // lyricOverride：歌词句首前一小会儿预发下一句，抵消系统更新灵动岛的延迟，
    // 让岛上换句尽量和唱到那句同时（App 内歌词不受影响，仍按真实时间）
    func syncLiveActivity(lyricOverride: String? = nil, scheduleAfter: Double = 0) {
        writeWidgetSnapshot()
        guard let cur = song else { endLiveActivity(); updateNowPlaying(); return }
        // 只选系统卡时不建蓝色 Live Activity：切歌/暂停/seek/封面等
        // 所有同步入口统一改走系统元数据刷新，桌面歌词小组件不受影响
        guard lockScreenDisplayMode.showsLiveActivity else { updateNowPlaying(); return }
        // 都显示时先刷系统卡：实时活动被系统关掉也不能连累系统卡不更新；
        // 只选蓝色时 updateNowPlaying 内部清元数据，不会误发
        updateNowPlaying()
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        lastActivityHeartbeatAt = Date()
        let now = playhead
        let liveProgress = duration > 0 ? min(1, max(0, now / duration)) : progress
        var end: Date? = nil
        if playing, duration > 0 {
            let remain = max(0, duration - now)
            if remain > 0 { end = Date().addingTimeInterval(remain) }
        }
        // staleDate 不能是 nil。播放中原来 75 秒：锁屏/后台时主线程
        // 定时器被系统挂起、逐句歌词更新又吃掉系统更新预算，心跳
        // 刷新送不到，75 秒一过岛和锁屏就变空白空壳。改 15 分钟，
        // 心跳/切歌/回前台都会续期；被杀残留靠启动清活动兜底
        let stale = Date().addingTimeInterval(900)
        // 悬浮歌词关掉时灵动岛/锁屏不发歌词（只留歌名歌手和控制按钮）；
        // lastSentLyric 仍记真实当前句，免得定时器每换一句就白同步一次
        let rawLyric = lyricOverride ?? currentLyric
        lastSentLyric = rawLyric
        let lyric = floatingLyrics ? rawLyric : ""
        let state = CMusicActivityAttributes.ContentState(title: cur.title, artist: cur.artist, album: cur.album, colors: coverColors.isEmpty ? cur.colors : coverColors, playing: playing, progress: liveProgress, endDate: end, lyric: lyric, coverData: customCoverVersion.isEmpty ? coverThumb : customCoverThumb, coverId: coverFileId == cur.id ? cur.id : "", customCoverId: customCoverVersion, coverScale: customCoverScale, coverOffsetX: customCoverOffsetX, coverOffsetY: customCoverOffsetY)
        scheduleLyricSync(after: scheduleAfter)
        // 只领养本进程的活动：启动时上一进程的残留正在结束，不许领养；
        // 多余的活动（残留/重复请求）全部结束，只留一个
        let acts = Activity<CMusicActivityAttributes>.activities
        // 手里活动已被系统/用户结束时别一直更新死活动，重新领养/请求
        if let curAct = liveActivity, !acts.contains(where: { $0.id == curAct.id }) {
            liveActivity = nil
        }
        if liveActivity == nil {
            liveActivity = acts.first { !leftoverActivityIds.contains($0.id) }
        }
        for act in acts where act.id != liveActivity?.id && !endingActivityIds.contains(act.id) {
            endingActivityIds.insert(act.id)
            let empty = CMusicActivityAttributes.ContentState(title: "", artist: "", album: "", colors: [], playing: false, progress: 0, endDate: nil, lyric: "", coverData: nil)
            Task { await act.end(ActivityContent(state: empty, staleDate: nil), dismissalPolicy: .immediate) }
        }
        guard let act = liveActivity else {
            liveActivity = try? Activity.request(attributes: CMusicActivityAttributes(), content: ActivityContent(state: state, staleDate: stale, relevanceScore: 100), pushType: nil)
            return
        }
        // 切歌/暂停/歌词变化都同步走到这里立即推送；更新串行合并，
        // 只发最新状态，旧状态不许后到覆盖新歌（那是灵动岛延迟/串歌的来源之一）
        pendingActivityState = (state: state, stale: stale)
        // 播放/暂停切换不能被逐句歌词更新挤掉：状态变了就 0.8 秒后补发
        // 一次确认（仍是同一状态才发），防系统限流/合并时岛上图标不切换
        if lastSentPlaying != playing {
            lastSentPlaying = playing
            playingConfirmTask?.cancel()
            let confirmPlaying = playing
            let confirmSongId = cur.id
            playingConfirmTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 800_000_000)
                guard !Task.isCancelled, let self = self,
                      self.playing == confirmPlaying, self.song?.id == confirmSongId else { return }
                self.syncLiveActivity()
            }
        }
        guard activityUpdateTask == nil else { return }
        activityUpdateTask = Task { [weak self] in
            while let self = self, let latest = self.pendingActivityState {
                self.pendingActivityState = nil
                await act.update(ActivityContent(state: latest.state, staleDate: latest.stale, relevanceScore: 100))
            }
            self?.activityUpdateTask = nil
        }
    }
    // 歌词逐句实时同步：不等 0.1 秒定时器轮询，按下一句句首精确调度，
    // 提前 0.12 秒把下一句预发给灵动岛，抵消系统更新延迟（系统限流范围内做到最快）。
    // after 是已预发的那句时间，调度时跳过它，避免重复发同一句
    private func scheduleLyricSync(after: Double = 0) {
        lyricTask?.cancel(); lyricTask = nil
        guard floatingLyrics, playing, duration > 0, !lyricLines.isEmpty else { return }
        let now = playhead
        guard now.isFinite else { return }
        // 下一句按它所属段的提前量换算成音频时刻（分段后每句减自己
        // 那段的）；after 是已预发那句的音频时刻，跳过它防重复发
        var next: LyricLine? = nil
        var nextAudio: Double = 0
        for line in lyricLines {
            let audio = line.time - calibAdvance(atLyricTime: line.time)
            if audio > max(now, after) + 0.03 { next = line; nextAudio = audio; break }
        }
        guard let nextLine = next else { return }
        let lead = 0.12
        let delay = max(0.01, nextAudio - lead - now)
        let targetId = song?.id
        lyricTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard !Task.isCancelled, let self = self, self.playing, self.song?.id == targetId else { return }
            // 缓冲卡住没真出声时不预发（会抢跑），按真实时间重排
            if let av = self.av, av.rate == 0 {
                self.syncLiveActivity()
                return
            }
            self.syncLiveActivity(lyricOverride: nextLine.text, scheduleAfter: nextAudio)
        }
    }
    func endLiveActivity() {
        lastWidgetKey = ""
        writeWidgetSnapshot(force: true)
        pendingActivityState = nil; activityUpdateTask?.cancel(); activityUpdateTask = nil
        lyricTask?.cancel(); lyricTask = nil
        liveActivity = nil
        // 结束全部活动，不只第一个：残留/重复的活动留一个，划掉后台
        // 后岛上就还有旧歌信息
        let acts = Activity<CMusicActivityAttributes>.activities
        guard !acts.isEmpty else { return }
        for act in acts { endingActivityIds.insert(act.id) }
        let state = CMusicActivityAttributes.ContentState(title: "", artist: "", album: "", colors: [], playing: false, progress: 0, endDate: nil, lyric: "", coverData: nil)
        Task {
            for act in acts {
                await act.end(ActivityContent(state: state, staleDate: nil), dismissalPolicy: .immediate)
            }
        }
    }
    func toggleFav(_ s: Song) {
        if favorites.contains(s.id) {
            favorites.remove(s.id); favSongs.removeAll { $0.id == s.id }
        } else {
            favorites.insert(s.id)
            var fav = s
            fav.addedAt = Date().timeIntervalSince1970
            favSongs.append(fav)
        }
        UserDefaults.standard.set(Array(favorites), forKey: "favs")
        if let d = try? JSONEncoder().encode(favSongs) { UserDefaults.standard.set(d, forKey: "favSongs") }
    }
}

struct SpringButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed ? 0.88 : 1)
            .animation(.spring(response:0.3,dampingFraction:0.45),value:configuration.isPressed)
            .onChange(of: configuration.isPressed) { _, pressed in
                if pressed { Haptics.tap() }
            }
    }
}


// MARK: - Moments 微交互（原生 SwiftUI 实现，不引外部库）
// 对应 UI Moments 36 个按键动画里 C Music 现有控件能用上的：
// Play/Pause 形变、Like/Favorite 爱心弹跳 + 粒子扩散、Switch 开关、
// Segmented 分段滑动、Slider 滑杆、Search 搜索、Refresh 刷新旋转、
// 上下曲滑动、循环/随机形变、图标弹跳/旋转等。没有对应控件的
// （Bookmark 书签、Notify 通知铃、Stepper 步进器）不硬造新功能。
// 触感沿用 Haptics，布局尺寸与原控件保持一致，只加动画。

// 通用按压：按下缩小 + 轻微变淡，松手弹簧回弹（Moments 的 press 效果）
struct MomentsPressStyle: ButtonStyle {
    var scale: CGFloat = 0.94
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .opacity(configuration.isPressed ? 0.82 : 1)
            .animation(.spring(response: 0.28, dampingFraction: 0.5), value: configuration.isPressed)
    }
}

// 点赞粒子爆发：8 颗小点向外散开 + 一圈扩散环，0.55 秒淡出
struct MomentsBurst: View {
    var color: Color = .pink
    @State private var go = false
    var body: some View {
        ZStack {
            Circle()
                .stroke(color.opacity(go ? 0 : 0.55), lineWidth: 2)
                .frame(width: go ? 54 : 14, height: go ? 54 : 14)
            ForEach(0..<8, id: \.self) { i in
                let angle = Double(i) * Double.pi / 4
                Circle()
                    .fill(i % 2 == 0 ? color : Color.orange.opacity(0.85))
                    .frame(width: i % 2 == 0 ? 5 : 3.5, height: i % 2 == 0 ? 5 : 3.5)
                    .offset(x: go ? CGFloat(cos(angle)) * 26 : 0,
                            y: go ? CGFloat(sin(angle)) * 26 : 0)
                    .opacity(go ? 0 : 1)
                    .scaleEffect(go ? 0.4 : 1)
            }
        }
        .allowsHitTesting(false)
        .onAppear { withAnimation(.easeOut(duration: 0.55)) { go = true } }
    }
}

// 扩散环（搜索展开 / 播放开始 / 头像点按的 pulse 效果）
struct MomentsRing: View {
    var color: Color = .white
    var diameter: CGFloat = 40
    @State private var go = false
    var body: some View {
        Circle()
            .stroke(color.opacity(go ? 0 : 0.6), lineWidth: 2)
            .frame(width: go ? diameter * 1.55 : diameter * 0.92,
                   height: go ? diameter * 1.55 : diameter * 0.92)
            .allowsHitTesting(false)
            .onAppear { withAnimation(.easeOut(duration: 0.5)) { go = true } }
    }
}

// Like / Favorite 爱心：收藏时形变 + 弹跳 + 粉色 + 粒子爆发，取消时缩回
struct MomentsHeartIcon: View {
    var active: Bool
    var size: CGFloat = 17
    var inactiveColor: Color = .primary
    @State private var burst = 0
    var body: some View {
        Image(systemName: active ? "heart.fill" : "heart")
            .font(.system(size: size))
            .foregroundStyle(active ? Color.pink : inactiveColor)
            .contentTransition(.symbolEffect(.replace))
            .symbolEffect(.bounce, value: active)
            .scaleEffect(active ? 1.08 : 1)
            .animation(.spring(response: 0.32, dampingFraction: 0.42), value: active)
            .overlay { if burst > 0 { MomentsBurst().id(burst) } }
            .onChange(of: active) { _, now in
                guard now else { return }
                burst += 1
                let mine = burst
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) {
                    if burst == mine { burst = 0 }
                }
            }
    }
}

// Play / Pause 形变：图标替换过渡 + 弹跳，开始播放时扩散一圈
struct MomentsPlayPauseIcon: View {
    var playing: Bool
    var size: CGFloat
    var color: Color = .white
    @State private var pulse = 0
    var body: some View {
        Image(systemName: playing ? "pause.circle.fill" : "play.circle.fill")
            .font(.system(size: size))
            .foregroundStyle(color)
            .contentTransition(.symbolEffect(.replace))
            .symbolEffect(.bounce, value: playing)
            .scaleEffect(playing ? 1 : 0.96)
            .animation(.spring(response: 0.34, dampingFraction: 0.5), value: playing)
            .overlay {
                if pulse > 0 {
                    MomentsRing(color: color, diameter: size).id(pulse)
                }
            }
            .onChange(of: playing) { _, now in
                guard now else { return }
                pulse += 1
                let mine = pulse
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                    if pulse == mine { pulse = 0 }
                }
            }
    }
}

// 上一首 / 下一首：图标朝切歌方向滑出再弹簧滑回 + 弹跳
struct MomentsSkipButton: View {
    var forward: Bool
    var action: () -> Void
    @State private var taps = 0
    @State private var shift: CGFloat = 0
    var body: some View {
        Button {
            taps += 1
            withAnimation(.spring(response: 0.22, dampingFraction: 0.5)) {
                shift = forward ? 7 : -7
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.45)) { shift = 0 }
            }
            action()
        } label: {
            Image(systemName: forward ? "forward.fill" : "backward.fill")
                .font(.system(size: 26))
                .foregroundStyle(.white)
                .offset(x: shift)
                .symbolEffect(.bounce, value: taps)
                .frame(width: 44, height: 44)
        }
        .buttonStyle(SpringButton())
    }
}

enum MomentsIconEffect { case bounce, spin, pulse }

// 圆形图标按钮（搜索 / 曲库 / 设置 / 待放）：点按弹跳，齿轮和唱片旋转，
// 搜索扩散一圈（搜索展开的 pulse），尺寸与原按钮一致
struct MomentsIconButton: View {
    var name: String
    var effect: MomentsIconEffect = .bounce
    var circled: Bool = true
    var action: () -> Void
    @State private var taps = 0
    @State private var angle: Double = 0
    var body: some View {
        Button {
            taps += 1
            if effect == .spin {
                withAnimation(.spring(response: 0.6, dampingFraction: 0.6)) { angle += 360 }
            }
            action()
        } label: {
            Image(systemName: name)
                .font(.system(size: 17))
                .foregroundStyle(.white)
                .rotationEffect(.degrees(angle))
                .symbolEffect(.bounce, value: taps)
                .frame(width: circled ? 40 : 36, height: circled ? 40 : 36)
                .background(.white.opacity(circled ? 0.16 : 0), in: Circle())
                .overlay {
                    if effect == .pulse, taps > 0 {
                        MomentsRing(color: .white, diameter: 40).id(taps)
                    }
                }
        }
        .buttonStyle(SpringButton())
    }
}

// 头像按钮：点按弹跳 + 扩散环
struct MomentsAvatarButton: View {
    var avatarURL: String
    var action: () -> Void
    @State private var taps = 0
    var body: some View {
        Button {
            taps += 1
            action()
        } label: {
            Group {
                if let url = coverURL(avatarURL) {
                    AsyncImage(url: url) { phase in
                        if let image = phase.image { image.resizable().scaledToFill() }
                        else { Image(systemName: "person").font(.system(size: 17)).foregroundStyle(.white) }
                    }
                    .frame(width: 40, height: 40)
                    .clipShape(Circle())
                    .overlay(Circle().stroke(.white.opacity(0.5), lineWidth: 1))
                } else {
                    Image(systemName: "person")
                        .font(.system(size: 17))
                        .foregroundStyle(.white)
                        .symbolEffect(.bounce, value: taps)
                        .frame(width: 40, height: 40)
                        .background(.white.opacity(0.16), in: Circle())
                }
            }
            .overlay {
                if taps > 0 { MomentsRing(color: .white, diameter: 40).id(taps) }
            }
        }
        .buttonStyle(SpringButton())
    }
}

// Refresh 刷新旋转：加载中持续转，停下时减速落回正位；
// trigger 变化时转一整圈（没有加载状态的刷新按钮用）
struct MomentsRefreshIcon: View {
    var spinning: Bool = false
    var trigger: Int = 0
    var size: CGFloat = 15
    @State private var angle: Double = 0
    var body: some View {
        Image(systemName: "arrow.clockwise")
            .font(.system(size: size, weight: .semibold))
            .rotationEffect(.degrees(angle))
            .onAppear { if spinning { startSpin() } }
            .onChange(of: spinning) { _, now in
                if now { startSpin() } else { stopSpin() }
            }
            .onChange(of: trigger) { _, _ in
                withAnimation(.spring(response: 0.55, dampingFraction: 0.65)) { angle += 360 }
            }
    }
    private func startSpin() {
        withAnimation(.linear(duration: 0.9).repeatForever(autoreverses: false)) { angle += 360 }
    }
    private func stopSpin() {
        withAnimation(.easeOut(duration: 0.4)) {
            angle = (angle / 360).rounded(.up) * 360
        }
    }
}

// Switch 开关：滑块弹簧滑动带过冲、轨道变色、滑块里对勾/叉形变，
// 可点按也可拖动滑块，尺寸与系统开关一致（51x31）
struct MomentsSwitch: View {
    @Binding var isOn: Bool
    var label: String = ""
    @State private var dragX: CGFloat? = nil
    private var knobOffset: CGFloat { dragX ?? (isOn ? 10 : -10) }
    var body: some View {
        ZStack {
            Capsule()
                .fill(isOn ? Color.green : Color.gray.opacity(0.35))
                .frame(width: 51, height: 31)
            Circle()
                .fill(.white)
                .shadow(color: .black.opacity(0.22), radius: 2.5, y: 1)
                .frame(width: 27, height: 27)
                .overlay {
                    Image(systemName: isOn ? "checkmark" : "xmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(isOn ? Color.green : Color.gray)
                        .contentTransition(.symbolEffect(.replace))
                        .symbolEffect(.bounce, value: isOn)
                }
                .scaleEffect(dragX != nil ? 1.1 : 1)
                .offset(x: knobOffset)
        }
        .frame(width: 51, height: 31)
        .contentShape(Capsule())
        .animation(.spring(response: 0.35, dampingFraction: 0.5), value: knobOffset)
        .animation(.easeInOut(duration: 0.22), value: isOn)
        .highPriorityGesture(DragGesture(minimumDistance: 0)
            .onChanged { v in
                if abs(v.translation.width) > 4 {
                    dragX = min(10, max(-10, (isOn ? 10 : -10) + v.translation.width))
                }
            }
            .onEnded { v in
                let wasDrag = abs(v.translation.width) > 4
                let target = wasDrag ? knobOffset > 0 : !isOn
                dragX = nil
                if target != isOn {
                    Haptics.tap()
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.5)) { isOn = target }
                }
            })
        .accessibilityRepresentation {
            Toggle(label.isEmpty ? "开关" : label, isOn: $isOn).labelsHidden()
        }
    }
}

// 带标题的开关行（替换 Form 里的 Toggle，行高与原来一致）
struct MomentsToggleRow: View {
    var title: String
    @Binding var isOn: Bool
    var body: some View {
        HStack {
            Text(title)
            Spacer()
            MomentsSwitch(isOn: $isOn, label: title)
        }
    }
}

struct MomentsSegmentOption<Value: Hashable>: Identifiable {
    var value: Value
    var title: String
    var id: Value { value }
}

// Segmented 分段滑动：选中胶囊用 matchedGeometry 在分段间弹簧滑动，
// 文字粗细/颜色跟着过渡，尺寸与系统分段控件一致
struct MomentsSegmented<Value: Hashable>: View {
    var options: [MomentsSegmentOption<Value>]
    @Binding var selection: Value
    var dark: Bool = false
    @Namespace private var ns
    var body: some View {
        HStack(spacing: 2) {
            ForEach(options) { opt in
                let on = selection == opt.value
                Button {
                    if selection != opt.value {
                        Haptics.tap()
                        withAnimation(.spring(response: 0.38, dampingFraction: 0.72)) {
                            selection = opt.value
                        }
                    }
                } label: {
                    Text(opt.title)
                        .font(.system(size: 13, weight: on ? .semibold : .regular))
                        .foregroundStyle(textColor(on: on))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .background {
                            if on {
                                RoundedRectangle(cornerRadius: 7)
                                    .fill(pillColor)
                                    .shadow(color: .black.opacity(0.14), radius: 3, y: 1)
                                    .matchedGeometryEffect(id: "pill", in: ns)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(MomentsPressStyle(scale: 0.96))
            }
        }
        .padding(2)
        .background(trackColor, in: RoundedRectangle(cornerRadius: 9))
        .animation(.spring(response: 0.38, dampingFraction: 0.72), value: selection)
    }
    private var trackColor: Color {
        dark ? Color.white.opacity(0.12) : Color.primary.opacity(0.08)
    }
    private var pillColor: Color {
        dark ? Color.white.opacity(0.92) : Color.white
    }
    private func textColor(on: Bool) -> Color {
        if dark { return on ? .black : .gray }
        return on ? .primary : .secondary
    }
}

// Slider 滑杆：拖动时滑块放大、轨道变粗、上方冒出数值气泡，
// 每跨过 10% 一格轻震一下（步进刻度感），松手弹簧落回
struct MomentsSlider: View {
    @Binding var value: Double
    var range: ClosedRange<Double>
    var format: (Double) -> String
    @State private var dragging = false
    @State private var lastTick = -1
    private var frac: Double {
        let span = max(0.0001, range.upperBound - range.lowerBound)
        return min(1, max(0, (value - range.lowerBound) / span))
    }
    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let x = 14 + CGFloat(frac) * max(0, w - 28)
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.gray.opacity(0.3))
                    .frame(width: w, height: dragging ? 7 : 5)
                    .position(x: w / 2, y: 34)
                Capsule()
                    .fill(Color.accentColor)
                    .frame(width: x, height: dragging ? 7 : 5)
                    .position(x: x / 2, y: 34)
                Circle()
                    .fill(.white)
                    .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
                    .overlay(Circle().stroke(Color.black.opacity(0.06)))
                    .frame(width: 28, height: 28)
                    .scaleEffect(dragging ? 1.28 : 1)
                    .position(x: x, y: 34)
                if dragging {
                    Text(format(value))
                        .font(.caption2.bold())
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.black.opacity(0.78), in: Capsule())
                        .position(x: min(max(30, x), max(30, w - 30)), y: 11)
                        .transition(.scale(scale: 0.7).combined(with: .opacity))
                }
            }
            .frame(width: w, height: geo.size.height)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { v in
                    if !dragging {
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.55)) { dragging = true }
                        lastTick = Int(frac * 10)
                        Haptics.tap()
                    }
                    let nf = min(1, max(0, Double((v.location.x - 14) / max(1, w - 28))))
                    value = range.lowerBound + nf * (range.upperBound - range.lowerBound)
                    let tick = Int(nf * 10)
                    if tick != lastTick {
                        lastTick = tick
                        Haptics.tap()
                    }
                }
                .onEnded { _ in
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) { dragging = false }
                    lastTick = -1
                    Haptics.tap()
                })
            .animation(.spring(response: 0.3, dampingFraction: 0.6), value: dragging)
        }
        .frame(height: 50)
        .accessibilityRepresentation { Slider(value: $value, in: range) }
    }
}

// 曲库入口卡片（我的歌单 / 我的收藏）：按压回弹 + 图标弹跳
struct MomentsCardButton: View {
    var title: String
    var icon: String
    var iconColor: Color = .primary
    var action: () -> Void
    @State private var taps = 0
    var body: some View {
        Button {
            taps += 1
            Haptics.tap()
            action()
        } label: {
            HStack {
                Image(systemName: icon)
                    .foregroundStyle(iconColor)
                    .symbolEffect(.bounce, value: taps)
                Text(title).bold()
            }
            .frame(maxWidth: .infinity)
            .padding()
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18))
        }
        .buttonStyle(MomentsPressStyle(scale: 0.96))
    }
}

// 列表项错峰入场（热搜词条）：依次上浮淡入
struct MomentsChipAppear<Content: View>: View {
    var index: Int
    @ViewBuilder var content: () -> Content
    @State private var shown = false
    var body: some View {
        content()
            .opacity(shown ? 1 : 0)
            .offset(y: shown ? 0 : 12)
            .onAppear {
                withAnimation(.spring(response: 0.45, dampingFraction: 0.7)
                    .delay(Double(min(index, 14)) * 0.035)) { shown = true }
            }
    }
}


struct MeshBG: View {
    var colors:[String]
    @State private var phase=false
    var body: some View {
        ZStack{
            hex(colors.first ?? "312E81").ignoresSafeArea()
            ForEach(Array(colors.enumerated()),id:\.offset){ i,c in
                Circle().fill(hex(c)).frame(width:340,height:340).blur(radius:90).opacity(0.75)
                    .offset(x: phase ? CGFloat(i*90-90) : CGFloat(90-i*90), y: phase ? CGFloat(i*70-120) : CGFloat(120-i*70))
            }
        }.ignoresSafeArea()
        .animation(.easeInOut(duration:6).repeatForever(autoreverses:true),value:phase)
        .onAppear{phase=true}
        .animation(.easeInOut(duration:2.5),value:colors)
    }
}

// 播放页专辑封面大图：圆角方形展示封面本身（不再是黑胶唱片，不旋转）；
// 无封面/加载中/加载失败用歌曲色渐变 + 音符占位；播放时放大、暂停时略缩小
struct AlbumCoverView: View {
    var song: Song; var playing: Bool; var colors: [String] = []
    var coverColors: [String] { colors.isEmpty ? song.colors : colors }
    var d: CGFloat { min(UIScreen.main.bounds.width * 0.68, 272) }
    var radius: CGFloat { d * 0.09 }
    var body: some View {
        ZStack {
            // 占位底：歌曲色渐变 + 音符（无封面时就是最终样子）
            RoundedRectangle(cornerRadius: radius)
                .fill(LinearGradient(colors: coverColors.map(hex), startPoint: .topLeading, endPoint: .bottomTrailing))
            Image(systemName: "music.note")
                .font(.system(size: d * 0.30, weight: .semibold))
                .foregroundStyle(.white.opacity(0.85))
            if let url = coverURL(song.img) {
                AsyncImage(url: url) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill()
                            .transition(.opacity)
                    } else {
                        Color.clear
                    }
                }
                .animation(.easeInOut(duration: 0.35), value: song.img)
            }
        }
        .frame(width: d, height: d)
        .clipShape(RoundedRectangle(cornerRadius: radius))
        .overlay(RoundedRectangle(cornerRadius: radius)
            .stroke(Color.white.opacity(0.18), lineWidth: 1))
        .shadow(color: hex(coverColors.first ?? "7C3AED").opacity(0.55), radius: playing ? 34 : 14, y: 16)
        .shadow(color: .black.opacity(0.45), radius: 10, y: 6)
        .scaleEffect(playing ? 1 : 0.94)
        .animation(.spring(response: 0.55, dampingFraction: 0.7), value: playing)
        .accessibilityLabel(song.album.isEmpty ? "专辑封面" : "专辑封面 \(song.album)")
    }
}


// 波浪形进度条：每首歌按歌 id 生成固定波形（同首歌每次一样），已播部分白色高亮、
// 未播半透明；播放时条高随实时音频电平（EQ tap 算的 RMS）起伏，暂停落回
// 固定波形停住；点按或拖动跳转，拖动时先预览位置、松手才真正 seek
struct WaveProgress: View {
    var progress: Double
    var seedText: String
    var playing: Bool
    var onScrub: (Double, Bool) -> Void
    @State private var dragging = false
    @State private var lastTick = -1
    private var heights: [CGFloat] {
        var seed: UInt64 = 1469598103934665603
        for b in seedText.utf8 {
            seed ^= UInt64(b)
            seed &*= 1099511628211
        }
        var raw: [CGFloat] = []
        for i in 0..<56 {
            var h = seed ^ (UInt64(i + 1) &* 0x9E3779B97F4A7C15)
            h ^= h >> 33
            h &*= 0xFF51AFD7ED558CCD
            h ^= h >> 33
            raw.append(CGFloat(h % 1000) / 1000)
        }
        // 相邻平滑，波形看起来连贯不毛躁
        return raw.enumerated().map { i, v in
            let prev = i > 0 ? raw[i - 1] : v
            let next = i < raw.count - 1 ? raw[i + 1] : v
            let avg = (prev + v * 2 + next) / 4
            return 6 + avg * 26
        }
    }
    var body: some View {
        // 播放时 30fps 刷新这一小块读电平驱动起伏；暂停时 TimelineView 停表，
        // 条高靠 animation 落回固定波形，不再动
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !playing)) { context in
        GeometryReader { geo in
            let w = geo.size.width
            let bars = heights
            let spacing: CGFloat = 3
            let barW = max(2, (w - spacing * CGFloat(bars.count - 1)) / CGFloat(bars.count))
            // 电平新鲜（0.6 秒内 tap 有写入）就用真实电平；tap 被系统旁路
            // （HLS/AirPlay 等）电平停更时给一个小幅呼吸量，波浪不至于僵死，
            // 但那不是真实节奏。暂停振幅为 0，落回固定波形。
            let fresh = ProcessInfo.processInfo.systemUptime - EQShared.levelStamp < 0.6
            let amp: CGFloat = playing ? (fresh ? CGFloat(EQShared.level) : 0.25) : 0
            let phase = context.date.timeIntervalSinceReferenceDate * 7
            HStack(alignment: .center, spacing: spacing) {
                ForEach(Array(bars.enumerated()), id: \.offset) { i, h in
                    let frac = Double(i) / Double(max(1, bars.count - 1))
                    // 整体随电平涨落 + 每根条错相位起伏，像波浪沿进度条跑；
                    // amp 为 0（暂停）时正好等于固定波形原高
                    let wave = 1 + amp * (0.35 + 0.55 * CGFloat(sin(phase + Double(i) * 0.6)))
                    let live = min(36, max(3, h * wave))
                    Capsule()
                        .fill(Color.white.opacity(frac <= progress ? 0.95 : 0.28))
                        .frame(width: barW, height: dragging && abs(frac - progress) < 0.02 ? live + 6 : live)
                }
            }
            .animation(.easeOut(duration: 0.35), value: playing)
            .animation(.spring(response: 0.3, dampingFraction: 0.55), value: dragging)
            .frame(width: w, height: geo.size.height, alignment: .center)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { v in
                    dragging = true
                    let frac = min(1, max(0, Double(v.location.x / max(1, w))))
                    let tick = Int(frac * 20)
                    if tick != lastTick {
                        if lastTick >= 0 { Haptics.tap() }
                        lastTick = tick
                    }
                    onScrub(frac, false)
                }
                .onEnded { v in
                    dragging = false
                    lastTick = -1
                    Haptics.tap()
                    onScrub(min(1, max(0, Double(v.location.x / max(1, w)))), true)
                })
        }
        }
        .frame(height: 38)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("播放进度")
        .accessibilityValue("\(Int(progress * 100))%")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: onScrub(min(1, progress + 0.05), true)
            case .decrement: onScrub(max(0, progress - 0.05), true)
            @unknown default: break
            }
        }
    }
}

// 自定义背景（图片/视频）：铺满全屏 + 暗色渐变罩，保证白字歌词看得清；
// 图片只在换背景时读一次盘，不跟着播放进度反复读
struct CustomBackgroundView: View {
    @ObservedObject var p: Player
    @State private var image: UIImage?
    var body: some View {
        // 必须用 GeometryReader 把背景钉死在屏幕尺寸：图片 scaledToFill 不给
        // frame 时会按原图比例把 ZStack 撑超屏幕，主页控件全被推到屏外
        // （右上角按钮/歌词/循环随机/爱心待放不见、进度条贴边溢出就是这么来的）。
        // 背景只铺底，尺寸不参与主页布局。
        GeometryReader { geo in
            ZStack {
                Color.black
                // 调节：缩放/位置/模糊/亮度（设置里滑杆改，这里实时跟）。
                // 模糊会让边缘透出黑底，按模糊量自动多放大一点补偿。
                Group {
                    if p.bgMode == "video", let url = p.bgURL {
                        VideoBGView(url: url)
                    } else if let image = image {
                        Image(uiImage: image).resizable().scaledToFill()
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height)
                .scaleEffect(p.bgScale * (1 + p.bgBlur / 160))
                .offset(x: p.bgOffsetX, y: p.bgOffsetY)
                .blur(radius: p.bgBlur)
                .brightness(p.bgBrightness)
                LinearGradient(colors: [.black.opacity(0.30), .black.opacity(0.18), .black.opacity(0.42)],
                               startPoint: .top, endPoint: .bottom)
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
        }
        .ignoresSafeArea()
        .task(id: p.bgFileName) {
            if p.bgMode == "image", let url = p.bgURL {
                image = UIImage(contentsOfFile: url.path)
            } else {
                image = nil
            }
        }
    }
}

final class VideoBGUIView: UIView {
    var playerLayer: AVPlayerLayer? {
        didSet {
            oldValue?.removeFromSuperlayer()
            if let playerLayer = playerLayer {
                layer.addSublayer(playerLayer)
                playerLayer.frame = bounds
            }
        }
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        playerLayer?.frame = bounds
    }
}

// 视频背景：静音循环播放，不抢音频（isMuted + 音量 0）；进后台暂停、回前台继续
struct VideoBGView: UIViewRepresentable {
    var url: URL
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeUIView(context: Context) -> VideoBGUIView {
        let view = VideoBGUIView()
        view.backgroundColor = .black
        context.coordinator.attach(to: view, url: url)
        return view
    }
    func updateUIView(_ uiView: VideoBGUIView, context: Context) {
        context.coordinator.update(url: url)
    }
    static func dismantleUIView(_ uiView: VideoBGUIView, coordinator: Coordinator) {
        coordinator.stop()
    }
    final class Coordinator {
        private var player: AVPlayer?
        private var currentURL: URL?
        private var observers: [NSObjectProtocol] = []
        func attach(to view: VideoBGUIView, url: URL) {
            currentURL = url
            let item = AVPlayerItem(url: url)
            let pl = AVPlayer(playerItem: item)
            pl.isMuted = true
            pl.volume = 0
            pl.actionAtItemEnd = .none
            pl.preventsDisplaySleepDuringVideoPlayback = false
            player = pl
            let layer = AVPlayerLayer(player: pl)
            layer.videoGravity = .resizeAspectFill
            view.playerLayer = layer
            observe(item: item)
            pl.play()
        }
        func update(url: URL) {
            if url != currentURL {
                currentURL = url
                removeObservers()
                let item = AVPlayerItem(url: url)
                player?.replaceCurrentItem(with: item)
                observe(item: item)
            }
            if player?.rate == 0 { player?.play() }
        }
        private func observe(item: AVPlayerItem) {
            let center = NotificationCenter.default
            observers.append(center.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
                self?.player?.seek(to: .zero)
                self?.player?.play()
            })
            observers.append(center.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { [weak self] _ in
                self?.player?.play()
            })
            observers.append(center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
                self?.player?.pause()
            })
        }
        private func removeObservers() {
            for o in observers { NotificationCenter.default.removeObserver(o) }
            observers = []
        }
        func stop() {
            removeObservers()
            player?.pause()
            player = nil
            currentURL = nil
        }
    }
}

// 自定义背景预览手势层：双指捏合缩放 + 双指拖动移动 + 双击重置缩放/位置。
// 用 UIKit 识别器而不是 SwiftUI 手势：捏合和双指平移要同时识别、
// 以捏合中心为锚点缩放，SwiftUI 组合手势两边都写 offset 会互相打架；
// 双指平移也不和设置 Form 的单指滚动抢手势。
// 预览是主页等比缩小（unit = 预览宽/屏宽）：平移量除以 unit 换回主页 pt，
// 锚点同样换算到主页坐标，预览调成什么样主页就是什么样。
struct BgTransformGestureView: UIViewRepresentable {
    var unit: CGFloat
    var screenSize: CGSize
    var current: () -> (scale: Double, offsetX: Double, offsetY: Double)
    var onTransform: (Double, Double, Double) -> Void
    var onReset: () -> Void
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        let c = context.coordinator
        c.sync(from: self)
        let pinch = UIPinchGestureRecognizer(target: c, action: #selector(Coordinator.handlePinch(_:)))
        pinch.delegate = c
        let pan = UIPanGestureRecognizer(target: c, action: #selector(Coordinator.handlePan(_:)))
        pan.minimumNumberOfTouches = 2
        pan.maximumNumberOfTouches = 2
        pan.delegate = c
        let tap = UITapGestureRecognizer(target: c, action: #selector(Coordinator.handleTap(_:)))
        tap.numberOfTapsRequired = 2
        tap.delegate = c
        view.addGestureRecognizer(pinch)
        view.addGestureRecognizer(pan)
        view.addGestureRecognizer(tap)
        return view
    }
    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.sync(from: self)
    }
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        private var unit: CGFloat = 1
        private var screenSize: CGSize = .zero
        private var current: () -> (scale: Double, offsetX: Double, offsetY: Double) = { (1, 0, 0) }
        private var onTransform: (Double, Double, Double) -> Void = { _, _, _ in }
        private var onReset: () -> Void = {}
        // 手势开始时抓的基准：整个手势都按基准算，不累积误差
        private var base: (scale: Double, offsetX: Double, offsetY: Double)?
        private var pinchScale: CGFloat = 1
        private var panTranslation: CGPoint = .zero
        private var anchor: CGPoint = .zero // 捏合中心，相对屏幕中心的主页 pt
        func sync(from v: BgTransformGestureView) {
            unit = v.unit; screenSize = v.screenSize
            current = v.current; onTransform = v.onTransform; onReset = v.onReset
        }
        func gestureRecognizer(_ g: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
        private func beginIfNeeded(location: CGPoint, in view: UIView) {
            guard base == nil else { return }
            base = current()
            pinchScale = 1
            panTranslation = .zero
            // 捏合中心换到主页坐标（相对中心）：预览内位置按比例映射到全屏
            let fx = view.bounds.width > 0 ? location.x / view.bounds.width : 0.5
            let fy = view.bounds.height > 0 ? location.y / view.bounds.height : 0.5
            anchor = CGPoint(x: (fx - 0.5) * screenSize.width,
                             y: (fy - 0.5) * screenSize.height)
        }
        private func apply() {
            guard let base = base else { return }
            let newScale = min(4, max(0.5, base.scale * Double(pinchScale)))
            // 以捏合中心为锚：缩放后锚点下的画面不动，
            // offset' = anchor - (newScale/baseScale) * (anchor - baseOffset)
            let ratio = base.scale > 0 ? newScale / base.scale : 1
            let ox = Double(anchor.x) - ratio * (Double(anchor.x) - base.offsetX)
                + Double(panTranslation.x / max(unit, 0.01))
            let oy = Double(anchor.y) - ratio * (Double(anchor.y) - base.offsetY)
                + Double(panTranslation.y / max(unit, 0.01))
            onTransform(newScale, ox, oy)
        }
        private func endIfIdle(_ g: UIGestureRecognizer) {
            if g.state == .ended || g.state == .cancelled || g.state == .failed {
                // 另一只手势可能还活着（先松平移再松捏合）：都结束才清基准，
                // 中途清了会以当前值重新抓基准造成跳变
                let others = g.view?.gestureRecognizers?.filter {
                    $0 !== g && ($0.state == .began || $0.state == .changed)
                } ?? []
                if others.isEmpty { base = nil }
            }
        }
        @objc func handlePinch(_ g: UIPinchGestureRecognizer) {
            guard let view = g.view else { return }
            if g.state == .began { beginIfNeeded(location: g.location(in: view), in: view) }
            if g.state == .began || g.state == .changed {
                pinchScale = g.scale
                apply()
            }
            endIfIdle(g)
        }
        @objc func handlePan(_ g: UIPanGestureRecognizer) {
            guard let view = g.view else { return }
            if g.state == .began { beginIfNeeded(location: g.location(in: view), in: view) }
            if g.state == .began || g.state == .changed {
                panTranslation = g.translation(in: view)
                apply()
            }
            endIfIdle(g)
        }
        @objc func handleTap(_ g: UITapGestureRecognizer) {
            if g.state == .ended { base = nil; onReset() }
        }
    }
}

// 相册选视频：先拷到临时文件再交给 Player 存进支持目录
struct PickedMovie: Transferable {
    var url: URL
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { movie in
            SentTransferredFile(movie.url)
        } importing: { received in
            let ext = received.file.pathExtension.isEmpty ? "mov" : received.file.pathExtension
            let dest = FileManager.default.temporaryDirectory
                .appendingPathComponent("cmusic-bg-\(UUID().uuidString).\(ext)")
            try FileManager.default.copyItem(at: received.file, to: dest)
            return PickedMovie(url: dest)
        }
    }
}

// 所有弹窗/sheet 统一的右上角向下收起按钮：点按 dismiss，不用下滑关闭。
// 改走系统工具栏（topBarTrailing）：系统自动与刷新/排序/清空等工具按钮
// 并排错开，不再用固定偏移 overlay——偏移 50 压工具行、112 压首行
// （设置「音源」箭头），各页标题高度不同，没有一个偏移能全对。
struct SheetDismissChevron: ViewModifier {
    @Environment(\.dismiss) private var dismiss
    func body(content: Content) -> some View {
        content.toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Haptics.tap()
                    dismiss()
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 13, weight: .semibold))
                }
                .accessibilityLabel("收起")
            }
        }
    }
}

// 无导航栏的页（账号页）用 overlay 版：贴右上角，标题居中不重叠。
struct SheetDismissOverlay: ViewModifier {
    @Environment(\.dismiss) private var dismiss
    func body(content: Content) -> some View {
        content.overlay(alignment: .topTrailing) {
            Button {
                Haptics.tap()
                dismiss()
            } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.primary)
                    .frame(width: 36, height: 36)
                    .background(.regularMaterial, in: Circle())
                    .overlay(Circle().stroke(Color.secondary.opacity(0.25), lineWidth: 0.8))
                    .shadow(color: .black.opacity(0.18), radius: 6, y: 2)
                    .contentShape(Circle())
            }
            .buttonStyle(MomentsPressStyle(scale: 0.88))
            .accessibilityLabel("收起")
            .padding(.top, 16)
            .padding(.trailing, 16)
        }
    }
}

extension View {
    func sheetDismissChevron() -> some View { modifier(SheetDismissChevron()) }
    func sheetDismissOverlay() -> some View { modifier(SheetDismissOverlay()) }
}

enum Sheet: Identifiable { case account,search,library,settings,queue,playlists,favorites
    var id:Int{hashValue} }

// 波浪进度条 + 时间：单独观察 clock，进度刷新只重绘这一小块，
// 不再牵连主页和各 sheet 整页重绘（切换要点几次的根源）
struct ProgressSection: View {
    @ObservedObject var p: Player
    @ObservedObject var clock: PlaybackClock
    @State private var scrubProgress: Double? = nil
    var body: some View {
        VStack(spacing: 8) {
            WaveProgress(progress: scrubProgress ?? clock.progress, seedText: (p.song ?? emptySong).id, playing: p.playing) { frac, ended in
                if ended {
                    scrubProgress = nil
                    p.seek(frac)
                } else {
                    scrubProgress = frac
                }
            }
            HStack {
                Text(fmt((scrubProgress ?? clock.progress) * p.duration)).frame(width: 46, alignment: .leading)
                Spacer()
                Text(fmt(p.duration)).frame(width: 46, alignment: .trailing)
            }
            .font(.caption).foregroundStyle(.white.opacity(0.7))
        }
    }
    func fmt(_ t: Double) -> String { String(format: "%d:%02d", Int(t) / 60, Int(t) % 60) }
}

struct ContentView: View {
    @StateObject var p=Player.shared
    @AppStorage("currentAvatarURL") private var avatarURL = ""
    @State private var sheet:Sheet?
    // 歌词放大模式：点歌名进入，歌词放大占主要区域、封面缩小上移；下滑恢复
    @State private var lyricZoom = false
    var body: some View {
        ZStack{
            let cur = p.song ?? emptySong
            let bgColors = p.coverColors.isEmpty ? cur.colors : p.coverColors
            if p.bgMode != "default", p.bgURL != nil {
                CustomBackgroundView(p: p)
            } else {
                MeshBG(colors:bgColors)
            }
            VStack(spacing:10){
                Spacer().frame(height: lyricZoom ? 2 : 26)
                AlbumCoverView(song:cur,playing:p.playing,colors:bgColors)
                    .scaleEffect(lyricZoom ? 0.42 : 1)
                    .frame(height: lyricZoom ? 118 : min(UIScreen.main.bounds.width * 0.68, 272))
                VStack(spacing:5){
                    // 点歌名进/出歌词放大模式；固定高度+单行，切歌时整页不跳
                    Button {
                        Haptics.tap()
                        withAnimation(.spring(response: 0.5, dampingFraction: 0.82)) { lyricZoom.toggle() }
                    } label: {
                        Text(cur.title).font(.system(size:26,weight:.bold)).foregroundStyle(.white)
                            .lineLimit(1).minimumScaleFactor(0.75).frame(height:32)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(MomentsPressStyle(scale: 0.97))
                    .accessibilityLabel(lyricZoom ? "恢复封面大小" : "歌词放大")
                    Text(cur.album.isEmpty ? cur.artist : "\(cur.artist) · \(cur.album)").font(.system(size:15)).foregroundStyle(.white.opacity(0.75))
                        .lineLimit(1).minimumScaleFactor(0.8).frame(height:20)
                }
                LyricsView(p: p, clock: p.clock, expanded: lyricZoom)
                    .overlay(alignment:.bottom){
                        if !p.msg.isEmpty{
                            Text(p.msg).font(.caption).foregroundStyle(.white)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal,12).padding(.vertical,6)
                                .background(.black.opacity(0.45),in:RoundedRectangle(cornerRadius:12))
                                .padding(.horizontal,24).padding(.bottom,4)
                                .allowsHitTesting(false)
                                .transition(.move(edge: .bottom).combined(with: .opacity))
                        }
                    }
                    .animation(.spring(response: 0.4, dampingFraction: 0.75), value: p.msg)
                VStack(spacing:8){
                    ProgressSection(p: p, clock: p.clock)
                    HStack{
                        Button{ p.cycleRepeat() }label:{
                            HStack(spacing:4){
                                Image(systemName: p.repeatMode == 1 ? "repeat.1" : "repeat").font(.system(size:16))
                                    .contentTransition(.symbolEffect(.replace))
                                    .symbolEffect(.bounce, value: p.repeatMode)
                                Text(p.repeatMode == 0 ? "顺序" : (p.repeatMode == 1 ? "单曲循环" : "列表循环")).font(.caption)
                                    .contentTransition(.opacity)
                            }.frame(width:104,height:32,alignment:.leading).foregroundStyle(p.repeatMode == 0 ? .white.opacity(0.55) : .green)
                            .animation(.spring(response: 0.35, dampingFraction: 0.6), value: p.repeatMode)
                        }.buttonStyle(SpringButton())
                        Spacer()
                        Button{ p.toggleShuffle() }label:{
                            HStack(spacing:4){
                                Image(systemName:"shuffle").font(.system(size:16))
                                    .symbolEffect(.bounce, value: p.shuffle)
                                Text("随机").font(.caption)
                            }.frame(width:72,height:32,alignment:.trailing).foregroundStyle(p.shuffle ? .green : .white.opacity(0.55))
                            .animation(.spring(response: 0.35, dampingFraction: 0.6), value: p.shuffle)
                        }.buttonStyle(SpringButton())
                    }
                }.padding(.horizontal,24)
                HStack{
                    Button { if let cur2 = p.song { p.toggleFav(cur2) } } label: {
                        MomentsHeartIcon(active: p.song.map { p.favorites.contains($0.id) } ?? false,
                                         size: 17, inactiveColor: .white)
                            .frame(width: 36, height: 36)
                    }
                    .buttonStyle(SpringButton())
                    Spacer()
                    HStack(spacing: 28) {
                        MomentsSkipButton(forward: false) { p.prev() }
                        Button { p.toggle() } label: {
                            MomentsPlayPauseIcon(playing: p.playing, size: 64, color: .white)
                        }
                        .buttonStyle(SpringButton())
                        MomentsSkipButton(forward: true) { p.next() }
                    }
                    Spacer()
                    MomentsIconButton(name: "list.bullet", circled: false) { sheet = .queue }
                }.padding(.horizontal,24).padding(.bottom,10)
            }
            VStack(spacing: 10) {
                MomentsAvatarButton(avatarURL: avatarURL) { sheet = .account }
                MomentsIconButton(name: "magnifyingglass", effect: .pulse) { sheet = .search }
                MomentsIconButton(name: "opticaldisc", effect: .spin) { sheet = .library }
                MomentsIconButton(name: "gearshape", effect: .spin) { sheet = .settings }
            }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topTrailing)
            .padding(.trailing,16).padding(.top,6)
        }
        .animation(.spring(response: 0.5, dampingFraction: 0.82), value: lyricZoom)
        .simultaneousGesture(DragGesture(minimumDistance: 24).onEnded { v in
            // 歌词放大时下滑恢复原样（竖向为主、幅度够大才算，不误触点歌词/拖进度）
            guard lyricZoom, v.translation.height > 80,
                  v.translation.height > abs(v.translation.width) * 1.5 else { return }
            Haptics.tap()
            withAnimation(.spring(response: 0.5, dampingFraction: 0.82)) { lyricZoom = false }
        })
        .onAppear{
            AccountAvatar.refreshMissing()
            // 还在播就清掉过期的占用/打断提示（灵动岛切歌后进 App 不该看到被占用）
            if p.playing, p.msg.contains("占用") || p.msg.contains("打断") { p.msg = "" }
        }
        .sheet(item:$sheet){ s in
            Group {
                switch s{
                case .account: AccountView().sheetDismissOverlay()
                case .search: SearchView(p:p)
                case .library: LibraryView(p:p,sheet:$sheet)
                case .settings: SettingsView(p:p)
                case .queue: QueueView(p:p)
                case .playlists: PlaylistsView(p:p)
                case .favorites: FavoritesView(p:p)
                }
            }
        }
    }
    func fmt(_ t:Double)->String{ String(format:"%d:%02d",Int(t)/60,Int(t)%60) }
}

struct LyricWord { var start: Double; var end: Double; var text: String }

struct LyricLine: Identifiable {
    var id: Int
    var time: Double
    var text: String
    // 唱完时刻（0 = 不知道，显示时按下一句/字数估）；words 是逐字时间（有才填）
    var end: Double = 0
    var words: [LyricWord] = []
}

struct LyricColorPreset: Identifiable {
    var name: String
    var hex: String
    var id: String { hex }
}

// 歌词解析：普通 LRC / 增强 LRC（<mm:ss.xx>逐字）/ 网易云 yrc / QQ qrc /
// 酷狗 krc（[startMs,durMs] 逐字）统一成 LyricLine 时间轴。
// [offset:] 全局偏移按 LRC 约定应用：正数 = 歌词提前显示（时间戳减 offset），
// 以前直接忽略，带 offset 的歌词整首稳定错位。
enum LyricsAPI {
    // 原始字节解码：接口/音源偶尔回 GB18030、Shift-JIS 或 UTF-16，
    // 只按 UTF-8 解会整份变空字符串（表现为整首无歌词）。UTF-8 能
    // 严格解出就用它，失败再按候选编码试，取替换符最少的一份。
    static func decodeTextData(_ data: Data) -> String {
        if data.isEmpty { return "" }
        let bytes = [UInt8](data.prefix(3))
        if bytes.starts(with: [0xFF, 0xFE]) || bytes.starts(with: [0xFE, 0xFF]),
           let t = String(data: data, encoding: .utf16) { return t }
        if let t = String(data: data, encoding: .utf8) { return t }
        let gb = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(
            CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)))
        var best = ""
        var bestBad = Int.max
        for enc in [gb, .shiftJIS, .utf16] {
            guard let t = String(data: data, encoding: enc), !t.isEmpty else { continue }
            let bad = t.filter { $0 == "\u{FFFD}" }.count
            if bad < bestBad { best = t; bestBad = bad }
        }
        return best
    }

    // 文本归一化：BOM/零宽字符会让行首 [ 判定失效；\r、U+2028/2029
    // 换行不归一会把整首挤成一行；全角括号/冒号的标签也要认。
    static func normalizedLyricText(_ raw: String) -> String {
        var text = raw
        for ch in ["\u{FEFF}", "\u{200B}", "\u{200C}", "\u{200D}"] {
            text = text.replacingOccurrences(of: ch, with: "")
        }
        for (entity, ch) in [("&#10;", "\n"), ("&#x0a;", "\n"), ("&#x0A;", "\n"),
                             ("&#13;", "\n"), ("&#x0d;", "\n"), ("&#x0D;", "\n"),
                             ("&apos;", "'"), ("&#39;", "'"), ("&quot;", "\""),
                             ("&lt;", "<"), ("&gt;", ">"), ("&amp;", "&")] {
            text = text.replacingOccurrences(of: entity, with: ch)
        }
        text = text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .replacingOccurrences(of: "\u{2028}", with: "\n")
            .replacingOccurrences(of: "\u{2029}", with: "\n")
            .replacingOccurrences(of: "【", with: "[")
            .replacingOccurrences(of: "】", with: "]")
        // 接口把换行转义成字面 \n 且全文无真换行时展开（有真换行不动，
        // 免得误伤正文里的反斜杠）
        if !text.contains("\n"), text.contains("\\n") {
            text = text.replacingOccurrences(of: "\\n", with: "\n")
        }
        return text
    }

    static func parseAny(_ rawText: String) -> [LyricLine] {
        if rawText.isEmpty { return [] }
        let text = normalizedLyricText(rawText)
        // 逐字格式行首是 [startMs,durMs] 或 yrc 的 JSON 署名行，普通 LRC 是 [mm:ss.xx]
        var detectedWordTimed = false
        for raw in text.components(separatedBy: "\n").prefix(80) {
            let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.hasPrefix("{"), line.contains("\"c\"") { detectedWordTimed = true; break }
            guard line.hasPrefix("["), let close = line.firstIndex(of: "]") else { continue }
            let tag = String(line[line.index(after: line.startIndex)..<close])
            let parts = tag.split(separator: ",")
            if parts.count == 2,
               Double(parts[0].trimmingCharacters(in: .whitespaces)) != nil,
               Double(parts[1].trimmingCharacters(in: .whitespaces)) != nil {
                detectedWordTimed = true; break
            }
            if parseTimestamp(tag) != nil { break }
        }
        // 混合格式（前段 LRC、后段逐字，或反之）只按首行格式解析会丢掉另一半：
        // 两种都解析，取正文行数多的；行数接近时用首行判定格式（逐字带字时间）
        let wordLines = parseWordTimed(text)
        let lrcLines = parseLRC(text)
        let wordBody = bodyLineCount(wordLines)
        let lrcBody = bodyLineCount(lrcLines)
        if detectedWordTimed {
            return lrcBody > wordBody + 2 ? mergedLines(wordLines, lrcLines) : wordLines
        }
        return wordBody > lrcBody + 2 ? mergedLines(lrcLines, wordLines) : lrcLines
    }

    // 两份同曲歌词合并补缺：以正文多的为底，另一份里底稿没有的句子补进来
    // （同文案在 ±1.5 秒内视为同一句，不重复；逐字行优先保留字时间）。
    // yrc/qrc 逐字版常缺句、lrc 版更全，反之亦然，只取一份就会显示不完整。
    static func mergedLines(_ a: [LyricLine], _ b: [LyricLine]) -> [LyricLine] {
        if a.isEmpty { return b }
        if b.isEmpty { return a }
        var out = bodyLineCount(a) >= bodyLineCount(b) ? a : b
        let extra = bodyLineCount(a) >= bodyLineCount(b) ? b : a
        func norm(_ s: String) -> String {
            s.lowercased().filter { !$0.isWhitespace && !"，。,.、；;：:！!？?·…—-「」『』()（）[]【】\"'".contains($0) }
        }
        for line in extra {
            let key = norm(line.text)
            if key.isEmpty { continue }
            if let idx = out.firstIndex(where: { norm($0.text) == key && abs($0.time - line.time) <= 1.5 }) {
                if out[idx].words.isEmpty, !line.words.isEmpty { out[idx] = line }
                continue
            }
            out.append(line)
        }
        return finalize(out)
    }

    // 时间戳标签：[mm:ss] / [mm:ss.x 厘秒] / [mm:ss.xx] / [mm:ss.xxx 毫秒] /
    // [mm:ss:xx] 老格式 / [hh:mm:ss.xx]，小数位按十进制读，精度不丢
    static func parseTimestamp(_ tag: String) -> Double? {
        // 全角冒号/逗号小数点/标签内空格都认；负时间戳夹到 0 不整行丢弃
        var cleaned = tag.replacingOccurrences(of: "：", with: ":")
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "\t", with: "")
        if cleaned.hasPrefix("-") {
            return parseTimestamp(String(cleaned.dropFirst())).map { _ in 0 }
        }
        if cleaned.hasPrefix("+") { cleaned = String(cleaned.dropFirst()) }
        // [mm:ss,xx] 逗号作小数点（不能无条件换，逐字标签靠逗号分段，
        // 但那种标签不会进到这里）
        if cleaned.contains(","), !cleaned.contains(".") {
            cleaned = cleaned.replacingOccurrences(of: ",", with: ".")
        }
        let parts = cleaned.split(separator: ":").map(String.init)
        if parts.count == 1 {
            guard let sec = Double(parts[0]), sec >= 0, sec < 7200 else { return nil }
            return sec
        }
        if parts.count == 2 {
            guard let m = Double(parts[0]), let sec = Double(parts[1]),
                  m >= 0, sec >= 0, sec < 60 else { return nil }
            return m * 60 + sec
        }
        if parts.count == 3 {
            if parts[2].contains(".") {
                guard let h = Double(parts[0]), let m = Double(parts[1]), let sec = Double(parts[2]),
                      h >= 0, m >= 0, m < 60, sec >= 0, sec < 60 else { return nil }
                return h * 3600 + m * 60 + sec
            }
            guard let m = Double(parts[0]), let sec = Double(parts[1]), let frac = Double(parts[2]),
                  m >= 0, sec >= 0, sec < 60, frac >= 0 else { return nil }
            return m * 60 + sec + frac / pow(10, Double(parts[2].count))
        }
        return nil
    }

    // [offset:] 值：标准为毫秒，可带正负号；偶见 +500ms / -0.5s 后缀
    static func parseOffsetMs(_ raw: String) -> Double? {
        var v = raw.trimmingCharacters(in: .whitespaces).lowercased()
        var factor: Double = 1
        if v.hasSuffix("ms") { v = String(v.dropLast(2)) }
        else if v.hasSuffix("s") { v = String(v.dropLast()); factor = 1000 }
        guard let n = Double(v.trimmingCharacters(in: .whitespaces)) else { return nil }
        return min(30000, max(-30000, n * factor))
    }

    static func parseLRC(_ text: String) -> [LyricLine] {
        var rawLines: [LyricLine] = []
        var markers: [Double] = []
        var offsetMs: Double = 0
        let metaKeys: Set<String> = ["ti", "ar", "al", "by", "length", "offset", "re", "ve",
                                     "id", "hash", "sign", "total", "qq", "kana", "language",
                                     "au", "editor", "created", "encoding", "tool", "version"]
        for raw in text.components(separatedBy: "\n") {
            var rest = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            var times: [Double] = []
            while true {
                // [00:12][00:45] 与 [00:12] [00:45] 两种多时间戳都展开
                let trimmed = String(rest.drop(while: { $0 == " " || $0 == "\t" }))
                if trimmed.hasPrefix("[") { rest = trimmed } else { break }
                guard let close = rest.firstIndex(of: "]") else { break }
                let tag = String(rest[rest.index(after: rest.startIndex)..<close])
                let lower = tag.lowercased()
                if lower.hasPrefix("offset:") {
                    let value = String(tag.dropFirst("offset:".count)).trimmingCharacters(in: .whitespaces)
                    if let ms = parseOffsetMs(value) { offsetMs = ms }
                } else if let t = parseTimestamp(tag) {
                    times.append(t)
                } else if let colon = tag.firstIndex(of: ":"),
                          metaKeys.contains(String(tag[..<colon]).lowercased())
                            || (tag[..<colon].allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_" || $0 == "-") }
                                && !tag[..<colon].isEmpty && times.isEmpty) {
                    // 元数据标签（含未知 ASCII 键名），跳过；中文 [合唱] 类
                    // 正文标记不走这里，仍留作正文
                } else {
                    // 不是时间/元数据标签（如歌词正文的 [合唱]），留作正文
                    break
                }
                rest = String(rest[rest.index(after: close)...])
            }
            if times.isEmpty {
                // 无时间戳的续行（换行折断的下半句/无戳翻译行/[合唱] 类段落标记）：
                // 以前整行丢弃，很多歌因此缺句。拼回上一句正文，不丢字；
                // 首句之前的无戳行多是标题信息，仍丢弃。
                let cont = rest.trimmingCharacters(in: .whitespaces)
                if !cont.isEmpty, !rawLines.isEmpty,
                   !cont.hasPrefix("[") || cont.contains("]") {
                    let plain = parseEnhancedWords(cont, lineTime: rawLines[rawLines.count - 1].time).text
                    if !plain.isEmpty, !rawLines[rawLines.count - 1].text.contains(plain) {
                        rawLines[rawLines.count - 1].text += " " + plain
                    }
                }
                continue
            }
            let parsed = parseEnhancedWords(rest, lineTime: times[0])
            if parsed.text.trimmingCharacters(in: .whitespaces).isEmpty {
                // 空行时间戳 = 上一句唱完/间奏开始，留作句尾标记
                markers.append(contentsOf: times)
                continue
            }
            for t in times {
                let shift = t - times[0]
                let shiftedWords = parsed.words.map {
                    LyricWord(start: $0.start + shift, end: $0.end > 0 ? $0.end + shift : 0, text: $0.text)
                }
                rawLines.append(LyricLine(id: rawLines.count, time: t, text: parsed.text,
                                          end: shiftedWords.last?.end ?? 0, words: shiftedWords))
            }
        }
        let shift = -offsetMs / 1000
        return finalize(shifted(rawLines, by: shift), markers: markers.map { max(0, $0 + shift) })
    }

    // 增强 LRC 逐字：<mm:ss.xx>字<mm:ss.xx>字，剥标签留逐字时间
    static func parseEnhancedWords(_ rest: String, lineTime: Double) -> (text: String, words: [LyricWord]) {
        var segments: [(start: Double, text: String)] = []
        var currentStart: Double? = nil
        var buffer = ""
        var foundTag = false
        var idx = rest.startIndex
        while idx < rest.endIndex {
            if rest[idx] == "<", let close = rest[idx...].firstIndex(of: ">") {
                let tag = String(rest[rest.index(after: idx)..<close])
                if let t = parseTimestamp(tag) {
                    foundTag = true
                    if !buffer.isEmpty || currentStart != nil {
                        segments.append((currentStart ?? lineTime, buffer))
                    }
                    currentStart = t
                    buffer = ""
                    idx = rest.index(after: close)
                    continue
                }
            }
            buffer.append(rest[idx])
            idx = rest.index(after: idx)
        }
        if !foundTag {
            return (rest.trimmingCharacters(in: .whitespaces), [])
        }
        segments.append((currentStart ?? lineTime, buffer))
        var words: [LyricWord] = []
        for i in segments.indices {
            let end = i + 1 < segments.count ? segments[i + 1].start : 0
            words.append(LyricWord(start: segments[i].start, end: end, text: segments[i].text))
        }
        words = trimmedWords(words)
        return (words.map { $0.text }.joined(), words)
    }

    // 逐字格式：yrc (startMs,durMs,0)字 / qrc 字(startMs,durMs) /
    // krc <offsetMs,durMs,0>字，行首统一 [startMs,durMs]
    static func parseWordTimed(_ text: String) -> [LyricLine] {
        var rawLines: [LyricLine] = []
        var markers: [Double] = []
        var offsetMs: Double = 0
        for raw in text.components(separatedBy: "\n") {
            let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty { continue }
            if line.hasPrefix("{") {
                if let credit = parseYrcCredit(line) {
                    rawLines.append(LyricLine(id: rawLines.count, time: credit.time, text: credit.text))
                }
                continue
            }
            guard line.hasPrefix("["), let close = line.firstIndex(of: "]") else {
                // 无戳续行拼回上一句，不整行丢弃（同 parseLRC）
                if !rawLines.isEmpty, !rawLines[rawLines.count - 1].text.contains(line) {
                    rawLines[rawLines.count - 1].text += " " + line
                }
                continue
            }
            let tag = String(line[line.index(after: line.startIndex)..<close])
            let rest = String(line[line.index(after: close)...])
            let tagParts = tag.split(separator: ",").map { String($0).trimmingCharacters(in: .whitespaces) }
            guard tagParts.count == 2, let startMs = Double(tagParts[0]), let durMs = Double(tagParts[1]) else {
                if tag.lowercased().hasPrefix("offset:") {
                    let value = String(tag.dropFirst("offset:".count)).trimmingCharacters(in: .whitespaces)
                    if let ms = parseOffsetMs(value) { offsetMs = ms }
                } else if parseTimestamp(tag) != nil {
                    // 混合格式里的普通 LRC 行：整行交 parseLRC，多时间戳
                    // 一并展开（以前只认第一个标签，第二个混进正文）
                    let parsedLines = parseLRC(line)
                    if parsedLines.isEmpty {
                        if let t = parseTimestamp(tag) { markers.append(t) }
                    } else {
                        rawLines.append(contentsOf: parsedLines)
                    }
                }
                continue
            }
            let lineStart = startMs / 1000
            let lineDur = durMs / 1000
            let words = parseTimedWords(rest, lineStart: lineStart)
            let lineText = words.map { $0.text }.joined().trimmingCharacters(in: .whitespaces)
            if lineText.isEmpty {
                let plain = rest.trimmingCharacters(in: .whitespaces)
                if plain.isEmpty {
                    markers.append(lineStart)
                } else {
                    rawLines.append(LyricLine(id: rawLines.count, time: lineStart, text: plain,
                                              end: lineDur > 0 ? lineStart + lineDur : 0))
                }
                continue
            }
            var end = lineDur > 0 ? lineStart + lineDur : 0
            if let lastEnd = words.last?.end, lastEnd > end { end = lastEnd }
            rawLines.append(LyricLine(id: rawLines.count, time: words.first?.start ?? lineStart,
                                      text: lineText, end: end, words: words))
        }
        let shift = -offsetMs / 1000
        return finalize(shifted(rawLines, by: shift), markers: markers.map { max(0, $0 + shift) })
    }

    static func parseTimedWords(_ rest: String, lineStart: Double) -> [LyricWord] {
        let chars = Array(rest)
        // 0 = krc <offset,dur,0>字，1 = yrc (start,dur,0)字，2 = qrc 字(start,dur)
        var mode = 2
        if rest.contains("<") { mode = 0 }
        else if rest.trimmingCharacters(in: .whitespaces).hasPrefix("(") { mode = 1 }
        var words: [LyricWord] = []
        var buffer = ""
        var pendingStart: Double? = nil
        var pendingEnd: Double = 0
        var i = 0
        while i < chars.count {
            let c = chars[i]
            let isOpen = (mode == 0 && c == "<") || (mode != 0 && c == "(")
            if isOpen, let token = timedToken(chars, i, mode == 0 ? ">" : ")") {
                if mode == 2 {
                    // qrc：字在时间戳前面
                    if !buffer.isEmpty {
                        let start = token.values[0] / 1000
                        words.append(LyricWord(start: start, end: start + token.values[1] / 1000, text: buffer))
                        buffer = ""
                    }
                } else {
                    let start = mode == 0 ? lineStart + token.values[0] / 1000 : token.values[0] / 1000
                    if !buffer.isEmpty {
                        words.append(LyricWord(start: pendingStart ?? lineStart,
                                               end: pendingStart == nil ? start : pendingEnd, text: buffer))
                        buffer = ""
                    }
                    pendingStart = start
                    pendingEnd = start + token.values[1] / 1000
                }
                i = token.endIndex + 1
            } else {
                buffer.append(c)
                i += 1
            }
        }
        if !buffer.trimmingCharacters(in: .whitespaces).isEmpty || (mode != 2 && !buffer.isEmpty) {
            if mode == 2 {
                words.append(LyricWord(start: words.last?.end ?? lineStart, end: 0, text: buffer))
            } else if let start = pendingStart {
                words.append(LyricWord(start: start, end: pendingEnd, text: buffer))
            }
        }
        return trimmedWords(words)
    }

    // 括号内 (数字,数字[,数字]) 才算时间戳，歌词正文里的括号不当时间戳吞掉
    static func timedToken(_ chars: [Character], _ open: Int, _ closeChar: Character)
        -> (values: [Double], endIndex: Int)? {
        var j = open + 1
        var inside = ""
        while j < chars.count, j - open <= 40 {
            if chars[j] == closeChar {
                let parts = inside.split(separator: ",").map { String($0).trimmingCharacters(in: .whitespaces) }
                let values = parts.map { Double($0) }
                if parts.count == 2 || parts.count == 3, values.allSatisfy({ $0 != nil }) {
                    return (values.compactMap { $0 }, j)
                }
                return nil
            }
            inside.append(chars[j])
            j += 1
        }
        return nil
    }

    // yrc 开头的 JSON 署名行 {"t":毫秒,"c":[{"tx":"作词: "},...]}
    static func parseYrcCredit(_ line: String) -> LyricLine? {
        guard let data = line.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let text = PlatformAPI.dicts(obj["c"]).map { PlatformAPI.str($0["tx"]) }
            .filter { !$0.isEmpty }.joined().trimmingCharacters(in: .whitespaces)
        if text.isEmpty { return nil }
        return LyricLine(id: 0, time: doubleValue(obj["t"]) / 1000, text: text)
    }

    static func trimmedWords(_ words: [LyricWord]) -> [LyricWord] {
        var out = words.filter { !$0.text.isEmpty }
        if !out.isEmpty {
            out[0].text = String(out[0].text.drop(while: { $0 == " " || $0 == "\t" }))
            out[out.count - 1].text = String(out[out.count - 1].text.reversed()
                .drop(while: { $0 == " " || $0 == "\t" }).reversed())
            out = out.filter { !$0.text.isEmpty }
        }
        return out
    }

    static func shifted(_ lines: [LyricLine], by shift: Double) -> [LyricLine] {
        if shift == 0 { return lines }
        return lines.map { line in
            var copy = line
            copy.time = max(0, line.time + shift)
            copy.end = line.end > 0 ? max(0, line.end + shift) : 0
            copy.words = line.words.map {
                LyricWord(start: max(0, $0.start + shift), end: $0.end > 0 ? max(0, $0.end + shift) : 0, text: $0.text)
            }
            return copy
        }
    }

    // 统一收尾：排序、去重、句尾补全、id = 下标（高亮判定靠这个不变量）
    static func finalize(_ input: [LyricLine], markers: [Double] = []) -> [LyricLine] {
        var lines = input.filter {
            $0.time.isFinite && $0.time >= 0 && $0.time < 7200
                && !$0.text.trimmingCharacters(in: .whitespaces).isEmpty
        }
        lines.sort { a, b in
            if a.time != b.time { return a.time < b.time }
            return a.id < b.id
        }
        var deduped: [LyricLine] = []
        for line in lines {
            if let idx = deduped.lastIndex(where: { abs($0.time - line.time) < 0.01 && $0.text == line.text }) {
                if deduped[idx].words.isEmpty, !line.words.isEmpty { deduped[idx] = line }
                continue
            }
            deduped.append(line)
        }
        lines = deduped
        for marker in markers.sorted() {
            if let idx = lines.lastIndex(where: { $0.time < marker }) {
                if lines[idx].end == 0 || marker < lines[idx].end { lines[idx].end = marker }
            }
        }
        for i in lines.indices {
            lines[i].id = i
            lines[i].words.sort { $0.start < $1.start }
            if lines[i].end <= lines[i].time { lines[i].end = 0 }
            if lines[i].end == 0, let lastWord = lines[i].words.last, lastWord.end > lines[i].time {
                lines[i].end = lastWord.end
            }
            if lines[i].end == 0, i + 1 < lines.count {
                let next = lines[i + 1].time
                if next > lines[i].time, next - lines[i].time <= 10 { lines[i].end = next }
            }
        }
        return lines
    }

    static func doubleValue(_ v: Any?) -> Double {
        if let n = v as? NSNumber { return n.doubleValue }
        return Double(PlatformAPI.str(v)) ?? 0
    }

    // 汽水 sentences：单位整首统一判定。以前逐句 >10000 才当毫秒除 1000，
    // 前 10 秒的句子被当成几千秒，整首前段全错位；逐字 words 有就一并解析
    static func parseSodaSentences(_ obj: [String: Any], durationSec: Double) -> [LyricLine] {
        var sentences = PlatformAPI.dicts(obj["sentences"])
        if sentences.isEmpty, let info = obj["lyric_info"] as? [String: Any] {
            sentences = PlatformAPI.dicts(info["sentences"])
        }
        if sentences.isEmpty { return [] }
        func rawValue(_ d: [String: Any], _ keys: [String]) -> Double {
            for k in keys where d[k] != nil { return doubleValue(d[k]) }
            return 0
        }
        var maxRaw: Double = 0
        for d in sentences {
            maxRaw = max(maxRaw, rawValue(d, ["start_time", "startTime", "start"]))
            maxRaw = max(maxRaw, rawValue(d, ["end_time", "endTime", "end"]))
            for w in PlatformAPI.dicts(d["words"]) {
                maxRaw = max(maxRaw, rawValue(w, ["start_time", "startTime", "start"]))
            }
        }
        let isMs = maxRaw > 10000 || (durationSec > 0 && maxRaw > durationSec * 2)
        let unit = isMs ? 0.001 : 1.0
        var lines: [LyricLine] = []
        for d in sentences {
            let words: [LyricWord] = PlatformAPI.dicts(d["words"]).compactMap { w in
                let wordText = PlatformAPI.str(w["text"] ?? w["word"] ?? w["sentence"])
                if wordText.isEmpty { return nil }
                let wordStart = rawValue(w, ["start_time", "startTime", "start"]) * unit
                var wordEnd = rawValue(w, ["end_time", "endTime", "end"]) * unit
                if wordEnd <= wordStart {
                    let dur = rawValue(w, ["duration", "dur"]) * unit
                    if dur > 0 { wordEnd = wordStart + dur }
                }
                return LyricWord(start: wordStart, end: wordEnd, text: wordText)
            }
            var text = PlatformAPI.str(d["text"] ?? d["sentence"])
            if text.isEmpty, !words.isEmpty { text = words.map { $0.text }.joined() }
            if text.trimmingCharacters(in: .whitespaces).isEmpty { continue }
            var start = rawValue(d, ["start_time", "startTime", "start"]) * unit
            if start == 0, let first = words.first { start = first.start }
            var end = rawValue(d, ["end_time", "endTime", "end"]) * unit
            if end <= start {
                let dur = rawValue(d, ["duration", "dur"]) * unit
                if dur > 0 { end = start + dur }
            }
            if end <= start, let last = words.last, last.end > start { end = last.end }
            lines.append(LyricLine(id: lines.count, time: start, text: text, end: end, words: words))
        }
        return finalize(lines)
    }

    // 制作信息行判定：作词/作曲/编曲/制作人/混音等署名行不是歌词正文。
    // 规则：行首是署名关键词且紧跟冒号（中英文），或英文 "Lyrics by" 类。
    // 正文里偶尔出现的冒号不误判（关键词必须在行首）。
    static func isCreditLine(_ text: String) -> Bool {
        let t = text.trimmingCharacters(in: .whitespaces)
        if t.isEmpty { return true }
        let keys = ["作词", "作曲", "编曲", "制作人", "制作", "监制", "混音", "母带",
                    "录音", "和声", "吉他", "贝斯", "鼓手", "键盘", "弦乐", "管弦",
                    "出品", "发行", "版权", "词曲", "填词", "谱曲", "原唱", "翻唱",
                    "词", "曲", "OP", "SP"]
        for k in keys where t.hasPrefix(k) {
            let rest = t.dropFirst(k.count).trimmingCharacters(in: .whitespaces)
            if rest.hasPrefix(":") || rest.hasPrefix("：") { return true }
        }
        let lower = t.lowercased()
        for k in ["lyrics by", "composed by", "arranged by", "produced by",
                  "written by", "music by", "words by"] where lower.hasPrefix(k) {
            return true
        }
        return false
    }
    static func bodyLineCount(_ lines: [LyricLine]) -> Int {
        lines.filter { !isCreditLine($0.text) }.count
    }
    // 有正文才算有歌词：空、或只有制作信息（credits-only）都不算，要换源补抓
    static func usable(_ lines: [LyricLine]) -> Bool { bodyLineCount(lines) >= 2 }

    // 完整度：正文行数 + 覆盖到歌曲时长的比例。以前 usable（≥2 行）就直接
    // 返回本平台歌词，接口给半首/预览版也照单全收——「很多歌不完整」主因。
    static func completeness(_ lines: [LyricLine], durationSec: Double) -> Double {
        let body = lines.filter { !isCreditLine($0.text) }
        if body.isEmpty { return 0 }
        var score = Double(body.count)
        if durationSec > 30, let last = body.map({ $0.time }).max() {
            score += min(1, last / durationSec) * 20
            if last < durationSec * 0.6 { score -= 15 }
        }
        return score
    }
    static func isComplete(_ lines: [LyricLine], durationSec: Double) -> Bool {
        let body = bodyLineCount(lines)
        if body < 2 { return false }
        guard durationSec > 30, let last = lines.filter({ !isCreditLine($0.text) })
            .map({ $0.time }).max() else { return body >= 4 }
        // 最后一句不到时长 60%，或正文密度低到平均 15 秒一句（正常 3-6 秒），
        // 判定残缺，要去其他平台补抓比对。尾奏长的歌可能误判，只多查几家，
        // 最后仍取完整度最高的一份，不会把已有的换成更差的。
        return last >= durationSec * 0.6 && Double(body) >= durationSec / 15
    }

    // 歌词获取总入口：先本平台；为空或只有制作信息时按网易云/QQ/酷狗/汽水
    // 顺序用歌名+歌手搜索其他平台（时长接近优先，三重校验防串歌），再试
    // 音源脚本的 lyric 能力；都拿不到返回空（界面显示「暂无歌词」，
    // 不把制作信息当歌词滚动）。补抓到的正文若没署名行，把本平台的制作
    // 信息保留在开头。
    static func fetch(_ song: Song, sources: [String] = []) async -> [LyricLine] {
        let own = await fetchOwn(song)
        if usable(own), isComplete(own, durationSec: song.durationSec) { return own }
        let ownCredits = own.filter { isCreditLine($0.text) }
        func merged(_ lines: [LyricLine]) -> [LyricLine] {
            if ownCredits.isEmpty || bodyLineCount(lines) != lines.count { return lines }
            return finalize(ownCredits + lines)
        }
        // 本平台为空/只有署名/残缺（半首）都进补抓；候选不再先到先得，
        // 全部比完整度取最全的，完整的一出现就停，不多等
        var best = own
        var bestScore = completeness(own, durationSec: song.durationSec)
        func consider(_ lines: [LyricLine]) -> Bool {
            guard usable(lines), fitsDuration(lines, song) else { return false }
            let score = completeness(lines, durationSec: song.durationSec)
            if score > bestScore {
                best = merged(lines); bestScore = score
            }
            return isComplete(best, durationSec: song.durationSec)
        }
        for plat in ["wy", "tx", "kg", "qs"] {
            for cand in await searchMatches(plat, song).prefix(2) {
                if cand.source == song.source, cand.rawId == song.rawId, !song.rawId.isEmpty { continue }
                if consider(await fetchOwn(cand)) { return best }
            }
        }
        if !sources.isEmpty,
           let text = await SourceEngine.shared.fetchLyric(song: song, sources: sources) {
            _ = consider(parseAny(text))
        }
        // 都补不到更全的：本平台至少有一句正文就显示它，只有制作信息就显示暂无歌词
        return bodyLineCount(best) >= 1 ? best : []
    }

    // 补抓歌词的时长合理性：最后一句时刻不能明显超出本曲时长，也不能
    // 只到一半就结束（那是另一版本/剪辑版的歌词，套上整首错位）。
    // 本曲时长未知时不拦。音源脚本补抓没有歌名歌手校验，靠这条兜底。
    static func fitsDuration(_ lines: [LyricLine], _ song: Song) -> Bool {
        guard song.durationSec > 30, let last = lines.map({ $0.time }).max() else { return true }
        return last <= song.durationSec + 8 && last >= song.durationSec * 0.45
    }

    // 标题/歌手归一化：小写、截掉括号版本后缀（Live/伴奏/feat 等标注都在
    // 标题尾部）、去空白标点。防版本后缀误杀，也防同名不同歌串进来
    static func normName(_ s: String) -> String {
        var t = s.lowercased()
        if let cut = t.firstIndex(where: { "（([【".contains($0) }) {
            t = String(t[..<cut])
        }
        let drop = CharacterSet.whitespacesAndNewlines
            .union(.punctuationCharacters).union(.symbols)
        return String(t.unicodeScalars.filter { !drop.contains($0) })
    }
    static func artistTokens(_ s: String) -> [String] {
        s.components(separatedBy: CharacterSet(charactersIn: "/、,&，"))
            .map { normName($0) }.filter { !$0.isEmpty }
    }
    // 三重校验打分：歌名（归一化相等/包含）+ 歌手（任一艺人 token 对上）
    // + 时长（差 6 秒内，越接近分越高）；任一硬条件不过直接淘汰。
    // 时长未知时要求歌名歌手都精确对上。
    static func matchScore(_ cand: Song, _ target: Song) -> Double? {
        // 版本标注必须一致：normName 会截掉括号后缀，Live/伴奏/加速版
        // 时长接近时会被当成录音室版补抓进来，歌词整首对不上
        let versionKeys = ["live", "现场", "伴奏", "纯音乐", "instrumental", "remix",
                           "dj版", "加速", "慢放", "翻唱", "cover", "清唱", "demo", "试听"]
        let candTitle = cand.title.lowercased()
        let targetTitle = target.title.lowercased()
        for k in versionKeys where candTitle.contains(k) != targetTitle.contains(k) { return nil }
        let ct = normName(cand.title)
        let tt = normName(target.title)
        if ct.isEmpty || tt.isEmpty { return nil }
        var score: Double = 0
        if ct == tt { score += 3 }
        else if min(ct.count, tt.count) >= 2, ct.contains(tt) || tt.contains(ct) { score += 2 }
        else { return nil }
        let candArtists = artistTokens(cand.artist)
        let targetArtists = artistTokens(target.artist)
        var artistExact = false
        if !candArtists.isEmpty, !targetArtists.isEmpty {
            var matched = false
            for a in candArtists {
                for b in targetArtists where a == b || a.contains(b) || b.contains(a) {
                    matched = true
                    if a == b { artistExact = true }
                }
            }
            if !matched { return nil }
            score += artistExact ? 2 : 1
        }
        if cand.durationSec > 0, target.durationSec > 0 {
            let diff = abs(cand.durationSec - target.durationSec)
            if diff > 6 { return nil }
            score += diff <= 3 ? 2 : 1
            score -= diff * 0.01
        } else if !(ct == tt && artistExact) {
            return nil
        }
        return score
    }

    // 按歌名+歌手在指定平台搜索，返回通过三重校验的候选（分高在前）。
    // 搜索走公开接口（有登录 cookie 就带上），单平台 8 秒超时，
    // 失败静默换下一家，不拖住歌词加载。
    static func searchMatches(_ plat: String, _ song: Song) async -> [Song] {
        let firstArtist = song.artist.components(separatedBy: CharacterSet(charactersIn: "/、,&，"))
            .first?.trimmingCharacters(in: .whitespaces) ?? ""
        let kw = PlatformAPI.q("\(song.title) \(firstArtist)")
        var candidates: [Song] = []
        do {
            switch plat {
            case "wy":
                let obj = try await PlatformAPI.http(
                    "https://music.163.com/api/cloudsearch/pc?s=\(kw)&type=1&offset=0&limit=10",
                    cookie: PlatformAPI.cookie("网易云"), referer: "https://music.163.com/", timeout: 8)
                let songs = PlatformAPI.dicts((obj["result"] as? [String: Any])?["songs"])
                candidates = songs.map { d in
                    Song(id: "wy\(PlatformAPI.str(d["id"]))", title: PlatformAPI.str(d["name"]),
                         artist: PlatformAPI.dicts(d["ar"] ?? d["artists"])
                             .map { PlatformAPI.str($0["name"]) }.joined(separator: "/"),
                         album: "", colors: [], lyrics: [], platform: "网易云",
                         source: "wy", rawId: PlatformAPI.str(d["id"]),
                         durationSec: Double(PlatformAPI.int(d["dt"] ?? d["duration"])) / 1000)
                }
            case "tx":
                let obj = try await PlatformAPI.http(
                    "https://c.y.qq.com/soso/fcgi-bin/client_search_cp?p=1&n=10&w=\(kw)&format=json&inCharset=utf8&outCharset=utf-8",
                    cookie: PlatformAPI.cookie("QQ音乐"), referer: "https://y.qq.com/", timeout: 8)
                let list = PlatformAPI.dicts(((obj["data"] as? [String: Any])?["song"] as? [String: Any])?["list"])
                candidates = list.map { d in
                    let file = d["file"] as? [String: Any] ?? [:]
                    return Song(id: "tx\(PlatformAPI.str(d["songmid"]))",
                                title: PlatformAPI.str(d["songname"] ?? d["name"]),
                                artist: PlatformAPI.dicts(d["singer"])
                                    .map { PlatformAPI.str($0["name"]) }.joined(separator: "/"),
                                album: "", colors: [], lyrics: [], platform: "QQ音乐",
                                source: "tx", rawId: PlatformAPI.str(d["songmid"]),
                                hash: PlatformAPI.str(file["media_mid"] ?? d["media_mid"]),
                                durationSec: Double(PlatformAPI.int(d["interval"])))
                }
            case "kg":
                let obj = try await PlatformAPI.http(
                    "https://songsearch.kugou.com/song_search_v2?keyword=\(kw)&page=1&pagesize=10&userid=-1&clientver=&platform=WebFilter&tag=em&filter=2&iscorrection=1&privilege_filter=0",
                    cookie: PlatformAPI.cookie("酷狗"), referer: "https://www.kugou.com/", timeout: 8)
                let lists = PlatformAPI.dicts((obj["data"] as? [String: Any])?["lists"])
                candidates = lists.map { d in
                    Song(id: "kg\(PlatformAPI.str(d["FileHash"]))",
                         title: PlatformAPI.str(d["SongName"] ?? d["songname"]),
                         artist: PlatformAPI.str(d["SingerName"] ?? d["singername"]),
                         album: "", colors: [], lyrics: [], platform: "酷狗",
                         source: "kg", rawId: PlatformAPI.str(d["AlbumAudioID"] ?? d["AudioID"]),
                         hash: PlatformAPI.str(d["FileHash"] ?? d["hash"]),
                         durationSec: Double(PlatformAPI.int(d["Duration"] ?? d["duration"])))
                }
            default:
                // 汽水搜索需要登录 cookie；没登录直接跳过。返回结构多形态兼容
                // 解析，解析不出候选就当这家没有，不猜
                let c = PlatformAPI.cookie("汽水")
                if c.isEmpty { return [] }
                let obj = try await PlatformAPI.sodaHTTP(
                    "/luna/pc/search/track", [("q", "\(song.title) \(firstArtist)"),
                                              ("cursor", ""), ("count", "10")], c)
                var items = PlatformAPI.dicts(obj["tracks"])
                if items.isEmpty { items = PlatformAPI.dicts((obj["data"] as? [String: Any])?["tracks"]) }
                if items.isEmpty { items = PlatformAPI.dicts(obj["list"]) }
                candidates = items.compactMap { item in
                    let wrapper = ((item["entity"] as? [String: Any])?["track_wrapper"] as? [String: Any]) ?? [:]
                    let t = (item["track"] as? [String: Any]) ?? (wrapper["track"] as? [String: Any]) ?? item
                    let id = PlatformAPI.str(t["id"])
                    if id.isEmpty { return nil }
                    let dur = PlatformAPI.int(t["duration"])
                    return Song(id: "qs\(id)", title: PlatformAPI.str(t["name"]),
                                artist: PlatformAPI.dicts(t["artists"])
                                    .map { PlatformAPI.str($0["name"]) }.joined(separator: "/"),
                                album: "", colors: [], lyrics: [], platform: "汽水",
                                source: "qs", rawId: id,
                                durationSec: dur > 10000 ? Double(dur) / 1000 : Double(dur))
                }
            }
        } catch {
            return []
        }
        return candidates
            .compactMap { cand -> (Song, Double)? in
                guard let score = matchScore(cand, song) else { return nil }
                return (cand, score)
            }
            .sorted { $0.1 > $1.1 }
            .map { $0.0 }
    }

    static func fetchOwn(_ song: Song) async -> [LyricLine] {
        let cookie = PlatformAPI.cookie(song.platform)
        do {
            switch song.source {
            case "wy":
                // yrc 逐字与 lrc 两份都解析合并补缺：逐字版常缺句，只取
                // 一份就显示不完整。合并后仍残缺再走旧接口补一份比对
                var lines: [LyricLine] = []
                if let obj = try? await PlatformAPI.http(
                    "https://music.163.com/api/song/lyric/v1?id=\(song.rawId)&lv=-1&kv=-1&tv=-1&rv=-1&yv=-1&ytv=-1&yrv=-1",
                    cookie: cookie, referer: "https://music.163.com/") {
                    lines = mergedLines(
                        parseAny(PlatformAPI.str((obj["yrc"] as? [String: Any])?["lyric"])),
                        parseAny(PlatformAPI.str((obj["lrc"] as? [String: Any])?["lyric"])))
                }
                if isComplete(lines, durationSec: song.durationSec) { return lines }
                if let obj = try? await PlatformAPI.http(
                    "https://music.163.com/api/song/lyric?id=\(song.rawId)&lv=1&kv=1&tv=-1",
                    cookie: cookie, referer: "https://music.163.com/") {
                    lines = mergedLines(lines, parseAny(PlatformAPI.str((obj["lrc"] as? [String: Any])?["lyric"])))
                }
                return lines
            case "tx":
                let obj = try await PlatformAPI.http("https://c.y.qq.com/lyric/fcgi-bin/fcg_query_lyric_new.fcg?songmid=\(song.rawId)&format=json&nobase64=1&g_tk=5381",
                                                     cookie: cookie, referer: "https://y.qq.com/")
                // qrc 逐字与 lyric 两份合并补缺，不再有逐字就丢普通版
                return mergedLines(parseAny(PlatformAPI.str(obj["qrc"])),
                                   parseAny(PlatformAPI.str(obj["lyric"])))
            case "kg":
                let kw = PlatformAPI.q("\(song.artist) - \(song.title)")
                let ms = Int(song.durationSec * 1000)
                let url = "https://m.kugou.com/app/i/krc.php?cmd=100&keyword=\(kw)&hash=\(song.hash)&timelength=\(ms)"
                guard let u = URL(string: url) else { return [] }
                var req = URLRequest(url: u); req.timeoutInterval = 12
                let (data, _) = try await URLSession.shared.data(for: req)
                var text = decodeTextData(data)
                // 偶尔返回 JSON 包裹（content 可能是歌词原文或 base64）
                if text.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("{"),
                   let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                    let content = PlatformAPI.str(obj["content"] ?? obj["lyric"])
                    if !content.isEmpty {
                        text = content
                        if parseAny(text).isEmpty,
                           let decoded = Data(base64Encoded: content) {
                            let decodedText = decodeTextData(decoded)
                            if !decodedText.isEmpty { text = decodedText }
                        }
                    }
                }
                return parseAny(text)
            case "qs":
                let obj = try await PlatformAPI.sodaHTTP("/luna/pc/track/lyric", [("track_id", song.rawId)], cookie)
                var text = PlatformAPI.str(obj["lyric"])
                if text.isEmpty { text = PlatformAPI.str((obj["lyric_info"] as? [String: Any])?["lyric"]) }
                // 文本版与 sentences 版合并补缺，哪份残缺都不直接定版
                return mergedLines(parseAny(text),
                                   parseSodaSentences(obj, durationSec: song.durationSec))
            default:
                return []
            }
        } catch { return [] }
    }
}

// 当前句进度染色：已唱部分用所选颜色，未唱白色，正在唱的字按进度混色过渡
enum LyricPaint {
    static func components(_ hexText: String) -> (r: Double, g: Double, b: Double) {
        var v: UInt64 = 0
        Scanner(string: hexText).scanHexInt64(&v)
        return (Double((v >> 16) & 255) / 255, Double((v >> 8) & 255) / 255, Double(v & 255) / 255)
    }
    static func attributed(text: String, fraction: Double, hexText: String, fontSize: CGFloat) -> AttributedString {
        let chars = Array(text)
        if chars.isEmpty { return AttributedString("") }
        let sung = min(1, max(0, fraction)) * Double(chars.count)
        let full = Int(sung.rounded(.down))
        let partial = sung - Double(full)
        let c = components(hexText)
        var out = AttributedString("")
        for (i, ch) in chars.enumerated() {
            var piece = AttributedString(String(ch))
            piece.font = .system(size: fontSize, weight: .bold)
            if i < full {
                piece.foregroundColor = Color(red: c.r, green: c.g, blue: c.b)
            } else if i == full, partial > 0.02 {
                piece.foregroundColor = Color(red: 1 + (c.r - 1) * partial,
                                              green: 1 + (c.g - 1) * partial,
                                              blue: 1 + (c.b - 1) * partial)
            } else {
                piece.foregroundColor = .white
            }
            out = out + piece
        }
        return out
    }
    // 句内进度 0-1：有逐字时间按字算（长音字占时久，染色跟着唱速走）；
    // 没有按时间比例，句尾未知时按字数估唱完时刻，不让染色在间奏里慢慢爬
    static func fraction(line: LyricLine, nextTime: Double?, duration: Double, now: Double) -> Double {
        if now <= line.time { return 0 }
        if !line.words.isEmpty {
            let total = line.words.reduce(0) { $0 + $1.text.count }
            if total > 0 {
                var sung: Double = 0
                for i in line.words.indices {
                    let word = line.words[i]
                    var wordEnd = word.end
                    if wordEnd <= word.start {
                        if i + 1 < line.words.count { wordEnd = line.words[i + 1].start }
                        else if line.end > word.start { wordEnd = line.end }
                        else { wordEnd = word.start + 0.4 }
                    }
                    if now >= wordEnd {
                        sung += Double(word.text.count)
                    } else if now > word.start {
                        sung += Double(word.text.count)
                            * min(1, (now - word.start) / max(0.05, wordEnd - word.start))
                        break
                    } else {
                        break
                    }
                }
                return min(1, sung / Double(total))
            }
        }
        var end = line.end
        if end <= line.time {
            if let next = nextTime, next > line.time, next - line.time <= 10 {
                end = next
            } else {
                end = line.time + min(8, max(2.5, Double(line.text.count) * 0.4))
            }
        }
        if duration > 0 { end = min(end, duration) }
        if end <= line.time { return 1 }
        return min(1, max(0, (now - line.time) / (end - line.time)))
    }
}

struct LyricsView: View {
    @ObservedObject var p: Player
    @ObservedObject var clock: PlaybackClock
    var expanded: Bool = false
    @State private var manualUntil = Date.distantPast
    private var boxHeight: CGFloat { expanded ? max(330, UIScreen.main.bounds.height * 0.44) : 156 }
    var body: some View {
        // 当前句判定用真实播放秒数 + 校准提前量（以前 progress * duration 反推，
        // duration 口径一变就跳，段落跟不上）；clock 20fps 刷新，染色也跟着走
        let now = clock.seconds + p.lyricAdvance
        let lines = p.lyricLines
        let cur = p.currentLyricIndex(now: now)
        Group {
            if lines.isEmpty {
                Text(p.song == nil ? "" : (p.lyricMsg.isEmpty ? "暂无歌词" : p.lyricMsg))
                    .font(.system(size: expanded ? 26 : 19, weight: .bold)).foregroundStyle(.white.opacity(0.5))
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                ScrollViewReader { proxy in
                    ScrollView(.vertical, showsIndicators: false) {
                        LazyVStack(alignment: .leading, spacing: expanded ? 16 : 8) {
                            ForEach(lines) { line in
                                Button { Haptics.tap(); p.seekToLyric(line) } label: {
                                    Group {
                                        if line.id == cur {
                                            // 当前句按句内进度染色：已唱变所选颜色，未唱白色
                                            Text(LyricPaint.attributed(
                                                text: line.text,
                                                fraction: LyricPaint.fraction(
                                                    line: line,
                                                    nextTime: line.id + 1 < lines.count ? lines[line.id + 1].time : nil,
                                                    duration: p.duration, now: now),
                                                hexText: p.lyricColorHex,
                                                fontSize: expanded ? 36 : 24))
                                        } else {
                                            Text(line.text)
                                                .font(.system(size: expanded ? 27 : 19, weight: .bold))
                                                .foregroundStyle(.white.opacity(0.45))
                                        }
                                    }
                                    .blur(radius: line.id == cur ? 0 : 0.8)
                                    .shadow(color: line.id == cur ? .white.opacity(0.6) : .clear, radius: 8)
                                    .multilineTextAlignment(.leading)
                                    // 长句完整换行显示，不截断成一行省略
                                    .lineLimit(nil)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.vertical, 2)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(MomentsPressStyle(scale: 0.995))
                                .id(line.id)
                            }
                        }
                        // 上下留白够首/末句滚到中间完整显示（末句以前贴底被渐变罩淡掉）
                        .padding(.top, expanded ? 160 : 64)
                        .padding(.bottom, expanded ? 200 : 96)
                    }
                    .frame(height: boxHeight)
                    .mask(LinearGradient(colors: [.clear, .black, .black, .clear],
                                         startPoint: .top, endPoint: .bottom))
                    .simultaneousGesture(DragGesture(minimumDistance: 8).onChanged { _ in
                        manualUntil = Date().addingTimeInterval(4)
                    })
                    .onAppear { proxy.scrollTo(max(cur, 0), anchor: .center) }
                    .onChange(of: cur) { _, new in
                        guard new >= 0, Date() > manualUntil else { return }
                        withAnimation(.spring(response: 0.45, dampingFraction: 0.7)) {
                            proxy.scrollTo(new, anchor: .center)
                        }
                    }
                    .onChange(of: lines.count) { _, _ in
                        proxy.scrollTo(max(cur, 0), anchor: .center)
                    }
                }
            }
        }
        // 空状态（加载中/暂无歌词）和歌词列表同高，切歌时布局不跳
        .frame(maxWidth: .infinity, alignment: .topLeading).frame(height: boxHeight).padding(.horizontal, 24)
        .animation(.spring(response: 0.45, dampingFraction: 0.7), value: cur)
    }
}

struct CoverImage: View {
    var img: String; var colors: [String]; var size: CGFloat; var radius: CGFloat = 10
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: radius)
                .fill(LinearGradient(colors: colors.map(hex), startPoint: .topLeading, endPoint: .bottomTrailing))
            if let url = coverURL(img) {
                AsyncImage(url: url) { phase in
                    if let image = phase.image { image.resizable().scaledToFill() } else { Color.clear }
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: radius))
    }
}

struct SongRow: View {
    var song:Song; @ObservedObject var p:Player; var showPlay:Bool = true; var action:()->Void
    var isCurrent: Bool { p.song?.id == song.id }
    var body: some View {
        HStack{
            CoverImage(img: song.img, colors: song.colors, size: 48)
            if showPlay {
                Button {
                    Haptics.tap()
                    if isCurrent { p.toggle() } else { action() }
                } label: {
                    MomentsPlayPauseIcon(playing: isCurrent && p.playing, size: 30,
                                         color: isCurrent ? Color.green : Color.primary)
                }
                .buttonStyle(MomentsPressStyle(scale: 0.86))
            }
            VStack(alignment:.leading){ Text(song.title).font(.headline); Text("\(song.artist) · \(song.platform)").font(.caption).foregroundStyle(.secondary) }
            Spacer()
            Button { Haptics.tap(); p.toggleFav(song) } label: {
                MomentsHeartIcon(active: p.favorites.contains(song.id), size: 17, inactiveColor: .primary)
            }
            .buttonStyle(MomentsPressStyle(scale: 0.82))
        }.contentShape(Rectangle()).onTapGesture{action()}
    }
}

struct LibraryView: View {
    @ObservedObject var p:Player; @Binding var sheet:Sheet?
    @State private var tab=0
    var body: some View {
        NavigationStack{
            VStack{
                HStack(spacing: 14) {
                    MomentsCardButton(title: "我的歌单", icon: "music.note.list") { sheet = .playlists }
                    MomentsCardButton(title: "我的收藏", icon: "heart.fill", iconColor: .pink) { sheet = .favorites }
                }.padding(.horizontal)
                MomentsSegmented(options: [MomentsSegmentOption(value: 0, title: "专辑墙"),
                                           MomentsSegmentOption(value: 1, title: "歌手"),
                                           MomentsSegmentOption(value: 2, title: "曲目")],
                                 selection: $tab)
                    .padding(.horizontal)
                if tab==0{
                    ScrollView{ LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible())],spacing:16){
                        ForEach(p.queue){ s in
                            VStack(alignment:.leading){
                                ZStack {
                                RoundedRectangle(cornerRadius: 18).fill(LinearGradient(colors: s.colors.map(hex), startPoint: .topLeading, endPoint: .bottomTrailing))
                                if let url = coverURL(s.img) {
                                    AsyncImage(url: url) { phase in
                                        if let image = phase.image { image.resizable().scaledToFill() } else { Color.clear }
                                    }
                                }
                            }.frame(height: 150).clipShape(RoundedRectangle(cornerRadius: 18))
                            .overlay(alignment: .bottomTrailing) {
                                Button {
                                    Haptics.tap()
                                    if p.song?.id == s.id { p.toggle() } else { p.playSong(s) }
                                } label: {
                                    MomentsPlayPauseIcon(playing: p.song?.id == s.id && p.playing,
                                                         size: 34, color: .white)
                                        .shadow(color: .black.opacity(0.45), radius: 4, y: 2)
                                }
                                .buttonStyle(MomentsPressStyle(scale: 0.86)).padding(8)
                            }
                                Text(s.album).font(.headline); Text(s.artist).font(.caption).foregroundStyle(.secondary)
                            }.onTapGesture{ Haptics.tap(); p.playSong(s) }
                        } }.padding() }
                } else if tab==1{
                    List(Array(Set(p.queue.map(\.artist))),id:\.self){ a in
                        NavigationLink(a){ List(p.queue.filter{$0.artist==a}){ s in SongRow(song:s,p:p){ p.playSong(s) } }.sheetDismissChevron() }
                    }
                } else {
                    List(p.queue){ s in SongRow(song:s,p:p){ p.playSong(s) } }
                }
            }.navigationTitle("曲库").sheetDismissChevron()
            .overlay{ if p.queue.isEmpty{ Text("还没有歌曲，去「我的歌单」或搜索添加").foregroundStyle(.secondary).padding() } }
        }
    }
}

struct QueueView: View {
    @ObservedObject var p:Player
    @AppStorage("queueSortMode") private var sortModeRaw = SongSortMode.original.rawValue
    @AppStorage("queueSortAscending") private var sortAscending = true
    var body: some View {
        NavigationStack{
            List{
                ForEach(Array(p.queue.enumerated()),id:\.offset){ i,s in
                    HStack{ SongRow(song:s,p:p,showPlay:true){ p.playAt(i) }
                        if i==p.index{ Text("正在播放").font(.caption).foregroundStyle(.green) }
                        else if i==p.index+1{ Text("下一首").font(.caption).foregroundStyle(.secondary) } }
                }.onDelete{ p.queue.remove(atOffsets:$0) }
            }.navigationTitle("待放歌单").sheetDismissChevron()
            .toolbar{
                ToolbarItem(placement: .topBarTrailing) {
                    SongSortMenu(modeRaw: $sortModeRaw, ascending: $sortAscending) { mode, asc in
                        p.sortQueue(mode: mode, ascending: asc)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { Haptics.tap(); p.toggleQueueMode() } label: {
                        Image(systemName: p.shuffle ? "shuffle" : (p.repeatMode == 1 ? "repeat.1" : "repeat"))
                            .foregroundStyle(p.shuffle || p.repeatMode != 0 ? Color.green : Color.secondary)
                            .contentTransition(.symbolEffect(.replace))
                            .symbolEffect(.bounce, value: p.repeatMode + (p.shuffle ? 10 : 0))
                    }
                    .accessibilityLabel(p.shuffle ? "随机播放，点按切循环" : "循环播放，点按切随机")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("清空"){ Haptics.tap(); if let cur = p.song{ p.queue = [cur]; p.index = 0 } else { p.queue = [] } }
                }
            }
        }
    }
}

struct FavoritesView: View {
    @ObservedObject var p:Player
    var body: some View {
        NavigationStack{
            List(p.favSongs){ s in
                SongRow(song:s,p:p){ p.playSong(s, all: p.favSongs, playlistName: "我的收藏") }
            }.navigationTitle("我的收藏").sheetDismissChevron()
            .overlay{ if p.favorites.isEmpty{ Text("还没有收藏，点爱心收藏歌曲").foregroundStyle(.secondary) } }
        }
    }
}

struct Platform: Identifiable {
    var name:String; var url:String; var domain:String; var loginCookies:[String]; var hint:String
    var id:String{name}
}
let platforms:[Platform]=[
    Platform(name:"网易云",url:"https://music.163.com/",domain:"163.com",loginCookies:["MUSIC_U"],hint:"PC 版页面，点右上角登录，扫码或手机号登录"),
    Platform(name:"QQ音乐",url:"https://y.qq.com/",domain:"qq.com",loginCookies:["qqmusic_key","qm_keyst","p_skey"],hint:"PC 版页面，点右上角登录，QQ/微信扫码"),
    Platform(name:"酷狗",url:"https://www.kugou.com/",domain:"kugou.com",loginCookies:["KuGoo","token"],hint:"PC 版页面，右上角点登录"),
    Platform(name:"汽水",url:"https://www.douyin.com/",domain:"douyin.com",loginCookies:["sessionid","sessionid_ss","sid_tt"],hint:"汽水用抖音账号，PC 版抖音页面右上角登录"),
]

// 逐跳收集 Set-Cookie：跳转中间下发的登录 cookie 不丢，并带进下一跳
final class RedirectCookieCollector: NSObject, URLSessionTaskDelegate {
    private var jar: [String: String] = [:]
    private let lock = NSLock()
    init(seed: String) { jar = PlatformAPI.dict(seed) }
    var cookieString: String {
        lock.lock(); defer { lock.unlock() }
        return jar.filter { !$0.value.isEmpty }.map { "\($0.key)=\($0.value)" }.joined(separator: "; ")
    }
    func collect(headers: [String: String], url: URL) {
        let cookies = HTTPCookie.cookies(withResponseHeaderFields: headers, for: url)
        lock.lock()
        for c in cookies where !c.value.isEmpty { jar[c.name] = c.value }
        // HTTPCookie 解析多条合并 Set-Cookie 时可能丢字段，再从原始头兜底抓常见登录名
        if let raw = headers["Set-Cookie"] ?? headers["set-cookie"] {
            for name in ["MUSIC_U", "p_skey", "skey", "qqmusic_key", "qm_keyst",
                         "sessionid", "sessionid_ss", "sid_tt", "sid_guard", "qrsig"] where jar[name] == nil {
                if let r = raw.range(of: name + "=") {
                    let rest = raw[r.upperBound...]
                    let val = rest.split(whereSeparator: { $0 == ";" || $0 == "," }).first.map(String.init) ?? ""
                    if !val.isEmpty { jar[name] = val }
                }
            }
        }
        lock.unlock()
    }
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        var headers: [String: String] = [:]
        for (k, v) in response.allHeaderFields { headers["\(k)"] = "\(v)" }
        if let url = response.url { collect(headers: headers, url: url) }
        var next = request
        let cs = cookieString
        if !cs.isEmpty { next.setValue(cs, forHTTPHeaderField: "Cookie") }
        completionHandler(next)
    }
}

// MARK: - 扫码登录（官方二维码接口轮询；接不通的平台如实提示 + PC 网页登录兜底）
@MainActor final class QRLoginModel: ObservableObject {
    @Published var qrImage: UIImage?
    @Published var status = "二维码加载中…"
    @Published var done = false
    var platform: Platform
    private var pollTask: Task<Void, Never>?
    // 轮询代次：切平台/刷新后旧轮询的迟到结果不许覆盖新页面状态、
    // 更不许把 cookie 存到切过去的平台名下
    private var generation = 0
    private var bgTask: UIBackgroundTaskIdentifier = .invalid
    // 手动检测：点「检测登录状态」立即打断轮询等待、马上查一次（限流退避中也能推进）
    private var manualCheck = false
    func requestManualCheck() {
        manualCheck = true
        if !done { status = "正在检测登录状态…" }
    }
    // 分片等待：手动检测可打断；返回 true 表示被手动打断
    func waitPoll(_ seconds: Double) async -> Bool {
        var left = seconds
        while left > 0 {
            if manualCheck { manualCheck = false; return true }
            let slice = min(left, 0.25)
            try? await Task.sleep(nanoseconds: UInt64(slice * 1_000_000_000))
            left -= slice
        }
        if manualCheck { manualCheck = false; return true }
        return false
    }
    init(_ pf: Platform) { platform = pf }
    func stop() {
        generation += 1
        pollTask?.cancel(); pollTask = nil
        endBackground()
    }
    func start(_ pf: Platform) {
        stop(); platform = pf; qrImage = nil; done = false; status = "二维码加载中…"
        let gen = generation
        // 扫码要切到平台 App 确认，C Music 进后台会被系统挂起、轮询停摆，
        // 确认完回来状态还停在等待/已扫码，看起来像没反应。
        // 开后台任务保轮询继续跑（系统给的时间内），回来即已登录或已更新状态。
        beginBackground()
        pollTask = Task { await run(gen) }
    }
    private func beginBackground() {
        endBackground()
        bgTask = UIApplication.shared.beginBackgroundTask(withName: "qr-login-poll") { [weak self] in
            self?.endBackground()
        }
    }
    private func endBackground() {
        if bgTask != .invalid {
            UIApplication.shared.endBackgroundTask(bgTask)
            bgTask = .invalid
        }
    }
    func alive(_ gen: Int) -> Bool { gen == generation && !Task.isCancelled }
    func makeQR(_ text: String) -> UIImage? {
        let f = CIFilter.qrCodeGenerator()
        f.message = Data(text.utf8); f.correctionLevel = "M"
        guard let out = f.outputImage else { return nil }
        let scaled = out.transformed(by: CGAffineTransform(scaleX: 12, y: 12))
        guard let cg = CIContext().createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: cg)
    }
    func req(_ urlStr: String, referer: String = "", cookie: String = "", method: String = "GET",
             body: String = "", ua: String = "", headers: [String: String] = [:]) async -> (Data, [String: String], String) {
        guard let url = URL(string: urlStr) else { return (Data(), [:], "") }
        var r = URLRequest(url: url); r.timeoutInterval = 15; r.httpMethod = method
        if !body.isEmpty { r.httpBody = Data(body.utf8) }
        r.setValue(ua.isEmpty ? PlatformAPI.desktopUA : ua, forHTTPHeaderField: "User-Agent")
        if !referer.isEmpty { r.setValue(referer, forHTTPHeaderField: "Referer") }
        if !cookie.isEmpty { r.setValue(cookie, forHTTPHeaderField: "Cookie") }
        for (k, v) in headers { r.setValue(v, forHTTPHeaderField: k) }
        let cfg = URLSessionConfiguration.ephemeral
        cfg.httpShouldSetCookies = false; cfg.httpCookieAcceptPolicy = .never
        // 登录 cookie 常下发在跳转链中间一跳（如 QQ check_sig 的 302），
        // URLSession 自动跟跳转只回最后一跳的头，中间的 Set-Cookie 全丢，
        // 扫码成功也换不到 cookie。用 delegate 逐跳收集并带进下一跳请求。
        let collector = RedirectCookieCollector(seed: cookie)
        let session = URLSession(configuration: cfg, delegate: collector, delegateQueue: nil)
        guard let (data, resp) = try? await session.data(for: r),
              let http = resp as? HTTPURLResponse else {
            session.finishTasksAndInvalidate()
            return (Data(), [:], collector.cookieString)
        }
        var headers: [String: String] = [:]
        for (k, v) in http.allHeaderFields { headers["\(k)"] = "\(v)" }
        collector.collect(headers: headers, url: url)
        session.finishTasksAndInvalidate()
        return (data, headers, collector.cookieString)
    }
    func json(_ data: Data) -> [String: Any] {
        (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
    }
    func saveLogin(_ cookie: String, gen: Int? = nil) {
        if let gen = gen, !alive(gen) { return }
        endBackground()
        let old = PlatformAPI.cookie(platform.name)
        var merged = PlatformAPI.dict(old)
        for (k, v) in PlatformAPI.dict(cookie) { merged[k] = v }
        UserDefaults.standard.set(merged.map { "\($0.key)=\($0.value)" }.joined(separator: "; "), forKey: "cookie_\(platform.name)")
        UserDefaults.standard.set(true, forKey: "login_\(platform.name)")
        AccountAvatar.markLoggedIn(platform.name)
        status = "登录成功"; done = true
    }
    func run(_ gen: Int) async {
        switch platform.name {
        case "网易云": await wyQR(gen)
        case "QQ音乐": await qqQR(gen)
        case "酷狗": await kgQR(gen)
        default: await sodaQR(gen)
        }
        if alive(gen) { endBackground() }
    }
    // base64 二维码图（可能带 data: 前缀）
    func qrImageFromBase64(_ raw: String) -> UIImage? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let i = s.range(of: "base64,") { s = String(s[i.upperBound...]) }
        guard !s.isEmpty, let d = Data(base64Encoded: s) else { return nil }
        return UIImage(data: d)
    }
    // 网易云：login/qrcode/unikey -> 轮询 client/login，803 成功带 MUSIC_U
    func wyQR(_ gen: Int) async {
        let (data, _, seedCookie) = await req("https://music.163.com/api/login/qrcode/unikey?type=1", referer: "https://music.163.com/")
        guard alive(gen) else { return }
        let unikey = PlatformAPI.str(json(data)["unikey"])
        guard !unikey.isEmpty else { status = "二维码获取失败，点刷新二维码重试"; return }
        qrImage = makeQR("https://music.163.com/login?codekey=\(unikey)")
        status = "等待扫码"
        // 取码时下发的 NMTID 带进轮询；轮询给足 5 分钟（截图扫码+切 App 确认
        // 常超过原来的 2 分钟，轮询先停了确认完就没反应）
        var jar = PlatformAPI.dict(seedCookie)
        var scanned = false
        var successNoCookie = 0
        for _ in 0..<200 {
            if !alive(gen) { return }
            _ = await waitPoll(1.5)
            if !alive(gen) { return }
            let cookieIn = jar.map { "\($0.key)=\($0.value)" }.joined(separator: "; ")
            let (d, _, cookie) = await req("https://music.163.com/api/login/qrcode/client/login?type=1&key=\(unikey)&csrf_token=", referer: "https://music.163.com/", cookie: cookieIn)
            if !alive(gen) { return }
            for (k, v) in PlatformAPI.dict(cookie) { jar[k] = v }
            let obj = json(d)
            // 803 的 cookie 有时在响应体 cookie 字段里，不只在 Set-Cookie 头
            for (k, v) in PlatformAPI.dict(PlatformAPI.str(obj["cookie"])) { jar[k] = v }
            switch PlatformAPI.int(obj["code"]) {
            case 803:
                if !(jar["MUSIC_U"] ?? "").isEmpty {
                    saveLogin(jar.map { "\($0.key)=\($0.value)" }.joined(separator: "; "), gen: gen)
                    return
                }
                // 已确认但 cookie 还没下发：继续轮询几轮拿，不直接判失败
                successNoCookie += 1
                status = "已确认登录，正在获取登录信息…"
                if successNoCookie > 6 { status = "扫码成功但没拿到 cookie，刷新重试"; return }
            case 802:
                scanned = true
                status = "已扫码，在手机上确认登录"
            case 800: status = "二维码过期，点刷新二维码"; return
            default:
                // 网络抖动/空响应不许把已扫码状态打回等待扫码
                if !scanned { status = "等待扫码" }
            }
        }
        status = "二维码过期，点刷新二维码"
    }
    // QQ：ptlogin 二维码（ptqrshow 图片 + qrsig，ptqrlogin 轮询，成功后换 cookie）
    func hash33(_ s: String) -> Int {
        // ptqrtoken 算法：JS 里 (e << 5) 是 32 位截断；Swift 普通 Int 运算
        // 第 13 个字符就溢出崩溃，必须用 Int32 wrapping 运算
        var e: Int32 = 0
        for c in s.utf16 { e = e &* 33 &+ Int32(c) }
        return Int(e & 0x7fffffff)
    }
    func qqQR(_ gen: Int) async {
        let t = String(format: "%.17f", Double.random(in: 0..<1))
        let show = "https://ssl.ptlogin2.qq.com/ptqrshow?appid=716027609&e=2&l=M&s=3&d=72&v=4&t=\(t)&daid=383&pt_3rd_aid=100497308"
        let (data, _, cookie) = await req(show, referer: "https://y.qq.com/")
        guard alive(gen) else { return }
        guard let img = UIImage(data: data) else { status = "二维码获取失败，点刷新或用 PC 网页登录"; return }
        qrImage = img; status = "等待扫码"
        let qrsig = PlatformAPI.dict(cookie)["qrsig"] ?? ""
        guard !qrsig.isEmpty else { status = "没拿到 qrsig，用 PC 网页登录"; return }
        let token = hash33(qrsig)
        var scanned = false
        for _ in 0..<200 {
            if !alive(gen) { return }
            _ = await waitPoll(1.5)
            if !alive(gen) { return }
            let ms = Int(Date().timeIntervalSince1970 * 1000)
            let url = "https://ssl.ptlogin2.qq.com/ptqrlogin?u1=https%3A%2F%2Fy.qq.com%2F&ptqrtoken=\(token)&ptredirect=0&h=1&t=1&g=1&from_ui=1&ptlang=2052&action=0-0-\(ms)&js_ver=24082715&js_type=1&login_sig=&pt_uistyle=40&aid=716027609&daid=383&pt_3rd_aid=100497308&"
            // ptqrlogin 成功那一跳本身就下发 skey/p_skey 等 cookie，原来丢掉了
            let (d, _, pollCookie) = await req(url, referer: "https://y.qq.com/", cookie: "qrsig=\(qrsig)")
            if !alive(gen) { return }
            let text = String(data: d, encoding: .utf8) ?? ""
            if text.contains("二维码未失效") { if !scanned { status = "等待扫码" }; continue }
            if text.contains("二维码认证中") { scanned = true; status = "已扫码，在手机上确认登录"; continue }
            if text.contains("二维码已失效") { status = "二维码过期，点刷新二维码"; return }
            if text.contains("登录成功") {
                // 提取 check_sig 跳转地址，换取登录 cookie
                var target = ""
                if let a = text.range(of: "https://"), let b = text[a.lowerBound...].firstIndex(of: "'") {
                    target = String(text[a.lowerBound..<b])
                }
                // check_sig 跳转链逐跳收集 cookie（req 的 delegate 已处理），
                // 再带全部 cookie 访问 y.qq.com 换 qqmusic_key
                var jar = PlatformAPI.dict(cookie)
                for (k, v) in PlatformAPI.dict(pollCookie) { jar[k] = v }
                status = "已确认登录，正在获取登录信息…"
                if !target.isEmpty {
                    let (_, _, c2) = await req(target, referer: "https://y.qq.com/",
                        cookie: jar.map { "\($0.key)=\($0.value)" }.joined(separator: "; "))
                    for (k, v) in PlatformAPI.dict(c2) { jar[k] = v }
                }
                if !alive(gen) { return }
                let (_, _, c3) = await req("https://y.qq.com/n/ryqq/profile", referer: "https://y.qq.com/",
                    cookie: jar.map { "\($0.key)=\($0.value)" }.joined(separator: "; "))
                for (k, v) in PlatformAPI.dict(c3) { jar[k] = v }
                if !alive(gen) { return }
                let all = jar.map { "\($0.key)=\($0.value)" }.joined(separator: "; ")
                if !(jar["p_skey"] ?? "").isEmpty || !(jar["qqmusic_key"] ?? "").isEmpty
                    || !(jar["qm_keyst"] ?? "").isEmpty || !(jar["skey"] ?? "").isEmpty {
                    saveLogin(all, gen: gen)
                } else {
                    status = "扫码成功但没换到 QQ音乐 cookie，用 PC 网页登录兜底"
                }
                return
            }
            if !scanned { status = "等待扫码" }
        }
        status = "二维码过期，点刷新二维码"
    }
    // 汽水：api.qishui.com passport 二维码（get_qrcode 取码，check_qrconnect 轮询，
    // 成功下发 sessionid 等 cookie）。实测取码+等待状态通；扫码后若触发短信验证（MFA）
    // 本版不走验证流程，如实提示用 PC 网页登录。
    func sodaQR(_ gen: Int) async {
        // 参数对齐实测可用的精简版：多带 device 参数和假 bd-ticket-guard 头
        // 会在扫码确认后触发 error_code=7 限流，卡在「接口冷却中」登不进去。
        let ua = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120 Safari/537.36"
        func enc(_ pairs: [(String, String)]) -> String {
            pairs.map { "\($0.0)=\(PlatformAPI.q($0.1))" }.joined(separator: "&")
        }
        let createURL = "https://api.qishui.com/passport/web/get_qrcode/?" + enc([
            ("passport_jssdk_version", "2.4.13"), ("passport_jssdk_type", "normal"),
            ("is_from_ttaccountsdk", "1"), ("aid", "386088"),
            ("next", "https://api.qishui.com"), ("need_logo", "false"),
            ("need_short_url", "false"), ("is_new_login", "1")])
        let (data, _, cookie0) = await req(createURL, ua: ua, headers: ["Accept": "application/json, text/javascript"])
        guard alive(gen) else { return }
        let obj = json(data)
        let d = obj["data"] as? [String: Any] ?? [:]
        let token = PlatformAPI.str(d["token"])
        guard !token.isEmpty else {
            status = "二维码获取失败（\(PlatformAPI.str(obj["message"]))），点刷新二维码或用 PC 网页登录"
            return
        }
        qrImage = qrImageFromBase64(PlatformAPI.str(d["qrcode"]))
            ?? makeQR(PlatformAPI.str(d["qrcode_index_url"]).isEmpty
                ? "https://bff-pc.qishui.com/light/invoke/scan_login?token=\(token)&os=Windows&computer_name=C%20Music"
                : PlatformAPI.str(d["qrcode_index_url"]))
        status = "等待扫码"
        // 请求只带取码时下发的固定 cookie（对照可用实现）：把每轮响应 cookie
        // 累积回带会让请求指纹每轮都变、cookie 头越滚越大，更容易触发限流。
        // 登录 cookie 单独收集在 cookies 里判定/保存，不回带进轮询请求。
        let fixedCookie = cookie0
        var cookies = PlatformAPI.dict(cookie0)
        let checkURL = "https://api.qishui.com/passport/web/check_qrconnect/?" + enc([
            ("passport_jssdk_version", "2.4.13"), ("passport_jssdk_type", "normal"),
            ("is_from_ttaccountsdk", "1"), ("aid", "386088"), ("iid", "27960026095955")])
        let form = enc([("need_logo", "false"), ("need_short_url", "false"), ("is_frontier", "true"),
                        ("token", token), ("is_new_login", "1"), ("next", "https://api.qishui.com")])
        let headers = ["Accept": "application/json, text/javascript",
                       "Content-Type": "application/x-www-form-urlencoded"]
        // 二维码有效期约 300 秒；按截止时间轮询，限流退避不丢已扫码/已确认状态
        let expire = PlatformAPI.int(d["expire_time"])
        let deadline = expire > 0 ? Date(timeIntervalSince1970: TimeInterval(expire)) : Date().addingTimeInterval(300)
        var confirmed = false
        var scanned = false
        // 轮询降频：1.5 秒一轮太密，确认前后连打触发 error_code=7 限流，
        // 限流后状态停在已扫码、cookie 永远拿不到。改 3 秒一轮 + 随机抖动，
        // 限流时退避拉长等窗口过去（手动检测可打断立即查）。
        var interval = 3.0
        var scannedAt: Date? = nil
        while Date() < deadline {
            if !alive(gen) { return }
            _ = await waitPoll(interval + Double.random(in: 0...0.8))
            if !alive(gen) { return }
            let (cd, respHeaders, cc) = await req(checkURL, cookie: fixedCookie, method: "POST", body: form, ua: ua, headers: headers)
            for (k, v) in PlatformAPI.dict(cc) { cookies[k] = v }
            // HTTPCookie 解析可能丢多条 Set-Cookie 里的 sessionid，再从原始头兜底抓
            if let raw = respHeaders["Set-Cookie"] ?? respHeaders["set-cookie"] {
                for name in ["sessionid", "sessionid_ss", "sid_tt", "sid_guard"] where cookies[name] == nil {
                    if let r = raw.range(of: name + "=") {
                        let rest = raw[r.upperBound...]
                        let val = rest.split(whereSeparator: { $0 == ";" || $0 == "," }).first.map(String.init) ?? ""
                        if !val.isEmpty { cookies[name] = val }
                    }
                }
            }
            if cookies["sessionid"] != nil || cookies["sessionid_ss"] != nil
                || cookies["sid_tt"] != nil || cookies["sid_guard"] != nil {
                saveLogin(cookies.map { "\($0.key)=\($0.value)" }.joined(separator: "; "), gen: gen)
                return
            }
            let co = json(cd)
            let cdata = co["data"] as? [String: Any] ?? [:]
            let errCode = PlatformAPI.int(cdata["error_code"])
            let st = PlatformAPI.str(cdata["status"])
            if st == "scanned" { scanned = true; if scannedAt == nil { scannedAt = Date() } }
            if st == "confirmed" { scanned = true; confirmed = true }
            // 确认后 cookie 也可能在响应体里，或要跟 redirect_url 才下发
            for name in ["sessionid", "sessionid_ss", "sid_tt", "sid_guard"] {
                let v = PlatformAPI.str(cdata[name])
                if !v.isEmpty { cookies[name] = v }
            }
            if confirmed && cookies["sessionid"] == nil && cookies["sessionid_ss"] == nil {
                let redirect = PlatformAPI.str(cdata["redirect_url"]).isEmpty
                    ? PlatformAPI.str(cdata["next"]) : PlatformAPI.str(cdata["redirect_url"])
                if redirect.hasPrefix("http") {
                    let cookieStr2 = cookies.map { "\($0.key)=\($0.value)" }.joined(separator: "; ")
                    let (_, _, rc) = await req(redirect, cookie: cookieStr2, ua: ua)
                    for (k, v) in PlatformAPI.dict(rc) { cookies[k] = v }
                }
            }
            if cookies["sessionid"] != nil || cookies["sessionid_ss"] != nil
                || cookies["sid_tt"] != nil || cookies["sid_guard"] != nil {
                saveLogin(cookies.map { "\($0.key)=\($0.value)" }.joined(separator: "; "), gen: gen)
                return
            }
            if errCode == 7 {
                // 限流：退避拉长（6s→12s→20s→30s 封顶）等限流窗口过去，
                // 状态文案保留进度不回退；点「检测登录状态」可立即重试一次
                interval = min(interval * 2, 30)
                status = confirmed ? "已扫码确认，等待登录结果（接口限流，自动重试）"
                    : scanned ? "已扫码，请在手机上确认登录（接口限流，自动重试）"
                    : "等待扫码（接口限流，自动重试）"
                continue
            }
            interval = 3.0
            if PlatformAPI.str(cdata["account_flow"]) == "verify" || errCode == 2046 {
                status = "已扫码，但汽水要求短信验证，本版走不了。用下面 PC 网页登录完成。"
                return
            }
            switch st {
            case "scanned": status = (scannedAt != nil && Date().timeIntervalSince(scannedAt!) > 20) ? "已扫码未确认：请用抖音 App 扫码确认（汽水 App 确认无效），或刷新二维码" : "已扫码，请在抖音 App 上确认登录"
            case "confirmed": status = "已扫码确认，等待登录结果"
            case "expired": status = "二维码过期，点刷新二维码"; return
            case "error", "failed":
                let msg = PlatformAPI.str(cdata["description"]).isEmpty ? PlatformAPI.str(co["message"]) : PlatformAPI.str(cdata["description"])
                status = "扫码登录失败：\(msg)（code=\(errCode)），刷新重试或用 PC 网页登录"
                return
            default:
                if errCode != 0 && !confirmed && !scanned {
                    status = "扫码登录失败（code=\(errCode)），刷新重试或用 PC 网页登录"
                    return
                }
                if !scanned { status = "等待扫码" }
            }
        }
        status = "二维码过期，点刷新二维码"
    }
    // 酷狗：login-user.kugou.com v2/qrcode 取码，get_userinfo_qrcode 轮询，
    // Lite 客户端签名（md5）。实测取码+等待状态通；成功拿 token+userid 存 cookie。
    // 设备注册（dfid）未做，歌单走 token 时 dfid 用 "-"，不通再补。
    func kgMid(_ guid: String) -> String {
        // mid = md5(guid) 的大整数十进制串
        var digits: [Int] = [0]
        for byte in Insecure.MD5.hash(data: Data(guid.utf8)) {
            var carry = Int(byte)
            for i in digits.indices {
                let v = digits[i] * 256 + carry
                digits[i] = v % 10
                carry = v / 10
            }
            while carry > 0 { digits.append(carry % 10); carry /= 10 }
        }
        return digits.reversed().map(String.init).joined()
    }
    func kgQR(_ gen: Int) async {
        let guid = UUID().uuidString.lowercased()
        let mid = kgMid(guid)
        let chars = Array("1234567890ABCDEFGHIJKLMNOPQRSTUVWXYZ")
        func randStr(_ n: Int) -> String { String((0..<n).map { _ in chars[Int.random(in: 0..<chars.count)] }) }
        let device: [String: String] = ["KUGOU_API_GUID": guid, "KUGOU_API_MID": mid,
                                        "KUGOU_API_MAC": randStr(12), "KUGOU_API_DEV": randStr(16)]
        let cookieStr = device.map { "\($0.key)=\($0.value)" }.joined(separator: "; ")
        func kgGet(_ path: String, _ params: [String: String]) async -> [String: Any] {
            let ts = String(Int(Date().timeIntervalSince1970))
            var p: [String: String] = ["dfid": "-", "mid": mid, "uuid": "-", "appid": "3116",
                                       "clientver": "11440", "clienttime": ts]
            for (k, v) in params { p[k] = v }
            let pairs = p.keys.sorted().map { "\($0)=\(p[$0] ?? "")" }.joined()
            let key = "NVPh5oo715z5DIWAeQlhMDsWXXQV4hwt"
            p["signature"] = PlatformAPI.md5(key + pairs + key)
            let qs = p.keys.sorted().map { "\(PlatformAPI.q($0))=\(PlatformAPI.q(p[$0] ?? ""))" }.joined(separator: "&")
            let (data, _, _) = await req("https://login-user.kugou.com\(path)?\(qs)", cookie: cookieStr,
                ua: "Android15-1070-11083-46-0-DiscoveryDRADProtocol-wifi",
                headers: ["dfid": "-", "clienttime": ts, "mid": mid, "kg-rc": "1",
                          "kg-thash": "5d816a0", "kg-rec": "1", "kg-rf": "B9EDA08A64250DEFFBCADDEE00F8F25F"])
            return json(data)
        }
        let created = await kgGet("/v2/qrcode", ["appid": "1001", "type": "1", "plat": "4",
            "qrcode_txt": "https://h5.kugou.com/apps/loginQRCode/html/index.html?appid=3116&", "srcappid": "2919"])
        guard alive(gen) else { return }
        let cdata = created["data"] as? [String: Any] ?? [:]
        let key = PlatformAPI.str(cdata["qrcode"])
        guard !key.isEmpty else {
            status = "二维码获取失败（error_code=\(PlatformAPI.int(created["error_code"]))），点刷新二维码或用 PC 网页登录"
            return
        }
        qrImage = qrImageFromBase64(PlatformAPI.str(cdata["qrcode_img"]))
            ?? makeQR("https://h5.kugou.com/apps/loginQRCode/html/index.html?qrcode=\(PlatformAPI.q(key))")
        status = "等待扫码"
        var scanned = false
        var successNoToken = 0
        for _ in 0..<200 {
            if !alive(gen) { return }
            _ = await waitPoll(1.5)
            if !alive(gen) { return }
            let obj = await kgGet("/v2/get_userinfo_qrcode",
                                  ["plat": "4", "appid": "3116", "srcappid": "2919", "qrcode": key])
            if !alive(gen) { return }
            let d = obj["data"] as? [String: Any] ?? [:]
            // token/userid 字段位置各版本不一：data 直下或 data.info 里都找
            let info = d["info"] as? [String: Any] ?? [:]
            let token = PlatformAPI.str(d["token"]).isEmpty ? PlatformAPI.str(info["token"]) : PlatformAPI.str(d["token"])
            let useridRaw = PlatformAPI.str(d["userid"]).isEmpty ? PlatformAPI.str(d["user_id"]) : PlatformAPI.str(d["userid"])
            let userid = useridRaw.isEmpty ? PlatformAPI.str(info["userid"]) : useridRaw
            switch PlatformAPI.int(d["status"]) {
            case 4:
                guard !token.isEmpty, !userid.isEmpty, userid != "0" else {
                    // 已确认但 token 还没下发：继续轮询几轮，不直接判失败
                    successNoToken += 1
                    status = "已确认登录，正在获取登录信息…"
                    if successNoToken > 6 { status = "扫码成功但没拿到 token，刷新重试或用 PC 网页登录"; return }
                    continue
                }
                var all = device
                all["token"] = token; all["userid"] = userid
                saveLogin(all.map { "\($0.key)=\($0.value)" }.joined(separator: "; "), gen: gen)
                return
            case 2, 3:
                scanned = true
                status = "已扫码，请在手机上确认登录"
            case -1, 5, 6: status = "二维码过期，点刷新二维码"; return
            case 0, 1: if !scanned { status = "等待扫码" }
            default:
                // 未知状态不直接判死：带 token 就按成功存，没有就继续轮询到过期
                if !token.isEmpty, !userid.isEmpty, userid != "0" {
                    var all = device
                    all["token"] = token; all["userid"] = userid
                    saveLogin(all.map { "\($0.key)=\($0.value)" }.joined(separator: "; "), gen: gen)
                    return
                }
                if !scanned { status = "等待扫码" }
            }
        }
        status = "二维码过期，点刷新二维码"
    }
    // 短信验证码：网易云官方接口；其他平台未接通如实提示
    func sendSMS(phone: String) async -> String {
        guard platform.name == "网易云" else { return "\(platform.name)短信登录暂未接通，用扫码或 PC 网页登录" }
        let (data, _, _) = await req("https://music.163.com/api/sms/captcha/sent?cellphone=\(phone)", referer: "https://music.163.com/")
        return PlatformAPI.int(json(data)["code"]) == 200 ? "验证码已发送" : "发送失败：\(PlatformAPI.str(json(data)["message"]))"
    }
    func loginSMS(phone: String, code: String) async -> String {
        guard platform.name == "网易云" else { return "\(platform.name)短信登录暂未接通，用扫码或 PC 网页登录" }
        let (data, _, cookie) = await req("https://music.163.com/api/login/cellphone?phone=\(phone)&captcha=\(code)&countrycode=86", referer: "https://music.163.com/")
        if PlatformAPI.int(json(data)["code"]) == 200, cookie.contains("MUSIC_U") {
            saveLogin(cookie); return "登录成功"
        }
        return "登录失败：\(PlatformAPI.str(json(data)["msg"] ?? json(data)["message"]))"
    }
}

// 登录头像：存各平台头像 URL，右上角显示最近登录的（没有则第一个已登录的）
enum AccountAvatar {
    static func markLoggedIn(_ platform: String) {
        let defaults = UserDefaults.standard
        let already = defaults.string(forKey: "lastLoginPlatform") == platform
            && !(defaults.string(forKey: "avatar_\(platform)") ?? "").isEmpty
        defaults.set(platform, forKey: "lastLoginPlatform")
        recompute()
        if already { return }
        Task { @MainActor in
            let url = await PlatformAPI.fetchAvatar(platform)
            if !url.isEmpty {
                defaults.set(url, forKey: "avatar_\(platform)")
                recompute()
            }
        }
    }
    static func clear(_ platform: String) {
        UserDefaults.standard.removeObject(forKey: "avatar_\(platform)")
        recompute()
    }
    static func recompute() {
        let defaults = UserDefaults.standard
        var order: [String] = []
        if let last = defaults.string(forKey: "lastLoginPlatform") { order.append(last) }
        for pf in platforms where !order.contains(pf.name) { order.append(pf.name) }
        for name in order where defaults.bool(forKey: "login_\(name)") {
            let url = defaults.string(forKey: "avatar_\(name)") ?? ""
            if !url.isEmpty { defaults.set(url, forKey: "currentAvatarURL"); return }
        }
        defaults.set("", forKey: "currentAvatarURL")
    }
    // 已登录但还没头像的平台补拉（老版本已登录的账号）
    static func refreshMissing() {
        recompute()
        for pf in platforms where UserDefaults.standard.bool(forKey: "login_\(pf.name)") {
            if (UserDefaults.standard.string(forKey: "avatar_\(pf.name)") ?? "").isEmpty {
                Task { @MainActor in
                    let url = await PlatformAPI.fetchAvatar(pf.name)
                    if !url.isEmpty {
                        UserDefaults.standard.set(url, forKey: "avatar_\(pf.name)")
                        recompute()
                    }
                }
            }
        }
    }
}

struct AccountView: View {
    @State private var selected = "汽水"
    @State private var mode = 0
    @State private var phone = ""
    @State private var code = ""
    @State private var smsMsg = ""
    @State private var webPlatform: Platform?
    @State private var refresh = 0
    @StateObject private var qr = QRLoginModel(platforms[3])
    @ObservedObject private var player = Player.shared
    @Environment(\.dismiss) var dismiss
    var platform: Platform { platforms.first { $0.name == selected } ?? platforms[0] }
    func icon(_ name: String) -> (String, Color) {
        switch name {
        case "汽水": return ("music.note", .red)
        case "网易云": return ("cloud.fill", .red)
        case "QQ音乐": return ("q.circle.fill", .green)
        default: return ("dog.fill", .blue)
        }
    }
    var body: some View {
        let _ = refresh
        ZStack {
            Color(white: 0.07).ignoresSafeArea()
            ScrollView {
                VStack(spacing: 22) {
                    Text("添加音乐平台账号").font(.system(size: 26, weight: .bold)).foregroundStyle(.white)
                        .padding(.top, 36)
                    // 累计听歌时长置顶（本地统计真出声的播放时间）
                    HStack(spacing: 10) {
                        Image(systemName: "clock.fill").foregroundStyle(.green)
                        Text("累计听歌时长").foregroundStyle(.white)
                        Spacer()
                        Text(Player.listenTimeText(player.totalListenDisplay))
                            .font(.system(size: 17, weight: .semibold)).foregroundStyle(.green)
                    }
                    .padding(.horizontal, 16).padding(.vertical, 14)
                    .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 16))
                    .padding(.horizontal, 20)
                    HStack(spacing: 10) {
                        ForEach(platforms) { pf in
                            let on = pf.name == selected
                            Button {
                                selected = pf.name
                                if mode == 0 { qr.start(pf) }
                            } label: {
                                VStack(spacing: 6) {
                                    Image(systemName: icon(pf.name).0).font(.system(size: 24))
                                        .symbolEffect(.bounce, value: on)
                                    Text(pf.name).font(.system(size: 14, weight: .semibold))
                                    Text(isLoggedIn(pf) ? "已登录" : "未登录").font(.caption2)
                                        .foregroundStyle(isLoggedIn(pf) ? .green : .gray)
                                }
                                .frame(maxWidth: .infinity).padding(.vertical, 14)
                                .foregroundStyle(on ? icon(pf.name).1 : .gray)
                                .background(on ? icon(pf.name).1.opacity(0.16) : Color.white.opacity(0.05),
                                            in: RoundedRectangle(cornerRadius: 16))
                                .overlay(RoundedRectangle(cornerRadius: 16)
                                    .stroke(on ? icon(pf.name).1.opacity(0.55) : Color.clear, lineWidth: 1.5))
                                .scaleEffect(on ? 1.03 : 1)
                            }.buttonStyle(SpringButton())
                        }
                    }.padding(.horizontal, 20)
                    .animation(.spring(response: 0.38, dampingFraction: 0.65), value: selected)
                    MomentsSegmented(options: [MomentsSegmentOption(value: 0, title: "扫码"),
                                               MomentsSegmentOption(value: 1, title: "短信验证码")],
                                     selection: $mode, dark: true)
                        .padding(.horizontal, 20)
                    .onChange(of: mode) { _, m in
                        if m == 0 { qr.start(platform) } else { qr.stop() }
                    }
                    if mode == 0 {
                        Text(selected == "汽水" ? "请使用已登录的抖音 App 扫码并确认登录（汽水 App 扫码无法完成确认）" : "请使用已登录的\(selected) App 扫码并确认登录")
                            .font(.subheadline).foregroundStyle(.gray)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.horizontal, 24)
                        ZStack {
                            RoundedRectangle(cornerRadius: 24).fill(.white)
                                .frame(width: 252, height: 252)
                            if let img = qr.qrImage {
                                Image(uiImage: img).resizable().interpolation(.none)
                                    .frame(width: 224, height: 224)
                                    .transition(.scale(scale: 0.92).combined(with: .opacity))
                            } else {
                                VStack(spacing: 10) {
                                    Image(systemName: "qrcode").font(.system(size: 54)).foregroundStyle(.gray)
                                        .symbolEffect(.pulse, isActive: true)
                                    Text("二维码加载中…").foregroundStyle(.gray)
                                }
                            }
                        }
                        Text(qr.status).foregroundStyle(qr.done ? .green : .gray)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.horizontal, 24)
                        Button("检测登录状态") { Haptics.tap(); qr.requestManualCheck() }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 22).padding(.vertical, 10)
                            .background(Color.white.opacity(0.12), in: Capsule())
                            .buttonStyle(MomentsPressStyle())
                        Button { Haptics.tap(); qr.start(platform) } label: {
                            HStack(spacing: 5) {
                                MomentsRefreshIcon(spinning: qr.qrImage == nil && !qr.done, size: 13)
                                Text("刷新二维码")
                            }
                        }
                        .foregroundStyle(.red)
                        .buttonStyle(MomentsPressStyle())
                    } else {
                        VStack(spacing: 14) {
                            TextField("手机号", text: $phone).keyboardType(.phonePad)
                                .padding().background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
                                .foregroundStyle(.white)
                            HStack(spacing: 12) {
                                TextField("验证码", text: $code).keyboardType(.numberPad)
                                    .padding().background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
                                    .foregroundStyle(.white)
                                Button("发送验证码") {
                                    Haptics.tap()
                                    Task { smsMsg = await qr.sendSMS(phone: phone) }
                                }.foregroundStyle(.red).buttonStyle(MomentsPressStyle())
                            }
                            Button("登录") {
                                Haptics.tap()
                                Task {
                                    smsMsg = await qr.loginSMS(phone: phone, code: code)
                                    refresh += 1
                                }
                            }.bold().foregroundStyle(.white).buttonStyle(MomentsPressStyle())
                            if !smsMsg.isEmpty { Text(smsMsg).font(.caption).foregroundStyle(.gray) }
                        }.padding(.horizontal, 20)
                    }
                    Button("PC 网页登录（兜底）") { Haptics.tap(); webPlatform = platform }
                        .foregroundStyle(.gray).buttonStyle(MomentsPressStyle())
                    if isLoggedIn(platform) {
                        Button("退出\(selected)登录") { Haptics.tap(); logout(platform) }
                            .foregroundStyle(.red).buttonStyle(MomentsPressStyle())
                    }
                    Button("取消") { Haptics.tap(); qr.stop(); dismiss() }
                        .foregroundStyle(.gray).buttonStyle(MomentsPressStyle())
                        .padding(.bottom, 30)
                }
            }
        }
        .onAppear {
            // 只在还没有二维码时启动：从 PC 网页登录 sheet 返回等场景
            // onAppear 会再触发，无条件 start 会把已登录/已扫码状态清掉重来
            if mode == 0, qr.qrImage == nil, !qr.done { qr.start(platform) }
        }
        .onDisappear { qr.stop() }
        .onChange(of: qr.done) { _, d in if d { refresh += 1 } }
        .sheet(item: $webPlatform, onDismiss: { refresh += 1 }) { pf in WebLoginView(platform: pf) }
    }
    func isLoggedIn(_ pf: Platform) -> Bool { UserDefaults.standard.bool(forKey: "login_\(pf.name)") }
    func logout(_ pf: Platform) {
        UserDefaults.standard.removeObject(forKey: "login_\(pf.name)")
        UserDefaults.standard.removeObject(forKey: "cookie_\(pf.name)")
        AccountAvatar.clear(pf.name)
        let store = WKWebsiteDataStore.default().httpCookieStore
        store.getAllCookies { cookies in
            for c in cookies where c.domain.contains(pf.domain) { store.delete(c) }
        }
        refresh += 1
    }
}

final class LoginModel: NSObject, ObservableObject, WKNavigationDelegate {
    let platform:Platform
    weak var webView:WKWebView?
    @Published var msg:String
    init(_ pf:Platform){ platform=pf; msg=pf.hint }
    func webView(_ w:WKWebView,didFinish nav:WKNavigation!){
        DispatchQueue.main.asyncAfter(deadline:.now()+1){ self.check(auto:true) }
    }
    func webView(_ w:WKWebView,didFail nav:WKNavigation!,withError e:Error){
        msg="页面加载失败：\(e.localizedDescription)，检查网络后下拉重试"
    }
    func check(auto:Bool=false){
        WKWebsiteDataStore.default().httpCookieStore.getAllCookies{ [weak self] cookies in
            guard let self else{return}
            let mine=cookies.filter{ $0.domain.contains(self.platform.domain) && !$0.value.isEmpty }
            let hit=mine.contains{ self.platform.loginCookies.contains($0.name) }
            DispatchQueue.main.async{
                if hit{
                    let str=mine.map{"\($0.name)=\($0.value)"}.joined(separator:"; ")
                    UserDefaults.standard.set(str,forKey:"cookie_\(self.platform.name)")
                    UserDefaults.standard.set(true,forKey:"login_\(self.platform.name)")
                    AccountAvatar.markLoggedIn(self.platform.name)
                    self.msg="已检测到登录，cookie 已存本地（\(mine.count) 个）。点完成返回。"
                } else if !auto{
                    self.msg="还没检测到登录 cookie。请先在页面里完成登录，再点「检测登录状态」。"
                }
            }
        }
    }
}

struct WebLoginView: View {
    @State private var refreshSpin = 0
    @StateObject var model:LoginModel
    @Environment(\.dismiss) var dismiss
    init(platform:Platform){ _model=StateObject(wrappedValue:LoginModel(platform)) }
    var body: some View {
        NavigationStack{
            VStack(spacing:0){
                WebViewBox(model:model)
                Text(model.msg).font(.caption).foregroundStyle(.secondary)
                    .frame(maxWidth:.infinity,alignment:.leading).padding(10)
                HStack(spacing: 14) {
                    Button {
                        Haptics.tap()
                        refreshSpin += 1
                        model.webView?.reload()
                    } label: {
                        HStack(spacing: 5) {
                            MomentsRefreshIcon(trigger: refreshSpin, size: 13)
                            Text("刷新")
                        }
                    }
                    .buttonStyle(MomentsPressStyle())
                    Button("检测登录状态") { model.check() }.bold()
                        .buttonStyle(MomentsPressStyle())
                }.padding(.bottom, 12)
            }.navigationTitle("\(model.platform.name)登录")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }.buttonStyle(MomentsPressStyle())
                }
            }
        }
    }
}

struct WebViewBox: UIViewRepresentable {
    var model:LoginModel
    func makeUIView(context:Context)->WKWebView{
        let cfg=WKWebViewConfiguration()
        cfg.websiteDataStore = .default()
        // PC 版页面：注入 viewport 按 1280 宽渲染并缩放适配手机宽度，可双指放大操作
        let js="var m=document.querySelector('meta[name=viewport]');if(!m){m=document.createElement('meta');m.name='viewport';document.head.appendChild(m);}m.content='width=1280,user-scalable=yes,maximum-scale=5';"
        cfg.userContentController.addUserScript(WKUserScript(source:js,injectionTime:.atDocumentEnd,forMainFrameOnly:true))
        let w=WKWebView(frame:.zero,configuration:cfg)
        w.customUserAgent="Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.4 Safari/605.1.15"
        w.navigationDelegate=model
        model.webView=w
        if let u=URL(string:model.platform.url){ w.load(URLRequest(url:u)) }
        return w
    }
    func updateUIView(_ w:WKWebView,context:Context){}
}

struct SearchView: View {
    @ObservedObject var p:Player
    @State private var q=""; @State private var platform="网易云"; @State private var results:[Song]=[]
    @State private var msg=""
    @State private var hot:[String]=[]
    @State private var hotMsg=""
    @State private var hotLoading=false
    @State private var searched=false
    var body: some View {
        NavigationStack{
            VStack{
                MomentsSegmented(options: ["网易云", "QQ音乐", "酷狗", "汽水"].map {
                                     MomentsSegmentOption(value: $0, title: $0)
                                 }, selection: $platform)
                    .padding(.horizontal)
                if !msg.isEmpty{ Text(msg).font(.caption).foregroundStyle(.secondary).padding(.horizontal) }
                if searched {
                    List(results){ s in SongRow(song:s,p:p){ p.playSong(s) } }
                } else {
                    // 热门搜索（网易云热搜词），点词直接搜
                    ScrollView{
                        VStack(alignment:.leading,spacing:12){
                            HStack{
                                Image(systemName: "flame.fill").foregroundStyle(.orange)
                                    .symbolEffect(.bounce, value: hot.count)
                                Text("热门搜索").font(.headline)
                                Spacer()
                                Button { Haptics.tap(); Task { await loadHot() } } label: {
                                    MomentsRefreshIcon(spinning: hotLoading, size: 16)
                                }
                                .frame(width: 36, height: 36).contentShape(Rectangle())
                                .buttonStyle(MomentsPressStyle(scale: 0.85))
                                .disabled(hotLoading)
                            }
                            if hot.isEmpty{
                                Text(hotMsg.isEmpty ? "加载中…" : hotMsg).font(.caption).foregroundStyle(.secondary)
                            } else {
                                LazyVGrid(columns:[GridItem(.adaptive(minimum:96),spacing:8)],alignment:.leading,spacing:8){
                                    ForEach(Array(hot.enumerated()), id: \.offset) { i, word in
                                        MomentsChipAppear(index: i) {
                                        Button {
                                            Haptics.tap()
                                            q = word; platform = "网易云"
                                            Task{ await search() }
                                        }label:{
                                            HStack(spacing:4){
                                                Text("\(i + 1)").font(.caption).foregroundStyle(i < 3 ? .orange : .secondary)
                                                Text(word).font(.subheadline).lineLimit(1)
                                            }
                                            .padding(.horizontal,10).frame(maxWidth:.infinity,minHeight:34,alignment:.leading)
                                            .background(.secondary.opacity(0.12), in: Capsule())
                                        }.buttonStyle(MomentsPressStyle(scale: 0.94))
                                        }
                                    }
                                }
                            }
                        }.padding()
                    }
                }
            }.navigationTitle("搜索").sheetDismissChevron()
            .searchable(text:$q,prompt:"搜歌曲")
            .onSubmit(of:.search){ Task{ await search() } }
            .onChange(of:q){ _,v in if v.isEmpty{ searched = false; results = []; msg = "" } }
            .task{ await loadHot() }
        }
    }
    // 网易云热搜接口（实测 type=1111 返回 result.hots[].first）
    func loadHot() async {
        if hotLoading{ return }
        hotLoading = true; defer{ hotLoading = false }
        hotMsg = hot.isEmpty ? "" : "刷新中…"
        guard let url = URL(string:"https://music.163.com/api/search/hot?type=1111") else { return }
        var req = URLRequest(url:url); req.timeoutInterval = 12
        req.setValue(PlatformAPI.desktopUA,forHTTPHeaderField:"User-Agent")
        req.setValue("https://music.163.com/",forHTTPHeaderField:"Referer")
        guard let (data,_) = try? await URLSession.shared.data(for:req),
              let obj = try? JSONSerialization.jsonObject(with:data) as? [String:Any],
              let result = obj["result"] as? [String:Any],
              let hots = result["hots"] as? [[String:Any]] else { hotMsg = "热门搜索加载失败，点右上角刷新重试"; return }
        let words = hots.compactMap{ $0["first"] as? String }
        if words.isEmpty{ hotMsg = "热门搜索加载失败，点右上角刷新重试" }
        else{ hot = words; hotMsg = "" }
    }
    func search() async {
        searched = true
        msg = "搜索中…"
        guard platform == "网易云" else { msg = "\(platform)搜索 v1 占位，先用网易云或导入音源"; results = []; return }
        let enc = q.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? q
        // cloudsearch 才带 al.picUrl 真实封面；旧 search/get/web 的 album 只有 picId 没 picUrl，
        // 之前解析 picUrl 恒为空，搜索列表全是占位图。不带 UA/Referer 还会返回加密串。
        guard let url = URL(string: "https://music.163.com/api/cloudsearch/pc?s=\(enc)&type=1&offset=0&limit=20") else { msg = "搜索失败，检查网络"; return }
        var req = URLRequest(url: url); req.timeoutInterval = 12
        req.setValue(PlatformAPI.desktopUA, forHTTPHeaderField: "User-Agent")
        req.setValue("https://music.163.com/", forHTTPHeaderField: "Referer")
        guard let (data, _) = try? await URLSession.shared.data(for: req),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let result = obj["result"] as? [String: Any],
              let songs = result["songs"] as? [[String: Any]] else { msg = "搜索失败，检查网络"; return }
        results = songs.compactMap { d in
            let id = PlatformAPI.int(d["id"])
            let name = PlatformAPI.str(d["name"])
            guard id > 0, !name.isEmpty else { return nil }
            let artists = ((d["ar"] as? [[String: Any]]) ?? (d["artists"] as? [[String: Any]]) ?? [])
                .compactMap { $0["name"] as? String }.joined(separator: "/")
            let al = (d["al"] as? [String: Any]) ?? (d["album"] as? [String: Any]) ?? [:]
            let pic = PlatformAPI.str(al["picUrl"])
            return Song(id: "wy\(id)", title: name, artist: artists, album: PlatformAPI.str(al["name"]),
                        colors: ["EF4444", "7C3AED", "F59E0B"], lyrics: [], platform: "网易云",
                        source: "wy", rawId: "\(id)", img: pic,
                        durationSec: Double(PlatformAPI.int(d["dt"] ?? d["duration"])) / 1000)
        }
        msg = results.isEmpty ? "没搜到" : "点歌曲加入待放（播放需导入音源解析）"
    }
}


struct EditSource: Identifiable { var id: String; var entry: String }
struct SourceEditView: View {
    @ObservedObject var p: Player
    var entry: String
    @Environment(\.dismiss) var dismiss
    @State private var name = ""
    @State private var link = ""
    @State private var enabled = true
    @State private var msg = ""
    @State private var busy = false
    var body: some View {
        NavigationStack {
            Form {
                Section("音源") {
                    TextField("名称", text: $name)
                    TextField("链接（.js 脚本地址）", text: $link).autocorrectionDisabled()
                        .textInputAutocapitalization(.never).keyboardType(.URL)
                    MomentsToggleRow(title: "启用", isOn: $enabled)
                    if !msg.isEmpty { Text(msg).font(.caption).foregroundStyle(.secondary) }
                }
                Section {
                    Button(busy ? "重新导入中…" : "保存并重新导入") { Task { await save() } }.disabled(busy)
                    Button("删除这个音源", role: .destructive) {
                        p.sources.removeAll { $0 == entry }
                        UserDefaults.standard.set(p.sources, forKey: "sources")
                        dismiss()
                    }
                }
            }.navigationTitle("修改音源").sheetDismissChevron()
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } } }
            .onAppear {
                let parts = entry.split(separator: "|").map(String.init)
                name = parts.first ?? ""
                link = parts.count > 1 ? parts[1] : ""
                enabled = parts.count < 4 || parts[3] != "0"
            }
        }
    }
    func save() async {
        busy = true; defer { busy = false }
        let trimmed = link.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("http") else { msg = "链接不对，要 http 开头的 .js 地址"; return }
        msg = "下载脚本中…"
        do {
            let script = try await SourceDownload.fetch(trimmed)
            var finalName = name.trimmingCharacters(in: .whitespaces)
            if finalName.isEmpty {
                for line in script.components(separatedBy: "\n").prefix(30) where line.contains("@name") {
                    finalName = line.components(separatedBy: "@name").last?.trimmingCharacters(in: .whitespaces) ?? ""
                    if !finalName.isEmpty { break }
                }
            }
            if finalName.isEmpty { finalName = "未命名音源" }
            msg = "脚本已下载，运行验证中…"
            switch await SourceEngine.shared.load(script: script, name: finalName) {
            case .success(let plats):
                let newEntry = "\(finalName)|\(trimmed)|支持：\(plats.joined(separator: "、"))|\(enabled ? "1" : "0")"
                if let i = p.sources.firstIndex(of: entry) { p.sources[i] = newEntry } else { p.sources.append(newEntry) }
                UserDefaults.standard.set(p.sources, forKey: "sources")
                dismiss()
            case .failure(let e):
                msg = "导入失败，脚本运行报错：\(e)"
            }
        } catch {
            msg = "导入失败：\((error as? APIError)?.msg ?? error.localizedDescription)"
        }
    }
}

struct SettingsView: View {
    var appVersion: String {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        return "v\(v)"
    }
    @ObservedObject var p:Player
    @ObservedObject var cache = SongCache.shared
    @State private var link=""; @State private var msg=""; @State private var busy=false
    @State private var editing: EditSource?
    @State private var photoItem: PhotosPickerItem?
    @State private var videoItem: PhotosPickerItem?
    @State private var coverPhotoItem: PhotosPickerItem?
    @State private var coverBusy = false
    @State private var coverMsg = ""
    @State private var coverPreview: UIImage?
    @State private var bgBusy = false
    @State private var bgMsg = ""
    @State private var bgThumb: UIImage?
    @State private var latency: [String: String] = [:]
    @State private var latencyBusy: Set<String> = []
    // 每组设置单独收起/展开，默认全部收起；可同时展开多组，互不影响
    @State private var expandedSections: Set<String> = []
    @ViewBuilder
    func collapsibleSection<Content: View>(_ title: String,
                                           @ViewBuilder content: () -> Content) -> some View {
        let expanded = expandedSections.contains(title)
        Section {
            if expanded {
                content()
            }
        } header: {
            Button {
                Haptics.tap()
                withAnimation(.easeInOut(duration: 0.25)) {
                    if expanded { expandedSections.remove(title) }
                    else { expandedSections.insert(title) }
                }
            } label: {
                HStack {
                    Text(title)
                        .font(.headline)
                        .foregroundStyle(.primary)
                    Spacer()
                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(expanded ? 0 : -90))
                }
                .padding(.vertical, 4)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .textCase(nil)
            .accessibilityLabel("\(title)，\(expanded ? "已展开，点按收起" : "已收起，点按展开")")
        }
    }
    var body: some View {
        NavigationStack{
            Form{
                collapsibleSection("音源"){
                    TextField("音源链接（.js 脚本地址）",text:$link).autocorrectionDisabled()
                        .textInputAutocapitalization(.never).keyboardType(.URL)
                    Button(busy ? "导入中…" : "从链接导入"){ Task{ await importSource() } }.disabled(busy)
                    Button("填入示例链接"){ link="https://cdn.jsdelivr.net/gh/dialen2/lx-music-source@main/lx-source.js" }
                    if !msg.isEmpty{ Text(msg).font(.caption).foregroundStyle(.secondary) }
                    ForEach(p.sources,id:\.self){ s in
                        let parts=s.split(separator:"|").map(String.init)
                        HStack{
                            VStack(alignment:.leading,spacing:2){
                                Text(parts.first ?? s).font(.subheadline)
                                if parts.count>2{ Text(parts[2]).font(.caption).foregroundStyle(.secondary) }
                                Text(parts.count>1 ? parts[1] : s).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                                if let r = latency[s] {
                                    Text(r).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            Button(latencyBusy.contains(s) ? "检测中…" : "测延迟") {
                                Haptics.tap()
                                testLatency(s)
                            }
                            .buttonStyle(.borderless)
                            .font(.caption)
                            .disabled(latencyBusy.contains(s))
                            MomentsSwitch(isOn: Binding(
                                get: { parts.count < 4 || parts[3] != "0" },
                                set: { on in
                                    var np = parts
                                    while np.count < 4 { np.append("") }
                                    np[3] = on ? "1" : "0"
                                    if let i = p.sources.firstIndex(of: s) { p.sources[i] = np.joined(separator: "|") }
                                    UserDefaults.standard.set(p.sources, forKey: "sources")
                                }), label: "启用音源")
                        }.contentShape(Rectangle()).onTapGesture{ editing=EditSource(id:s,entry:s) }
                    }.onDelete{ p.sources.remove(atOffsets:$0); UserDefaults.standard.set(p.sources,forKey:"sources") }
                }
                collapsibleSection("播放"){
                    MomentsToggleRow(title: "允许和其他应用同时播放", isOn: $p.mixWithOthers)
                        .onChange(of: p.mixWithOthers) { _, _ in p.applyMixWithOthers() }
                    Text("开着时 C Music 和其他应用的声音一起播，互不打断；关掉时播放会暂停其他应用。切换立即生效。")
                        .font(.caption).foregroundStyle(.secondary)
                    Picker("歌曲切换过渡", selection: $p.crossfadeSec) {
                        Text("关").tag(0)
                        ForEach(1...8, id: \.self) { sec in
                            Text("\(sec) 秒").tag(sec)
                        }
                    }
                    .pickerStyle(.menu)
                    .onChange(of: p.crossfadeSec) { _, _ in p.applyCrossfade() }
                    Text("切歌时上一首淡出、下一首淡入，重叠过渡。关掉就是直接切。")
                        .font(.caption).foregroundStyle(.secondary)
                    Picker("音质", selection: $p.quality) {
                        ForEach(Player.qualityOptions, id: \.id) { opt in
                            Text(opt.label).tag(opt.id)
                        }
                    }
                    .pickerStyle(.menu)
                    .onChange(of: p.quality) { _, _ in p.applyQuality() }
                    Text("按所选音质解析播放链接，所选音质拿不到时自动降级到能播的音质。正在播的歌不打断，下一首起生效；缓存按音质分开存。")
                        .font(.caption).foregroundStyle(.secondary)
                    MomentsToggleRow(title: "音效", isOn: $p.eqEnabled)
                        .onChange(of: p.eqEnabled) { _, _ in p.applyEQSettings() }
                    Picker("音效预设", selection: $p.eqPreset) {
                        ForEach(Player.eqPresets, id: \.id) { preset in
                            Text(preset.label).tag(preset.id)
                        }
                    }
                    .pickerStyle(.menu)
                    .onChange(of: p.eqPreset) { _, _ in p.applyEQSettings() }
                    .disabled(!p.eqEnabled)
                    Text("均衡器预设（原声/流行/摇滚/爵士/古典/低音增强/人声/电子），切换立即生效，正在播的歌不用重播。原声为平直不调整；增强档位会自动略降整体音量防破音。关掉音效就是原声。全景环绕/HIFI现场/演唱会现场是在均衡基础上加立体声展宽和模拟混响的声场效果，不是真环绕声道，戴耳机听更明显。")
                        .font(.caption).foregroundStyle(.secondary)
                    MomentsToggleRow(title: "桌面歌词", isOn: $p.desktopLyrics)
                        .onChange(of: p.desktopLyrics) { _, _ in p.applyDesktopLyrics() }
                    Text("主屏幕/锁屏小组件显示当前歌词。长按桌面空白处添加 C Music 小组件。系统限制小组件刷新次数，已按歌词时间预排逐句更新，切歌/暂停立即刷新；关掉后小组件不再更新歌词。")
                        .font(.caption).foregroundStyle(.secondary)
                    MomentsToggleRow(title: "悬浮歌词（灵动岛/锁屏）", isOn: $p.floatingLyrics)
                        .onChange(of: p.floatingLyrics) { _, _ in p.applyFloatingLyrics() }
                    Picker("锁屏显示", selection: $p.lockScreenDisplayMode) {
                        ForEach(LockScreenDisplayMode.allCases) { mode in
                            Text(mode.label).tag(mode)
                        }
                    }
                    .pickerStyle(.menu)
                    .onChange(of: p.lockScreenDisplayMode) { _, _ in p.applyLockScreenDisplayMode() }
                    Text("App 蓝色卡是 C Music 自己的锁屏/灵动岛卡（大封面、歌词、播放按钮）；系统卡是 iOS 自带的播放卡（耳机、车载、控制中心都认它）；都显示就是两张一起出现，会重复。切换立即生效并保存。只选蓝色卡时，设备完全未认证（Face ID 没匹配）锁屏按钮可能要先认证；只选系统卡时悬浮歌词不显示。")
                        .font(.caption).foregroundStyle(.secondary)
                    HStack {
                        Text("蓝色卡背景")
                        Spacer()
                        if let coverPreview = coverPreview {
                            Image(uiImage: coverPreview).resizable().scaledToFill()
                                .frame(width: 64, height: 36)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                        }
                        Text(p.customCoverVersion.isEmpty ? "默认" : "自定义照片背景")
                            .foregroundStyle(.secondary)
                    }
                    PhotosPicker(selection: $coverPhotoItem, matching: .images) {
                        Label(coverBusy ? "处理中…" : "从相册选择背景照片", systemImage: "photo")
                    }.disabled(coverBusy)
                    // 宽卡预览调节：和锁屏蓝色卡同宽高比，照片+遮罩同效果，
                    // 双指捏合缩放、双指拖动移动、双击重置，锁屏实时跟随
                    if let coverPreview = coverPreview, !p.customCoverVersion.isEmpty {
                        let cardW = UIScreen.main.bounds.width - 32
                        let cardH: CGFloat = 140
                        let pw = min(cardW, 340)
                        let ph = pw * cardH / cardW
                        let unit = pw / cardW
                        ZStack {
                            Color.black
                            Image(uiImage: coverPreview).resizable().scaledToFill()
                                .frame(width: pw, height: ph)
                                .scaleEffect(p.customCoverScale)
                                .offset(x: p.customCoverOffsetX * pw, y: p.customCoverOffsetY * ph)
                            LinearGradient(colors: [.black.opacity(0.18), .black.opacity(0.34), .black.opacity(0.58)],
                                           startPoint: .top, endPoint: .bottom)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("歌名预览").font(.headline.bold()).foregroundStyle(.white)
                                Text("歌手 · 专辑").font(.caption).foregroundStyle(.white.opacity(0.78))
                                Spacer()
                                Image(systemName: "play.circle.fill").font(.system(size: 28)).foregroundStyle(.white)
                                    .frame(maxWidth: .infinity)
                            }
                            .padding(12)
                            .frame(width: pw, height: ph, alignment: .leading)
                        }
                        .frame(width: pw, height: ph)
                        .clipped()
                        .overlay {
                            BgTransformGestureView(
                                unit: unit, screenSize: CGSize(width: cardW, height: cardH),
                                current: { (p.customCoverScale, p.customCoverOffsetX * cardW, p.customCoverOffsetY * cardH) },
                                onTransform: { p.setCustomCoverTransform(scale: $0, offsetX: $1, offsetY: $2, cardSize: CGSize(width: cardW, height: cardH)) },
                                onReset: { p.setCustomCoverTransform(scale: 1, offsetX: 0, offsetY: 0, cardSize: CGSize(width: cardW, height: cardH)) })
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                        .frame(maxWidth: .infinity)
                        Text("预览上双指捏合缩放（\(String(format: "%.2fx", p.customCoverScale))）、双指拖动移动，双击重置；调节自动保存，锁屏蓝色卡按这个显示。")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Button("清除自定义背景（恢复默认）") {
                        Haptics.tap()
                        p.clearCustomCover()
                        coverMsg = "已恢复默认蓝色卡"
                    }.disabled(p.customCoverVersion.isEmpty || coverBusy)
                    if !coverMsg.isEmpty { Text(coverMsg).font(.caption).foregroundStyle(.secondary) }
                    Text("选的照片铺满整张蓝色锁屏卡作背景，歌名、歌词、进度和播放按钮显示在照片上，并加暗色遮罩保证看得清；所有歌都用这张，灵动岛显示这张照片的小图。清除后恢复歌曲封面和默认底色。系统卡不受影响。")
                        .font(.caption).foregroundStyle(.secondary)
                    Picker("定时关闭", selection: $p.sleepMinutes) {
                        Text("关闭").tag(0)
                        ForEach([5, 10, 15, 20, 30, 45, 60, 90, 120], id: \.self) { mins in
                            Text("\(mins) 分钟").tag(mins)
                        }
                    }
                    .pickerStyle(.menu)
                    .onChange(of: p.sleepMinutes) { _, _ in p.applySleepTimer() }
                    Text(p.sleepMinutes > 0 && !p.sleepEndText.isEmpty
                         ? "已设定：\(p.sleepEndText) 淡出暂停播放。改选时长重新计时，选「关闭」取消。"
                         : "选时长后开始计时，到点淡出暂停播放（睡眠定时器）。只在本次打开 App 期间有效，重启后自动关闭。")
                        .font(.caption).foregroundStyle(.secondary)
                    Text("退出 App 后在灵动岛和锁屏显示实时歌词（长按灵动岛展开看当前句）。iOS 不允许第三方 App 在其他 App 上方悬浮窗，灵动岛/锁屏就是系统给的悬浮位置。关掉后灵动岛/锁屏只显示歌名歌手和播放按钮。需要在系统设置里允许 C Music 的实时活动。")
                        .font(.caption).foregroundStyle(.secondary)
                }
                collapsibleSection("歌词") {
                    Text("进度颜色").font(.subheadline)
                    HStack(spacing: 10) {
                        ForEach(Player.lyricColorPresets) { preset in
                            Button {
                                Haptics.tap()
                                p.setLyricColorHex(preset.hex)
                            } label: {
                                Circle()
                                    .fill(hex(preset.hex))
                                    .frame(width: 30, height: 30)
                                    .overlay(Circle().stroke(
                                        Color.primary.opacity(p.lyricColorHex == preset.hex ? 0.9 : 0.15),
                                        lineWidth: p.lyricColorHex == preset.hex ? 3 : 1))
                                    .overlay {
                                        if p.lyricColorHex == preset.hex {
                                            Image(systemName: "checkmark")
                                                .font(.system(size: 13, weight: .bold))
                                                .foregroundStyle(.white)
                                                .shadow(color: .black.opacity(0.35), radius: 1, y: 1)
                                                .transition(.scale(scale: 0.4).combined(with: .opacity))
                                        }
                                    }
                                    .scaleEffect(p.lyricColorHex == preset.hex ? 1.14 : 1)
                                    .animation(.spring(response: 0.32, dampingFraction: 0.45),
                                               value: p.lyricColorHex == preset.hex)
                            }
                            .buttonStyle(MomentsPressStyle(scale: 0.85))
                            .accessibilityLabel(preset.name)
                        }
                    }
                    ColorPicker("自定义颜色", selection: Binding(
                        get: { hex(p.lyricColorHex) },
                        set: { p.setLyricColor($0) }), supportsOpacity: false)
                    Text(LyricPaint.attributed(text: "已唱的部分会变成这个颜色", fraction: 0.5,
                                               hexText: p.lyricColorHex, fontSize: 17))
                        .padding(.vertical, 8)
                        .padding(.horizontal, 12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.black.opacity(0.85), in: RoundedRectangle(cornerRadius: 10))
                    Text("播放页当前句按唱到的进度染色：唱过的字变色，没唱到的保持白色。有逐字歌词的歌按字走，没有的按句内时间走。颜色选择会保存。")
                        .font(.caption).foregroundStyle(.secondary)
                    MomentsToggleRow(title: "歌词自动校准", isOn: $p.autoCalibEnabled)
                        .onChange(of: p.autoCalibEnabled) { _, _ in p.applyAutoCalib() }
                    HStack {
                        Text("当前歌曲")
                        Spacer()
                        Text(p.lyricCalibStatusText)
                            .foregroundStyle(.secondary)
                    }
                    if p.song != nil {
                        Button("重新校准当前歌曲") {
                            Haptics.tap()
                            p.recalibrateCurrentLyric()
                        }
                    }
                    Text("播放时自动听人声进入的时机，和歌词句首对齐测出偏移，每首歌单独记住，下次播放直接用；测出后还要隔一段时间复测一致才应用，测不出可信偏移就不校准，不会乱调；旧版本存的校准已全部清掉重测。觉得不准就点「重新校准当前歌曲」，清掉记录后听到的部分重新测。关掉后不校准、也不应用已存的校准。点歌词跳转、灵动岛和小组件都按校准后的时刻走。")
                        .font(.caption).foregroundStyle(.secondary)
                }
                collapsibleSection("自定义背景"){
                    HStack{
                        Text("当前背景"); Spacer()
                        Text(p.bgMode == "image" ? "自定义图片" : (p.bgMode == "video" ? "自定义视频" : "默认（封面取色）"))
                            .foregroundStyle(.secondary)
                    }
                    // 实时预览：和主页同比例（手机屏宽高比）同裁剪，偏移/模糊按
                    // 预览宽与屏宽的比例等比缩小，预览看到的就是主页效果
                    if p.bgMode != "default" {
                        let screen = UIScreen.main.bounds.size
                        let pw: CGFloat = 170
                        let ph = pw * screen.height / screen.width
                        let unit = pw / screen.width
                        ZStack {
                            Color.black
                            Group {
                                if p.bgMode == "video", let url = p.bgURL {
                                    VideoBGView(url: url)
                                } else if let bgThumb = bgThumb {
                                    Image(uiImage: bgThumb).resizable().scaledToFill()
                                }
                            }
                            .frame(width: pw, height: ph)
                            .scaleEffect(p.bgScale * (1 + p.bgBlur / 160))
                            .offset(x: p.bgOffsetX * unit, y: p.bgOffsetY * unit)
                            .blur(radius: p.bgBlur * unit)
                            .brightness(p.bgBrightness)
                            LinearGradient(colors: [.black.opacity(0.30), .black.opacity(0.18), .black.opacity(0.42)],
                                           startPoint: .top, endPoint: .bottom)
                        }
                        .frame(width: pw, height: ph)
                        .clipped()
                        .overlay {
                            BgTransformGestureView(
                                unit: unit, screenSize: screen,
                                current: { (p.bgScale, p.bgOffsetX, p.bgOffsetY) },
                                onTransform: { p.setBgTransform(scale: $0, offsetX: $1, offsetY: $2) },
                                onReset: { p.setBgTransform(scale: 1, offsetX: 0, offsetY: 0) })
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .frame(maxWidth: .infinity)
                        HStack {
                            Text("缩放 \(String(format: "%.2fx", p.bgScale)) · 位置 \(Int(p.bgOffsetX)), \(Int(p.bgOffsetY))")
                                .foregroundStyle(.secondary)
                            Spacer()
                        }
                        .font(.caption)
                        Text("在预览上双指捏合缩放、双指拖动移动，双击重置缩放和位置；主页实时跟随。")
                            .font(.caption).foregroundStyle(.secondary)
                        HStack {
                            Text("模糊").frame(width: 64, alignment: .leading)
                            MomentsSlider(value: Binding(get: { p.bgBlur }, set: { p.setBgBlur($0) }),
                                          range: 0...60, format: { "\(Int($0))" })
                            Text("\(Int(p.bgBlur))").frame(width: 36).foregroundStyle(.secondary)
                        }
                        HStack {
                            Text("亮度").frame(width: 64, alignment: .leading)
                            MomentsSlider(value: Binding(get: { p.bgBrightness }, set: { p.setBgBrightness($0) }),
                                          range: -1...1,
                                          format: { $0 >= 0 ? "+\(Int($0 * 100))" : "\(Int($0 * 100))" })
                            Text(p.bgBrightness >= 0 ? "+\(Int(p.bgBrightness * 100))" : "\(Int(p.bgBrightness * 100))")
                                .frame(width: 36).foregroundStyle(.secondary)
                        }
                        Button("重置调节") {
                            Haptics.tap()
                            p.resetBgAdjust()
                        }
                    }
                    PhotosPicker(selection: $photoItem, matching: .images) {
                        Label(bgBusy ? "处理中…" : "从相册选择图片", systemImage: "photo")
                    }.disabled(bgBusy)
                    PhotosPicker(selection: $videoItem, matching: .videos) {
                        Label(bgBusy ? "处理中…" : "从相册选择视频", systemImage: "video")
                    }.disabled(bgBusy)
                    Button("恢复默认背景（封面取色）"){
                        Haptics.tap()
                        p.clearCustomBackground()
                        bgMsg = "已恢复默认背景"
                    }.disabled(p.bgMode == "default" || bgBusy)
                    if !bgMsg.isEmpty{ Text(bgMsg).font(.caption).foregroundStyle(.secondary) }
                    Text("选图片或视频铺满主页背景，视频静音循环播放。模糊/亮度滑杆、缩放/位置双指捏合拖动，实时预览，调节会保存，重启保留；换新背景时缩放和位置自动重置，模糊和亮度保留。恢复默认后回到随封面变色的背景。")
                        .font(.caption).foregroundStyle(.secondary)
                }
                collapsibleSection("歌曲缓存"){
                    MomentsToggleRow(title: "缓存播放过的歌曲", isOn: $cache.enabled)
                        .onChange(of: cache.enabled) { _, _ in cache.applyEnabled() }
                    Picker("缓存上限", selection: $cache.limitMB) {
                        ForEach(SongCache.limitOptions, id: \.self) { mb in
                            Text(SongCache.limitLabel(mb)).tag(mb)
                        }
                    }
                    .pickerStyle(.menu)
                    .onChange(of: cache.limitMB) { _, _ in cache.applyLimitMB() }
                    HStack{ Text("已缓存"); Spacer(); Text("\(cache.songCount) 首 · \(cache.sizeText)").foregroundStyle(.secondary) }
                    Button("清理缓存",role:.destructive){ Haptics.tap(); cache.clear() }.disabled(cache.songCount == 0)
                    Text("下次播同一首直接走本地缓存，不用重新解析。超过上限自动删最久没播的。关掉后不读不写缓存，已缓存文件保留，清理后删除。")
                        .font(.caption).foregroundStyle(.secondary)
                }
                collapsibleSection("关于"){
                    HStack{ Text("开发者"); Spacer(); Text("Scc-ccc").foregroundStyle(.secondary) }
                    HStack{ Text("版本"); Spacer(); Text(appVersion).foregroundStyle(.secondary) }
                }
            }.navigationTitle("设置").sheetDismissChevron()
            .onAppear{ cache.refreshStats() }
            .task(id: p.bgFileName) {
                if p.bgMode == "image", let url = p.bgURL {
                    bgThumb = UIImage(contentsOfFile: url.path)
                } else {
                    bgThumb = nil
                }
            }
            .task(id: p.customCoverVersion) {
                coverPreview = p.customCoverImage()
            }
            .onChange(of: coverPhotoItem) { _, item in
                guard let item = item else { return }
                Task {
                    coverBusy = true; defer { coverBusy = false; coverPhotoItem = nil }
                    coverMsg = "读取照片中…"
                    var data = try? await item.loadTransferable(type: Data.self)
                    if data == nil || data?.isEmpty == true {
                        // Data 直读失败（iCloud 原图/HEIC 等）走相册资产再读一次
                        data = await Self.loadPhotoAssetData(item)
                    }
                    guard let data = data, !data.isEmpty else {
                        coverMsg = "照片读取失败：原图可能在 iCloud 未下载，先在相册打开这张图等它下载完再选"
                        return
                    }
                    if let err = p.setCustomCoverImage(data: data) {
                        coverMsg = err
                    } else {
                        Haptics.tap()
                        coverPreview = p.customCoverImage()
                        coverMsg = "已设为蓝色卡背景，在下方预览上双指捏合/拖动调节"
                    }
                }
            }
            .onChange(of: photoItem) { _, item in
                guard let item = item else { return }
                Task {
                    bgBusy = true; defer { bgBusy = false; photoItem = nil }
                    if let data = try? await item.loadTransferable(type: Data.self),
                       p.setCustomBackgroundImage(data: data) {
                        Haptics.tap()
                        bgMsg = "已设为自定义图片背景"
                    } else {
                        bgMsg = "图片读取失败，换一张试试"
                    }
                }
            }
            .onChange(of: videoItem) { _, item in
                guard let item = item else { return }
                Task {
                    bgBusy = true; defer { bgBusy = false; videoItem = nil }
                    if let movie = try? await item.loadTransferable(type: PickedMovie.self) {
                        let ok = p.setCustomBackgroundVideo(fileURL: movie.url)
                        try? FileManager.default.removeItem(at: movie.url)
                        if ok {
                            Haptics.tap()
                            bgMsg = "已设为自定义视频背景（静音循环）"
                        } else {
                            bgMsg = "视频保存失败，换一个试试"
                        }
                    } else {
                        bgMsg = "视频读取失败，换一个试试"
                    }
                }
            }
            .sheet(item:$editing){ e in SourceEditView(p:p,entry:e.entry) }
        }
    }
    static func loadPhotoAssetData(_ item: PhotosPickerItem) async -> Data? {
        guard let id = item.itemIdentifier else { return nil }
        let status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        guard status == .authorized || status == .limited,
              let asset = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject else { return nil }
        return await withCheckedContinuation { cont in
            let opts = PHImageRequestOptions()
            opts.isNetworkAccessAllowed = true
            opts.deliveryMode = .highQualityFormat
            opts.isSynchronous = false
            var resumed = false
            PHImageManager.default().requestImageDataAndOrientation(for: asset, options: opts) { data, _, _, info in
                if resumed { return }
                if (info?[PHImageResultIsDegradedKey] as? Bool) == true { return }
                resumed = true
                cont.resume(returning: data)
            }
        }
    }
    // 音源延迟检测：下载+加载脚本，有当前歌曲时再真解析一次 128k，
    // 显示总耗时 ms；没选歌时只测下载+加载并注明
    func testLatency(_ entry: String) {
        guard !latencyBusy.contains(entry) else { return }
        latencyBusy.insert(entry)
        latency[entry] = "检测中…"
        let song = p.song
        Task {
            let start = Date()
            var note = ""
            do {
                let parts = entry.split(separator: "|").map(String.init)
                guard parts.count >= 2 else { throw APIError(msg: "音源条目不对") }
                let script = try await SourceDownload.fetch(parts[1])
                if case .failure(let e) = await SourceEngine.shared.load(script: script, name: parts[0]) {
                    throw APIError(msg: e)
                }
                SourceEngine.shared.loadedLink = parts[1]
                if let song = song, !song.source.isEmpty {
                    var enabledParts = parts
                    while enabledParts.count < 4 { enabledParts.append("") }
                    enabledParts[3] = "1"
                    _ = try await SourceEngine.shared.resolve(song: song, sources: [enabledParts.joined(separator: "|")], quality: "128k")
                    note = "（含解析当前歌曲）"
                } else {
                    note = "（下载+加载，先选一首歌可测解析）"
                }
                let ms = Int(Date().timeIntervalSince(start) * 1000)
                latency[entry] = "延迟 \(ms) ms\(note)"
            } catch {
                let ms = Int(Date().timeIntervalSince(start) * 1000)
                latency[entry] = "失败 \(ms) ms：\((error as? APIError)?.msg ?? error.localizedDescription)"
            }
            latencyBusy.remove(entry)
        }
    }
    func importSource() async {
        busy=true; defer{busy=false}
        let trimmed=link.trimmingCharacters(in:.whitespacesAndNewlines)
        guard trimmed.hasPrefix("http") else{ msg="链接不对，要 http 开头的 .js 地址"; return }
        msg="下载脚本中…"
        // 1) 下载脚本内容（不是把链接当脚本跑）；raw.githubusercontent 国内常被拦/回 JSON，自动换 jsdelivr 镜像
        // raw 链接优先走 jsdelivr 镜像（国内 raw 不通），镜像失败再试原链接
        var candidates:[String]=[]
        if let m=mirrorURL(trimmed){ candidates.append(m) }
        candidates.append(trimmed)
        var js:String?; var lastErr=""
        for c in candidates{
            guard let url=URL(string:c) else{continue}
            var req=URLRequest(url:url); req.timeoutInterval=20
            req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X)",forHTTPHeaderField:"User-Agent")
            do{
                let (data,resp)=try await URLSession.shared.data(for:req)
                let code=(resp as? HTTPURLResponse)?.statusCode ?? 0
                let text=String(data:data,encoding:.utf8) ?? ""
                let head=text.trimmingCharacters(in:.whitespacesAndNewlines).prefix(1)
                if code==200 && head != "{" && head != "<" && text.count>100 { js=text; break }
                lastErr="HTTP \(code)，下载到的不是脚本"
            }catch{ lastErr=error.localizedDescription }
        }
        guard let script=js else{ msg="导入失败：\(lastErr)。检查链接和网络再试。"; return }
        // 2) 解析脚本头注释里的名字/版本
        let name=headerField(script,"name") ?? "未命名音源"
        let version=headerField(script,"version") ?? ""
        // 3) JavaScriptCore 里注入 lx 全局对象后运行，等 inited 回报支持平台
        msg="脚本已下载，运行验证中…"
        let result=await SourceEngine.shared.load(script:script,name:name)
        switch result{
        case .success(let plats):
            let entry="\(name)\(version.isEmpty ? "" : " \(version)")|\(trimmed)|支持：\(plats.joined(separator:"、"))"
            p.sources.removeAll{ $0.contains("|\(trimmed)|") }
            p.sources.append(entry)
            UserDefaults.standard.set(p.sources,forKey:"sources")
            msg="导入成功：\(name)，支持 \(plats.joined(separator:"、"))"
        case .failure(let e):
            // 云更新聚合脚本（lx-music-cloud）上游生成有 bug：成员代码里的
            // $' 等字符被替换展开，整个文件语法损坏，任何播放器都跑不起来。
            // 但仓库 manifest 里有成员清单，成员脚本本身是好的——拆开逐个导入
            if script.contains("lx-music-cloud") || trimmed.contains("lx-music-cloud") {
                msg="聚合脚本本身损坏，改拆成员音源导入中…"
                let entries = await CloudSourceImport.memberEntries(link: trimmed)
                if !entries.isEmpty {
                    for entry in entries {
                        let linkPart = entry.split(separator: "|").map(String.init)[1]
                        p.sources.removeAll{ $0.contains("|\(linkPart)|") }
                        p.sources.append(entry)
                    }
                    UserDefaults.standard.set(p.sources,forKey:"sources")
                    let names = entries.map{ $0.split(separator: "|").map(String.init).first ?? "" }
                    msg="聚合脚本上游生成损坏（语法错误），已拆开导入 \(entries.count) 个成员音源：\(names.joined(separator:"、"))。播放时按顺序逐个解析。"
                    return
                }
            }
            msg="脚本运行报错：\(e)"
        }
    }
    func mirrorURL(_ s:String)->String?{
        // raw.githubusercontent.com/{owner}/{repo}/{branch}/{path} -> cdn.jsdelivr.net/gh/{owner}/{repo}@{branch}/{path}
        let parts=s.replacingOccurrences(of:"https://raw.githubusercontent.com/",with:"").split(separator:"/").map(String.init)
        guard s.contains("raw.githubusercontent.com"), parts.count>=4 else{return nil}
        return "https://cdn.jsdelivr.net/gh/\(parts[0])/\(parts[1])@\(parts[2])/\(parts[3...].joined(separator:"/"))"
    }
    func headerField(_ js:String,_ key:String)->String?{
        for line in js.components(separatedBy:"\n").prefix(30){
            if line.contains("@\(key)"){
                let v=line.components(separatedBy:"@\(key)").last?.trimmingCharacters(in:.whitespaces) ?? ""
                if !v.isEmpty{ return v }
            }
        }
        return nil
    }
}

// 云更新聚合源（lx-music-cloud）兜底：聚合文件上游生成损坏时，
// 读同仓库 manifest.json 的成员清单，把成员脚本逐个下载验证后导入
enum CloudSourceImport {
    static func memberEntries(link: String) async -> [String] {
        // 从导入链接推出仓库根（jsdelivr 优先，国内 raw 不通）
        var bases: [String] = []
        if let r = link.range(of: "cdn.jsdelivr.net/gh/") {
            let rest = String(link[r.upperBound...])   // owner/repo@branch/path
            let parts = rest.split(separator: "/").map(String.init)
            if parts.count >= 2 { bases.append("https://cdn.jsdelivr.net/gh/\(parts[0])/\(parts[1])/") }
        }
        if link.contains("raw.githubusercontent.com/") {
            let rest = link.replacingOccurrences(of: "https://raw.githubusercontent.com/", with: "")
            let parts = rest.split(separator: "/").map(String.init)
            if parts.count >= 3 {
                bases.append("https://cdn.jsdelivr.net/gh/\(parts[0])/\(parts[1])@\(parts[2])/")
                bases.append("https://raw.githubusercontent.com/\(parts[0])/\(parts[1])/\(parts[2])/")
            }
        }
        if bases.isEmpty {
            bases = ["https://cdn.jsdelivr.net/gh/moxi5445/lx-music-cloud@main/"]
        }
        var manifest: [String: Any]? = nil
        var usedBase = ""
        for base in bases {
            guard let url = URL(string: base + "manifest.json") else { continue }
            var req = URLRequest(url: url); req.timeoutInterval = 15
            if let (data, resp) = try? await URLSession.shared.data(for: req),
               (resp as? HTTPURLResponse)?.statusCode == 200,
               let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               obj["sources"] != nil {
                manifest = obj; usedBase = base; break
            }
        }
        guard let sources = manifest?["sources"] as? [[String: Any]] else { return [] }
        var entries: [String] = []
        for m in sources {
            let file = (m["f"] as? String) ?? ""
            let name = (m["n"] as? String) ?? "未命名音源"
            let ver = (m["v"] as? String) ?? ""
            guard !file.isEmpty else { continue }
            let memberLink = usedBase + file
            guard let script = try? await SourceDownload.fetch(memberLink) else { continue }
            if case .success(let plats) = await SourceEngine.shared.load(script: script, name: name) {
                entries.append("\(name)\(ver.isEmpty ? "" : " \(ver)")|\(memberLink)|支持：\(plats.joined(separator: "、"))")
            }
        }
        return entries
    }
}

// 落雪音源运行环境：注入 lx 全局对象（on/send/request/utils），request 走 URLSession
final class SourceEngine {
    static let shared=SourceEngine()
    private let queue=DispatchQueue(label:"cmusic.lx")
    private var contexts:[JSContext]=[]   // 保持存活，后续解析播放链接要用
    var loadedLink = ""
    var requestLog: [String] = []
    private var handlerSeq = 0
    func logLine(_ line: String) {
        requestLog.append(line)
        if requestLog.count > 30 { requestLog.removeFirst(requestLog.count - 30) }
    }
    enum LoadResult{ case success([String]); case failure(String) }
    func load(script:String,name:String) async -> LoadResult {
        await withCheckedContinuation{ cont in
            queue.async{
                var resumed=false
                func finish(_ r:LoadResult){ if !resumed{ resumed=true; cont.resume(returning:r) } }
                guard let ctx=JSContext() else{ finish(.failure("JS 引擎初始化失败")); return }
                self.contexts.append(ctx)
                var initedPlats:[String]?
                var jsError = ""
                let sendBlock:@convention(block)(String,String)->Void={ event,payload in
                    if event=="inited",
                       let d=payload.data(using:.utf8),
                       let obj=try? JSONSerialization.jsonObject(with:d) as? [String:Any],
                       let sources=obj["sources"] as? [String:Any]{
                        let names=["wy":"网易云","tx":"QQ音乐","kw":"酷我","kg":"酷狗","mg":"咪咕","qs":"汽水"]
                        initedPlats=sources.keys.sorted().map{ names[$0] ?? $0 }
                    }
                }
                let reqBlock:@convention(block)(String,String,JSValue)->Void={ urlStr,optsJson,cb in
                    guard let url=URL(string:urlStr) else{
                        self.queue.async{ cb.call(withArguments:["链接不对",NSNull()]) }; return
                    }
                    var req=URLRequest(url:url)
                    var wantMs = 9000.0
                    var isVerify = false
                    if let d=optsJson.data(using:.utf8),
                       let o=try? JSONSerialization.jsonObject(with:d) as? [String:Any]{
                        req.httpMethod=(o["method"] as? String) ?? "GET"
                        wantMs = (o["timeout"] as? NSNumber)?.doubleValue ?? 9000
                        if let h=o["headers"] as? [String:Any]{
                            for (k,v) in h{
                                req.setValue("\(v)",forHTTPHeaderField:k)
                                if k.lowercased() == "range" { isVerify = true }
                            }
                        }
                        if let b=o["body"] as? String{ req.httpBody=b.data(using:.utf8) }
                        else if let b=o["body"]{ req.httpBody=try? JSONSerialization.data(withJSONObject:b) }
                    }
                    if req.httpMethod == "HEAD" { isVerify = true }
                    // 单请求限时：普通接口最多 6 秒、验真最多 3.5 秒，挂死的线路快速失败让脚本换下一条
                    req.timeoutInterval = min(wantMs, isVerify ? 3500 : 6000) / 1000
                    let started = Date()
                    let host = url.host ?? urlStr
                    URLSession.shared.dataTask(with:req){ data,resp,err in
                        self.queue.async{
                            let secs = String(format: "%.1f", Date().timeIntervalSince(started))
                            if let err{
                                self.logLine("\(host) 失败 \(secs)s：\(err.localizedDescription)")
                                cb.call(withArguments:[err.localizedDescription,NSNull()]); return
                            }
                            self.logLine("\(host) \((resp as? HTTPURLResponse)?.statusCode ?? 0) \(secs)s")
                            let http=resp as? HTTPURLResponse
                            var headers:[String:String]=[:]
                            http?.allHeaderFields.forEach{ headers["\($0.key)"]="\($0.value)" }
                            let body=data.flatMap{String(data:$0,encoding:.utf8)} ?? ""
                            cb.call(withArguments:[NSNull(),["body":body,"statusCode":http?.statusCode ?? 0,"headers":headers] as [String:Any]])
                        }
                    }.resume()
                }
                let timeoutBlock:@convention(block)(JSValue,Double)->Void={ fn,ms in
                    self.queue.asyncAfter(deadline:.now()+ms/1000){ fn.call(withArguments:[]) }
                }
                let b64enc:@convention(block)(String)->String={ Data($0.utf8).base64EncodedString() }
                let b64dec:@convention(block)(String)->String={
                    Data(base64Encoded:$0).flatMap{String(data:$0,encoding:.utf8)} ?? "" }
                ctx.setObject(sendBlock,forKeyedSubscript:"__nativeSend" as NSString)
                ctx.setObject(reqBlock,forKeyedSubscript:"__nativeRequest" as NSString)
                ctx.setObject(timeoutBlock,forKeyedSubscript:"__nativeSetTimeout" as NSString)
                ctx.setObject(b64enc,forKeyedSubscript:"__b64enc" as NSString)
                ctx.setObject(b64dec,forKeyedSubscript:"__b64dec" as NSString)
                let logBlock:@convention(block)(String)->Void={ line in self.logLine("脚本：\(line)") }
                ctx.setObject(logBlock,forKeyedSubscript:"__nativeLog" as NSString)
                ctx.exceptionHandler={ _,ex in
                    let m = ex?.toString() ?? ""
                    if !m.isEmpty { jsError = m }
                    self.logLine("JS异常：\(m)")
                }
                // md5 / 随机字节：不少脚本用 lx.utils.crypto，缺了会在注册前抛错
                let md5Block:@convention(block)(String)->String={ str in
                    Insecure.MD5.hash(data: Data(str.utf8)).map{ String(format: "%02x", $0) }.joined()
                }
                let randBlock:@convention(block)(Int)->[Int]={ n in
                    (0..<max(0, min(n, 1024))).map{ _ in Int.random(in: 0...255) }
                }
                ctx.setObject(md5Block,forKeyedSubscript:"__nativeMd5" as NSString)
                ctx.setObject(randBlock,forKeyedSubscript:"__nativeRandomBytes" as NSString)
                ctx.setObject(name,forKeyedSubscript:"__scriptName" as NSString)
                ctx.setObject(script,forKeyedSubscript:"__rawScript" as NSString)
                let shim="""
                var console={log:function(){__nativeLog([].slice.call(arguments).join(' '));},info:function(){__nativeLog([].slice.call(arguments).join(' '));},warn:function(){__nativeLog([].slice.call(arguments).join(' '));},error:function(){__nativeLog([].slice.call(arguments).join(' '));},debug:function(){},group:function(){},groupEnd:function(){},time:function(){},timeEnd:function(){},table:function(){},trace:function(){},count:function(){},assert:function(){},dir:function(){}};
                var __timers={}; var __timerSeq=0;
                var setTimeout=function(fn,ms){ var id=++__timerSeq; __timers[id]=1;
                  __nativeSetTimeout(function(){ if(__timers[id]){ delete __timers[id]; fn(); } },ms||0); return id; };
                var clearTimeout=function(id){ delete __timers[id]; };
                var setInterval=function(fn,ms){ var id=++__timerSeq; __timers[id]=1;
                  var tick=function(){ if(!__timers[id]) return; fn(); __nativeSetTimeout(tick,ms||0); };
                  __nativeSetTimeout(tick,ms||0); return id; };
                var clearInterval=function(id){ delete __timers[id]; };
                var queueMicrotask=function(fn){ Promise.resolve().then(fn); };
                var btoa=function(s){return __b64enc(s);};
                var atob=function(s){return __b64dec(s);};
                var window=globalThis; var self=globalThis; var global=globalThis;
                var navigator={userAgent:'Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15'};
                var location={href:'',protocol:'https:',host:''};
                if(typeof TextEncoder==='undefined'){
                  globalThis.TextEncoder=function(){}; TextEncoder.prototype.encode=function(str){
                    var u=unescape(encodeURIComponent(str)); var a=new Uint8Array(u.length);
                    for(var i=0;i<u.length;i++) a[i]=u.charCodeAt(i); return a; };
                  globalThis.TextDecoder=function(){}; TextDecoder.prototype.decode=function(buf){
                    var a=new Uint8Array(buf); var s=''; for(var i=0;i<a.length;i++) s+=String.fromCharCode(a[i]);
                    try{ return decodeURIComponent(escape(s)); }catch(e){ return s; } };
                }
                var __lxHandlers={};
                var lx={
                  EVENT_NAMES:{request:'request',inited:'inited',updateAlert:'updateAlert'},
                  env:'mobile',version:'1.0.0',
                  currentScriptInfo:{name:__scriptName,description:'',version:'',author:'',homepage:'',rawScript:__rawScript},
                  on:function(n,fn){__lxHandlers[n]=fn; return Promise.resolve();},
                  send:function(n,d){__nativeSend(n,JSON.stringify(d||{})); return Promise.resolve();},
                  request:function(u,o,cb){ if(typeof o==='function'){cb=o;o={};} __nativeRequest(u,JSON.stringify(o||{}),cb); },
                  utils:{
                    buffer:{
                      from:function(s,enc){
                        if(Array.isArray(s)||s instanceof Uint8Array){
                          var str=''; for(var i=0;i<s.length;i++) str+=String.fromCharCode(s[i]&255);
                          return {__s:str,__enc:'binary'};
                        }
                        return {__s:String(s),__enc:enc||'utf-8'};
                      },
                      bufToString:function(buf,enc){
                        if(!buf) return '';
                        var raw=buf.__s;
                        if(buf.__enc==='base64') raw=__b64dec(raw);
                        else if(buf.__enc==='hex'){ var o=''; for(var i=0;i+1<raw.length;i+=2) o+=String.fromCharCode(parseInt(raw.substr(i,2),16)); raw=o; }
                        if(enc==='base64') return __b64enc(raw);
                        if(enc==='hex'){ var h=''; for(var j=0;j<raw.length;j++){ var c=raw.charCodeAt(j).toString(16); h+=(c.length<2?'0':'')+c; } return h; }
                        return raw;
                      }
                    },
                    crypto:{
                      md5:function(s){ return __nativeMd5(String(s)); },
                      randomBytes:function(n){ return __nativeRandomBytes(n||16); }
                    }
                  }
                };
                globalThis.lx=lx;
                """
                ctx.evaluateScript(shim)
                ctx.evaluateScript(script)
                // 语法错误时脚本一句都没跑、永远不会 inited，立刻如实报错，
                // 不要误报成「没收到 inited」（云更新聚合源生成坏了就是这种）
                if initedPlats == nil, jsError.contains("SyntaxError") {
                    finish(.failure("脚本本身有语法错误，跑不起来：\(jsError)")); return
                }
                if let ex=ctx.exception, initedPlats == nil, jsError.isEmpty {
                    jsError = "\(ex)"
                }
                // 有些脚本先发网络请求再 inited，轮询等它，到了立刻返回，
                // 最多等 8 秒（旧版 1.5 秒，慢脚本会被误判导入失败）
                func poll(_ left: Int) {
                    if let plats = initedPlats, !plats.isEmpty { finish(.success(plats)); return }
                    if left <= 0 {
                        finish(.failure(jsError.isEmpty
                            ? "脚本跑起来了但没回报支持平台（没收到 inited，等了 8 秒）"
                            : "脚本报错且没回报支持平台：\(jsError)"))
                        return
                    }
                    self.queue.asyncAfter(deadline: .now() + 0.1) { poll(left - 1) }
                }
                poll(80)
            }
        }
    }
}


// MARK: - 四家平台歌单（用登录后存本地的 cookie 拉取，失败如实报错，不造假数据）
struct APIError: Error { var msg: String }
struct PlaylistInfo: Identifiable, Hashable, Codable {
    var id: String; var rawId: String; var name: String; var cover: String; var count: Int; var platform: String
}
// 最近播放的歌单（重启保留）：歌单信息 + 歌曲快照（不存会过期的解析链接），
// 最近播到的那首单独存 recentSongId，切歌只更新它，不反复写整张快照
struct RecentPlaylist: Codable {
    var playlist: PlaylistInfo?
    var name: String
    var tracks: [Song]
}

enum PlatformAPI {
    static let desktopUA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.4 Safari/605.1.15"
    static func cookie(_ platform: String) -> String { UserDefaults.standard.string(forKey: "cookie_\(platform)") ?? "" }
    // 递归找头像字段（各平台字段名不一：avatarUrl/avatar_url/url_avatar{urls}/pic/imgurl…）
    static func findAvatar(_ v: Any?) -> String {
        if let d = v as? [String: Any] {
            for k in ["avatarUrl", "avatar_url", "avatar", "head_img", "headImg", "pic", "imgurl", "img_url"] {
                let u = str(d[k])
                if u.hasPrefix("http") { return u }
                if let sub = d[k] as? [String: Any], let urls = sub["urls"] as? [String],
                   let first = urls.first, first.hasPrefix("http") { return first }
            }
            for k in ["profile", "my_info", "data", "user", "userinfo", "user_info"] {
                let u = findAvatar(d[k])
                if !u.isEmpty { return u }
            }
        }
        return ""
    }
    // 拉登录平台账号头像 URL，拉不到返回空（不造假）
    static func fetchAvatar(_ platform: String) async -> String {
        let c = cookie(platform)
        if c.isEmpty { return "" }
        switch platform {
        case "网易云":
            let obj = try? await http("https://music.163.com/api/nuser/account/get", cookie: c, referer: "https://music.163.com/")
            return findAvatar(obj)
        case "QQ音乐":
            let uin = qqUin(c)
            if uin.count >= 5 { return "https://q1.qlogo.cn/g?b=qq&nk=\(uin)&s=100" }
            return ""
        case "酷狗":
            let cred = kgCreds(c)
            if cred.userid.isEmpty || cred.token.isEmpty { return "" }
            let obj = try? await kgGateway("/v3/get_my_info", c,
                ["userid": cred.userid, "token": cred.token], plat: false, router: "user.service.kugou.com")
            return findAvatar(obj)
        default:
            let obj = try? await sodaHTTP("/luna/pc/me", [], c)
            return findAvatar(obj)
        }
    }
    static func dict(_ cookie: String) -> [String: String] {
        var out: [String: String] = [:]
        for part in cookie.split(separator: ";") {
            let kv = part.split(separator: "=", maxSplits: 1).map { String($0).trimmingCharacters(in: .whitespaces) }
            if kv.count == 2 { out[kv[0]] = kv[1] }
        }
        return out
    }
    static func str(_ v: Any?) -> String {
        if let s = v as? String { return s }
        if let n = v as? NSNumber { return n.stringValue }
        return ""
    }
    static func int(_ v: Any?) -> Int {
        if let n = v as? NSNumber { return n.intValue }
        return Int(str(v)) ?? 0
    }
    static func dicts(_ v: Any?) -> [[String: Any]] { (v as? [[String: Any]]) ?? [] }
    static func q(_ s: String) -> String {
        s.addingPercentEncoding(withAllowedCharacters: CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_.~"))) ?? s
    }
    static func colors(_ platform: String) -> [String] {
        switch platform {
        case "网易云": return ["EF4444", "7C3AED", "F59E0B"]
        case "QQ音乐": return ["22C55E", "0EA5E9", "FACC15"]
        case "酷狗": return ["2563EB", "06B6D4", "A855F7"]
        default: return ["F97316", "EC4899", "7C3AED"]
        }
    }
    // 歌曲添加日期：各平台字段名不一，挨个试；秒/毫秒都认，拿不到返回 nil
    //（排序时退回歌单原顺序，不造假日期）
    static func addedAt(_ dictsToScan: [[String: Any]]) -> Double? {
        for d in dictsToScan {
            for k in ["addTime", "addtime", "add_time", "added_at", "addedAt",
                      "collect_time", "collectTime", "create_time", "createTime", "at"] {
                var v = Double(int(d[k]))
                if v <= 0 { v = Double(str(d[k])) ?? 0 }
                if v > 100_000_000_000 { v = v / 1000 }
                if v > 946_684_800 { return v }
            }
        }
        return nil
    }
    static func http(_ urlStr: String, cookie: String, referer: String = "", ua: String = "",
                     method: String = "GET", body: Data? = nil, headers: [String: String] = [:],
                     timeout: Double = 20) async throws -> [String: Any] {
        guard let url = URL(string: urlStr) else { throw APIError(msg: "接口地址不对") }
        var req = URLRequest(url: url)
        req.httpMethod = method; req.timeoutInterval = timeout; req.httpBody = body
        req.setValue(ua.isEmpty ? desktopUA : ua, forHTTPHeaderField: "User-Agent")
        if !cookie.isEmpty { req.setValue(cookie, forHTTPHeaderField: "Cookie") }
        if !referer.isEmpty { req.setValue(referer, forHTTPHeaderField: "Referer") }
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        let data: Data; let resp: URLResponse
        do { (data, resp) = try await URLSession.shared.data(for: req) }
        catch { throw APIError(msg: "网络失败：\(error.localizedDescription)") }
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        var text = LyricsAPI.decodeTextData(data)
        if let a = text.firstIndex(of: "{"), let b = text.lastIndex(of: "}"), a <= b {
            text = String(text[a...b])
        }
        guard let d = text.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else {
            throw APIError(msg: "HTTP \(code)，返回不是 JSON：\(String(text.prefix(80)))")
        }
        if code != 200 {
            let m = str(obj["msg"] ?? obj["message"] ?? obj["error"])
            throw APIError(msg: "HTTP \(code)\(m.isEmpty ? "" : "：\(m)")")
        }
        return obj
    }

    static func playlists(_ platform: String) async throws -> [PlaylistInfo] {
        let c = cookie(platform)
        guard !c.isEmpty else { throw APIError(msg: "未登录，去账号页登录") }
        switch platform {
        case "网易云": return try await wyPlaylists(c)
        case "QQ音乐": return try await qqPlaylists(c)
        case "酷狗": return try await kgPlaylists(c)
        default: return try await sodaPlaylists(c)
        }
    }
    static func tracks(_ pl: PlaylistInfo) async throws -> [Song] {
        let c = cookie(pl.platform)
        guard !c.isEmpty else { throw APIError(msg: "未登录，去账号页登录") }
        switch pl.platform {
        case "网易云": return try await wyTracks(c, pl.rawId)
        case "QQ音乐": return try await qqTracks(c, pl.rawId)
        case "酷狗": return try await kgTracks(c, pl.rawId)
        default: return try await sodaTracks(c, pl.rawId)
        }
    }

    // 网易云：account/get 拿 uid，再 user/playlist；详情 v6/playlist/detail
    static func wyPlaylists(_ c: String) async throws -> [PlaylistInfo] {
        let acc = try await http("https://music.163.com/api/nuser/account/get", cookie: c, referer: "https://music.163.com/")
        let profile = acc["profile"] as? [String: Any] ?? [:]
        let account = acc["account"] as? [String: Any] ?? [:]
        let uid = str(profile["userId"] ?? account["id"])
        guard !uid.isEmpty, uid != "0" else {
            throw APIError(msg: "网易云没拿到账号 id（code=\(str(acc["code"]))），cookie 可能过期，重新登录")
        }
        let obj = try await http("https://music.163.com/api/user/playlist/?offset=0&limit=100&uid=\(uid)", cookie: c, referer: "https://music.163.com/")
        let list = dicts(obj["playlist"])
        if list.isEmpty { throw APIError(msg: "网易云歌单为空（code=\(str(obj["code"]))）") }
        return list.map { d in
            PlaylistInfo(id: "wy-\(str(d["id"]))", rawId: str(d["id"]), name: str(d["name"]),
                         cover: str(d["coverImgUrl"]), count: int(d["trackCount"]), platform: "网易云")
        }
    }
    static func wyTracks(_ c: String, _ id: String) async throws -> [Song] {
        var obj = try await http("https://music.163.com/api/v6/playlist/detail?id=\(id)&n=1000", cookie: c, referer: "https://music.163.com/")
        var tracks = dicts((obj["playlist"] as? [String: Any])?["tracks"])
        if tracks.isEmpty {
            obj = try await http("https://music.163.com/api/playlist/detail?id=\(id)", cookie: c, referer: "https://music.163.com/")
            tracks = dicts((obj["result"] as? [String: Any])?["tracks"])
        }
        if tracks.isEmpty { throw APIError(msg: "网易云歌单歌曲为空（code=\(str(obj["code"]))），可能需重新登录") }
        let plDict = (obj["playlist"] as? [String: Any]) ?? (obj["result"] as? [String: Any]) ?? [:]
        var addedById: [String: Double] = [:]
        for t in dicts(plDict["trackIds"]) {
            if let v = addedAt([t]) { addedById[str(t["id"])] = v }
        }
        return tracks.map { d in
            let al = (d["al"] as? [String: Any]) ?? (d["album"] as? [String: Any]) ?? [:]
            let ars = dicts(d["ar"] ?? d["artists"]).map { str($0["name"]) }.joined(separator: "/")
            return Song(id: "wy\(str(d["id"]))", title: str(d["name"]), artist: ars, album: str(al["name"]),
                        colors: colors("网易云"), lyrics: [], platform: "网易云",
                        source: "wy", rawId: str(d["id"]), img: str(al["picUrl"]),
                        durationSec: Double(int(d["dt"] ?? d["duration"])) / 1000,
                        addedAt: addedById[str(d["id"])] ?? addedAt([d]))
        }
    }

    // QQ音乐：fcg_user_created_diss 拿创建歌单，fcg_ucc_getcdinfo_byids_cp 拿歌曲
    static func qqUin(_ c: String) -> String {
        let d = dict(c)
        for k in ["uin", "qqmusic_uin", "p_uin", "login_uin", "wxuin", "pt2gguin", "superuin", "pt_recent_uins"] {
            let v = (d[k] ?? "").filter { $0.isNumber }
            if !v.isEmpty, v != "0" { return v }
        }
        return ""
    }
    static func qqPlaylists(_ c: String) async throws -> [PlaylistInfo] {
        let uin = qqUin(c)
        guard !uin.isEmpty else { throw APIError(msg: "QQ cookie 里没有 uin，重新登录") }
        let url = "https://c.y.qq.com/rsc/fcgi-bin/fcg_user_created_diss?hostuin=\(uin)&sin=0&size=100&format=json&inCharset=utf8&outCharset=utf-8"
        let obj = try await http(url, cookie: c, referer: "https://y.qq.com/")
        guard int(obj["code"]) == 0 else {
            throw APIError(msg: "QQ 接口 code=\(str(obj["code"])) \(str(obj["message"]))，cookie 可能过期")
        }
        let data = obj["data"] as? [String: Any] ?? [:]
        var out: [PlaylistInfo] = []
        for d in dicts(data["disslist"]) {
            var pid = str(d["dissid"]); if pid.isEmpty || pid == "0" { pid = str(d["tid"]) }
            if pid.isEmpty || pid == "0" { pid = str(d["dirid"]) }
            let name = str(d["diss_name"] ?? d["title"])
            if pid.isEmpty || name.isEmpty { continue }
            out.append(PlaylistInfo(id: "tx-\(pid)", rawId: pid, name: name,
                                    cover: str(d["diss_cover"] ?? d["cover"]),
                                    count: int(d["song_cnt"] ?? d["song_num"] ?? d["song_count"]), platform: "QQ音乐"))
        }
        if out.isEmpty { throw APIError(msg: "QQ 歌单为空，可能微信登录的歌单接口不通，试 QQ 扫码登录") }
        return out
    }
    static func qqTracks(_ c: String, _ id: String) async throws -> [Song] {
        let uin = qqUin(c)
        let url = "https://c.y.qq.com/qzone/fcgi-bin/fcg_ucc_getcdinfo_byids_cp.fcg?type=1&json=1&utf8=1&onlysong=0&new_format=1&disstid=\(id)&g_tk=5381&loginUin=\(uin)&hostUin=0&format=json&inCharset=utf8&outCharset=utf-8&notice=0&platform=yqq.json&needNewCode=0"
        let obj = try await http(url, cookie: c, referer: "https://y.qq.com/")
        let cd = dicts(obj["cdlist"]).first ?? [:]
        let list = dicts(cd["songlist"])
        if list.isEmpty { throw APIError(msg: "QQ 歌单歌曲为空（code=\(str(obj["code"]))）") }
        return list.map { d in
            let album = d["album"] as? [String: Any] ?? [:]
            let albummid = str(album["mid"] ?? d["albummid"])
            let file = d["file"] as? [String: Any] ?? [:]
            let mid = str(d["mid"] ?? d["songmid"])
            return Song(id: "tx\(mid)", title: str(d["name"] ?? d["songname"] ?? d["title"]),
                        artist: dicts(d["singer"]).map { str($0["name"]) }.joined(separator: "/"),
                        album: str(album["name"] ?? d["albumname"]), colors: colors("QQ音乐"),
                        lyrics: [], platform: "QQ音乐", source: "tx", rawId: mid,
                        hash: str(file["media_mid"] ?? d["media_mid"]),
                        img: albummid.isEmpty ? "" : "https://y.gtimg.cn/music/photo_new/T002R300x300M000\(albummid).jpg",
                        durationSec: Double(int(d["interval"])), addedAt: addedAt([d]))
        }
    }

    // 酷狗：有 App token 走 cloudlist 网关（签名），否则 m.kugou 按 userid 拉公开歌单
    static func kgCreds(_ c: String) -> (userid: String, token: String, mid: String, dfid: String) {
        var d = dict(c)
        if let inner = d["KuGoo"]?.removingPercentEncoding {
            for part in inner.split(separator: "&") {
                let kv = part.split(separator: "=", maxSplits: 1).map(String.init)
                if kv.count == 2, d[kv[0]] == nil { d[kv[0]] = kv[1] }
            }
        }
        return (d["userid"] ?? d["KugooID"] ?? "", d["token"] ?? "", d["KUGOU_API_MID"] ?? "-", d["dfid"] ?? "-")
    }
    static func md5(_ s: String) -> String {
        Insecure.MD5.hash(data: Data(s.utf8)).map { String(format: "%02x", $0) }.joined()
    }
    static func kgGateway(_ path: String, _ c: String, _ bodyObj: [String: Any], plat: Bool, router: String = "cloudlist.service.kugou.com") async throws -> [String: Any] {
        let cred = kgCreds(c)
        let body = (try? JSONSerialization.data(withJSONObject: bodyObj, options: [.sortedKeys])) ?? Data()
        let bodyStr = String(data: body, encoding: .utf8) ?? ""
        let ts = String(Int(Date().timeIntervalSince1970))
        var params: [String: String] = ["dfid": cred.dfid, "mid": cred.mid, "uuid": "-",
                                        "appid": "3116", "clientver": "11440", "clienttime": ts,
                                        "token": cred.token, "userid": cred.userid]
        if plat { params["plat"] = "1" }
        let pairs = params.keys.sorted().map { "\($0)=\(params[$0] ?? "")" }.joined()
        let key = "LnT6xpN3khm36zse0QzvmgTZ3waWdRSA"
        params["signature"] = md5(key + pairs + bodyStr + key)
        let qs = params.keys.sorted().map { "\(q($0))=\(q(params[$0] ?? ""))" }.joined(separator: "&")
        return try await http("https://gateway.kugou.com\(path)?\(qs)", cookie: c,
                              ua: "Android15-1070-11083-46-0-DiscoveryDRADProtocol-wifi",
                              method: "POST", body: body,
                              headers: ["Content-Type": "application/json", "x-router": router,
                                        "dfid": cred.dfid, "clienttime": ts, "mid": cred.mid,
                                        "kg-rc": "1", "kg-thash": "5d816a0", "kg-rec": "1",
                                        "kg-rf": "B9EDA08A64250DEFFBCADDEE00F8F25F"])
    }
    static func kgParsePlaylists(_ obj: [String: Any], cloud: Bool) -> [PlaylistInfo] {
        let data = obj["data"] as? [String: Any] ?? obj
        var list = dicts(data["info"]); if list.isEmpty { list = dicts(data["list"]) }
        if list.isEmpty { list = dicts(obj["info"]) }
        return list.compactMap { d in
            var pid = str(d["specialid"] ?? d["listid"] ?? d["id"])
            let name = str(d["specialname"] ?? d["name"] ?? d["title"])
            if pid.isEmpty || name.isEmpty { return nil }
            if cloud { pid = "cloudlist:" + pid }
            return PlaylistInfo(id: "kg-\(pid)", rawId: pid, name: name,
                                cover: str(d["imgurl"] ?? d["pic"] ?? d["cover"] ?? d["img"]),
                                count: int(d["songcount"] ?? d["count"] ?? d["song_count"]), platform: "酷狗")
        }
    }
    static func kgPlaylists(_ c: String) async throws -> [PlaylistInfo] {
        let cred = kgCreds(c)
        guard !cred.userid.isEmpty, cred.userid != "0" else {
            throw APIError(msg: "酷狗 cookie 里没有 userid，重新登录")
        }
        var lastErr = ""
        if !cred.token.isEmpty {
            do {
                let obj = try await kgGateway("/v7/get_all_list", c,
                    ["userid": cred.userid, "token": cred.token, "total_ver": 979, "type": 2, "page": 1, "pagesize": 100], plat: true)
                let out = kgParsePlaylists(obj, cloud: true)
                if !out.isEmpty { return out }
                lastErr = "cloudlist 返回空（status=\(str(obj["status"])) error_code=\(str(obj["error_code"]))）"
            } catch { lastErr = (error as? APIError)?.msg ?? error.localizedDescription }
        }
        do {
            let obj = try await http("https://m.kugou.com/plist/index/\(cred.userid)?json=true&page=1&pagesize=100",
                                     cookie: c, referer: "http://m.kugou.com/",
                                     ua: "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 Mobile/15E148 Safari/604.1")
            let out = kgParsePlaylists(obj, cloud: false)
            if !out.isEmpty { return out }
            lastErr += " m.kugou 返回空"
        } catch { lastErr += " " + ((error as? APIError)?.msg ?? error.localizedDescription) }
        throw APIError(msg: "酷狗歌单拉不到：\(lastErr)。网页 cookie 可能没有 App token")
    }
    static func kgSong(_ d: [String: Any]) -> Song {
        var title = str(d["name"] ?? d["songname"] ?? d["title"])
        var artist = str(d["singername"] ?? d["author_name"] ?? d["singer"])
        let filename = str(d["filename"])
        if title.isEmpty, !filename.isEmpty {
            let parts = filename.components(separatedBy: " - ")
            if parts.count >= 2 { artist = parts[0]; title = parts.dropFirst().joined(separator: " - ") }
            else { title = filename }
        }
        let hash = str(d["hash"] ?? d["Hash"])
        let dur = int(d["timelength"] ?? d["duration"])
        return Song(id: "kg\(hash)", title: title, artist: artist, album: str(d["album_name"] ?? d["albumname"]),
                    colors: colors("酷狗"), lyrics: [], platform: "酷狗",
                    source: "kg", rawId: str(d["audio_id"] ?? d["album_audio_id"] ?? d["id"]), hash: hash,
                    img: str(d["cover"] ?? d["imgurl"] ?? d["album_img"]),
                    durationSec: dur > 10000 ? Double(dur) / 1000 : Double(dur), addedAt: addedAt([d]))
    }
    static func kgTracks(_ c: String, _ id: String) async throws -> [Song] {
        if id.hasPrefix("cloudlist:") {
            let cred = kgCreds(c)
            let listid = String(id.dropFirst("cloudlist:".count))
            let obj = try await kgGateway("/v4/get_list_all_file", c,
                ["listid": listid, "userid": cred.userid, "area_code": 1, "show_relate_goods": 1,
                 "pagesize": 300, "allplatform": 1, "show_cover": 1, "type": 0, "token": cred.token, "page": 1], plat: false)
            let list = dicts((obj["data"] as? [String: Any])?["info"])
            if list.isEmpty { throw APIError(msg: "酷狗歌单歌曲为空（status=\(str(obj["status"])) error_code=\(str(obj["error_code"]))）") }
            return list.map(kgSong)
        }
        let obj = try await http("https://mobilecdn.kugou.com/api/v3/special/song?version=9108&specialid=\(id)&plat=0&pagesize=-1&area_code=1&page=1&with_res_tag=1",
                                 cookie: c, referer: "http://m.kugou.com/",
                                 ua: "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 Mobile/15E148 Safari/604.1")
        let list = dicts((obj["data"] as? [String: Any])?["info"])
        if list.isEmpty { throw APIError(msg: "酷狗歌单歌曲为空（status=\(str(obj["status"]))）") }
        return list.map(kgSong)
    }

    // 汽水：api.qishui.com luna/pc 接口。对照公开实现（guowenye/qishui-api、
    // guohuiyuan/music-lib soda、sodahub-org/libresoda、MeloX QISHUI.md）：
    // - 我的歌单（自建+我喜欢）GET /luna/pc/me/playlist?cursor=&count=50，
    //   响应 playlists[] + has_more/next_cursor；收藏歌单在
    //   GET /luna/pc/me/collection/mixed 的 mixed_collections[].entity.playlist。
    //   旧版拉的是 GET /luna/pc/me/collection/playlist——那是 POST 收藏写接口
    //   （body playlist_ids），拿它当列表拉必然失败/为空，这就是歌单拉不出来的
    //   主因；后备的 user/playlist 是他人公开歌单口径，也不是「我的歌单」。
    // - 参数分端：me/me/playlist/collection/mixed/user/playlist 用 PC 端参数
    //   （精简组 aid+iid+version_code，或完整 Windows 客户端组），
    //   device_platform=web+channel=pc_web 那组 Web 参数只适用于
    //   playlist/detail、track_v2（music-lib 亦然）。旧版三组对所有接口乱试，
    //   还把某接口成功的那组存下来给其他接口优先用（detail 成功存 Web 组，
    //   下次 me/playlist 先拿 Web 组撞 1000006），且 status_code 缺席时
    //   int(nil)=0 直接判成功，空回包也被当成功存组、真错误被吞。
    // 现在按接口定序试组、不跨接口记组；status_code 缺席时必须带期望数据
    // 字段才算成功；每组失败原因都带进最终报错，不吞。
    static func sodaDeviceId() -> String {
        let d = UserDefaults.standard
        if let v = d.string(forKey: "sodaDeviceId"), !v.isEmpty { return v }
        let v = String(Int64.random(in: 1_000_000_000_000_000...9_999_999_999_999_999))
        d.set(v, forKey: "sodaDeviceId")
        return v
    }
    static func sodaSessionCookie(_ c: String) -> String {
        let jar = dict(c)
        let keep = ["sessionid", "sessionid_ss", "sid_tt", "sid_guard", "ttwid", "uid_tt", "uid_tt_ss"]
        let parts = keep.compactMap { k in jar[k].map { "\(k)=\($0)" } }
        return parts.isEmpty ? c : parts.joined(separator: "; ")
    }
    // 登录态判定：只有 sessionid/sessionid_ss 算汽水登录 cookie。
    // sid_guard/ttwid 是匿名也会下发的，单独存在不算登录（旧版扫码轮询
    // 见 sid_guard 就存「登录成功」，歌单自然拉不出来）；cookie 非空也不算。
    static func sodaHasSession(_ c: String) -> Bool {
        let jar = dict(c)
        return !(jar["sessionid"] ?? "").isEmpty || !(jar["sessionid_ss"] ?? "").isEmpty
    }
    // expect：status_code 缺席时回包必须含其中任一数据字段才算成功
    //（部分成功回包只有 status_info+数据、没有 status_code）。
    static func sodaHTTP(_ path: String, _ extra: [(String, String)], _ c: String,
                         expect: [String] = []) async throws -> [String: Any] {
        let chromeUA = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/134.0.0.0 Safari/537.36"
        // 精简 PC 组（qishui-api mePlaylists 实测口径）：aid+iid+version_code，
        // LunaPC UA，只带 session 系 cookie
        let miniPairs: [(String, String)] = [("aid", "386088"), ("iid", "27960026095955"),
                                             ("version_code", "30020100")]
        // 完整 PC 客户端组（music-lib sodaPCAppParams 口径，字段补齐
        // sim_region/cdid/build_mode/network_carrier/resolution/fp，
        // 版本与 UA 对齐 3.3.0；device_id/fp 用本机持久值不每请求现编）
        let did = sodaDeviceId()
        let pcPairs: [(String, String)] = [("aid", "386088"), ("app_name", "luna_pc"), ("region", "cn"),
            ("geo_region", "cn"), ("os_region", "cn"), ("sim_region", ""), ("device_id", did),
            ("cdid", ""), ("iid", "27960026095955"), ("version_name", "3.3.0"),
            ("version_code", "30030000"), ("channel", "official"), ("build_mode", "master"),
            ("network_carrier", ""), ("ac", "wifi"), ("tz_name", "Asia/Shanghai"),
            ("resolution", ""), ("device_platform", "windows"), ("device_type", "Windows"),
            ("os_version", "Windows 11"), ("fp", did)]
        // Web 组：只适用于 playlist/detail、track_v2 这类 Web 口径接口
        let webPairs: [(String, String)] = [("aid", "386088"), ("device_platform", "web"), ("channel", "pc_web")]
        let lunaHeaders = ["x-luna-background-type": "foreground",
                           "x-luna-is-background-req": "0", "x-luna-is-local-user": "1"]
        // 组合：0 精简PC，1 完整PC，2 Web（全 cookie），3 Web（仅 session）
        let variants: [(name: String, pairs: [(String, String)], cookie: String,
                        ua: String, referer: String, headers: [String: String])] = [
            ("精简PC", miniPairs, sodaSessionCookie(c), "LunaPC/3.0.0(290101097)", "",
             ["Accept": "application/json", "Content-Type": "application/json; charset=utf-8"]),
            ("完整PC", pcPairs, sodaSessionCookie(c), "LunaPC/3.3.0(359450208)", "",
             lunaHeaders.merging(["Accept": "application/json"]) { a, _ in a }),
            ("Web", webPairs, c, chromeUA, "https://www.qishui.com/", ["Accept": "application/json"]),
            ("Web-session", webPairs, sodaSessionCookie(c), chromeUA, "https://www.qishui.com/",
             ["Accept": "application/json"]),
        ]
        // 按接口定序：账号/歌单列表类先 PC 组，详情类先 Web 组；
        // 其他接口（搜索/歌词）保持旧顺序 Web→Web-session→完整PC，不动其行为。
        let order: [Int]
        switch path {
        case "/luna/pc/me", "/luna/pc/me/playlist", "/luna/pc/me/collection/mixed",
             "/luna/pc/user/playlist":
            order = [0, 1, 3]
        case "/luna/pc/playlist/detail":
            order = [2, 3, 0, 1]
        default:
            order = [2, 3, 1]
        }
        var errs: [String] = []
        for vi in order {
            let v = variants[vi]
            let qs = (v.pairs + extra).map { "\(q($0.0))=\(q($0.1))" }.joined(separator: "&")
            do {
                let obj = try await http("https://api.qishui.com\(path)?\(qs)", cookie: v.cookie,
                                         referer: v.referer, ua: v.ua, headers: v.headers)
                if obj["status_code"] != nil {
                    let code = int(obj["status_code"])
                    if code == 0 { return obj }
                    let info = obj["status_info"] as? [String: Any] ?? [:]
                    var msg = str(info["status_msg"])
                    if msg.isEmpty { msg = str(obj["status_msg"] ?? obj["message"] ?? obj["msg"]) }
                    errs.append("\(v.name)组 \(code)\(msg.isEmpty ? "" : " \(msg)")")
                } else if expect.isEmpty || expect.contains(where: { obj[$0] != nil }) {
                    return obj
                } else {
                    // 无 status_code 又无数据字段：空回包/风控页，不许当成功
                    errs.append("\(v.name)组回包无 status_code 且无数据字段（keys=\(obj.keys.sorted().joined(separator: ",")))")
                }
            } catch {
                errs.append("\(v.name)组 \((error as? APIError)?.msg ?? error.localizedDescription)")
            }
        }
        throw APIError(msg: "汽水接口被拒 \(path)（\(errs.joined(separator: "；"))）。登录可能过期，账号页退出汽水重新扫码登录再试")
    }
    // 汽水封面字段 url_cover = {urls: [CDN 前缀], uri: 路径}，完整地址要
    // urls[0] + uri 拼起来（只拿 urls[0] 是个不完整前缀，图加载不出来，
    // 这就是歌单封面没显示的原因）。也兼容 cover/cover_url 等字段和
    // 字符串/数组/字典多种形态
    static func sodaPickUrl(_ v: Any?) -> String {
        if let s = v as? String { return s.hasPrefix("http") ? s : "" }
        if let arr = v as? [String] { return arr.first { $0.hasPrefix("http") } ?? "" }
        if let d = v as? [String: Any] {
            let uri = str(d["uri"])
            if let urls = d["urls"] as? [String], let first = urls.first, !first.isEmpty {
                if uri.hasPrefix("http") { return uri }
                return first + uri
            }
            for k in ["url", "uri", "template", "cover_url", "url_cover"] {
                let u = sodaPickUrl(d[k])
                if !u.isEmpty { return u }
            }
        }
        return ""
    }
    static func sodaCover(_ d: [String: Any]) -> String {
        for k in ["url_cover", "cover", "cover_url", "coverURL", "pic", "img", "image"] {
            let u = sodaPickUrl(d[k])
            if !u.isEmpty { return u }
        }
        return ""
    }
    static func sodaPlaylistList(_ obj: [String: Any]) -> [[String: Any]] {
        var list = dicts(obj["playlists"])
        if list.isEmpty { list = dicts((obj["data"] as? [String: Any])?["playlists"]) }
        if list.isEmpty { list = dicts(obj["mixed_collections"]) }
        if list.isEmpty { list = dicts((obj["data"] as? [String: Any])?["mixed_collections"]) }
        if list.isEmpty { list = dicts(obj["collection_playlists"]) }
        if list.isEmpty { list = dicts(obj["items"]) }
        // 有的接口每项包一层 entity.playlist，剥出来；收藏混合流里还有
        // 收藏单曲/专辑（entity.track/album），没有 entity.playlist 的
        // 一律跳过，不许把单曲 id 当歌单
        return list.compactMap { d in
            var inner: [String: Any]? = nil
            if let entity = d["entity"] as? [String: Any] {
                guard let pl = entity["playlist"] as? [String: Any] else { return nil }
                inner = pl
            } else if let pl = d["playlist"] as? [String: Any], str(d["id"]).isEmpty { inner = pl }
            guard var pl = inner else { return d }
            // 剥包装时把外层字段并进来（封面/计数可能在外层），内层同名优先
            for (k, v) in d where pl[k] == nil && k != "entity" && k != "playlist" { pl[k] = v }
            if let entity = d["entity"] as? [String: Any] {
                for (k, v) in entity where pl[k] == nil && k != "playlist" { pl[k] = v }
            }
            return pl
        }.filter { !str($0["id"]).isEmpty }
    }
    // 分页拉一类歌单：cursor/next_cursor + has_more，游标重复或无进展即停，
    // 按 id 去重（服务端偶尔同页重复返回，不去重列表会翻倍）
    static func sodaPlaylistPages(_ path: String, _ extra: [(String, String)],
                                  _ c: String, expect: [String]) async throws -> [PlaylistInfo] {
        var out: [PlaylistInfo] = []
        var seenIds: Set<String> = []
        var seenCursors: Set<String> = [""]
        var cursor = ""
        for _ in 0..<10 {
            let obj: [String: Any]
            do {
                obj = try await sodaHTTP(path, extra + [("cursor", cursor), ("count", "50")],
                                         c, expect: expect)
            } catch {
                // 已拉到前几页时后续页失败不许把整表丢掉，先返回已有的
                if !out.isEmpty { break }
                throw error
            }
            let page = sodaMapPlaylists(sodaPlaylistList(obj))
            for pl in page where !seenIds.contains(pl.rawId) {
                seenIds.insert(pl.rawId); out.append(pl)
            }
            let next = str(obj["next_cursor"] ?? (obj["data"] as? [String: Any])?["next_cursor"])
            let hasMore = (obj["has_more"] as? Bool) ?? ((obj["data"] as? [String: Any])?["has_more"] as? Bool) ?? false
            if next.isEmpty || seenCursors.contains(next) || (!hasMore && page.count < 50) { break }
            seenCursors.insert(next); cursor = next
        }
        return out
    }
    static func sodaPlaylists(_ c: String) async throws -> [PlaylistInfo] {
        guard sodaHasSession(c) else {
            throw APIError(msg: "汽水登录 cookie 里没有 sessionid/sessionid_ss（只有 sid_guard/ttwid 不算登录），账号页退出汽水重新扫码登录")
        }
        var errs: [String] = []
        var merged: [PlaylistInfo] = []
        var seen: Set<String> = []
        func add(_ list: [PlaylistInfo]) {
            for pl in list where !seen.contains(pl.rawId) {
                seen.insert(pl.rawId); merged.append(pl)
            }
        }
        // 1) 我的歌单：自建 + 我喜欢（官方侧边栏口径）
        do {
            let mine = try await sodaPlaylistPages("/luna/pc/me/playlist", [], c, expect: ["playlists"])
            if mine.isEmpty { errs.append("me/playlist 返回空") }
            add(mine)
        } catch { errs.append("me/playlist：\((error as? APIError)?.msg ?? error.localizedDescription)") }
        // 2) 收藏的歌单：混合收藏流，只取 entity.playlist。
        //    收藏为空时服务端可能不回 mixed_collections（只有 status_info），
        //    expect 放宽到 status_info，这种空不算失败、不记错误。
        do {
            let collected = try await sodaPlaylistPages("/luna/pc/me/collection/mixed", [], c,
                                                        expect: ["mixed_collections", "status_info"])
            add(collected)
        } catch { errs.append("me/collection/mixed：\((error as? APIError)?.msg ?? error.localizedDescription)") }
        if !merged.isEmpty { return merged }
        // 3) 前两路都空/失败才走公开口径兜底：me 拿 uid → user/playlist。
        //    任一步失败都把前面两路的原因一起带出，不吞。
        do {
            let me = try await sodaHTTP("/luna/pc/me", [], c, expect: ["my_info", "user", "data"])
            var uid = str((me["my_info"] as? [String: Any])?["id"])
            if uid.isEmpty { uid = str((me["user"] as? [String: Any])?["id"]) }
            if uid.isEmpty { uid = str(((me["data"] as? [String: Any])?["my_info"] as? [String: Any])?["id"]) }
            if uid.isEmpty || uid == "0" {
                errs.append("me 没拿到账号 id（my_info.id 为空，登录态可能已失效）")
            } else {
                let pub = try await sodaPlaylistPages("/luna/pc/user/playlist",
                                                      [("user_id", uid)], c, expect: ["playlists"])
                if pub.isEmpty { errs.append("user/playlist 返回空") }
                add(pub)
            }
        } catch { errs.append("me/user/playlist：\((error as? APIError)?.msg ?? error.localizedDescription)") }
        if !merged.isEmpty { return merged }
        throw APIError(msg: "汽水歌单拉不到（\(errs.joined(separator: "；"))）。账号页退出汽水重新扫码登录再试")
    }
    static func sodaMapPlaylists(_ list: [[String: Any]]) -> [PlaylistInfo] {
        list.map { d in
            PlaylistInfo(id: "qs-\(str(d["id"]))", rawId: str(d["id"]),
                         name: str(d["title"] ?? d["public_title"] ?? d["name"]), cover: sodaCover(d),
                         count: int(d["count_tracks"] ?? (d["resource_cnt"] as? [String: Any])?["track_cnt"]), platform: "汽水")
        }
    }
    static func sodaTracks(_ c: String, _ id: String) async throws -> [Song] {
        guard sodaHasSession(c) else {
            throw APIError(msg: "汽水登录 cookie 里没有 sessionid/sessionid_ss，账号页退出汽水重新扫码登录")
        }
        // 详情分页：cnt=100 一页，续页游标优先 next_cursor，没有就按
        // 偏移量 cursor=100/200…（musicdl 口径）；按歌曲 id 去重防重复页
        var out: [Song] = []
        var seenIds: Set<String> = []
        var seenCursors: Set<String> = [""]
        var cursor = ""
        var offset = 0
        for _ in 0..<10 {
            let obj: [String: Any]
            do {
                obj = try await sodaHTTP("/luna/pc/playlist/detail",
                                         [("playlist_id", id), ("cursor", cursor), ("cnt", "100")],
                                         c, expect: ["media_resources", "playlist"])
            } catch {
                if !out.isEmpty { break }
                throw error
            }
            let resources = dicts(obj["media_resources"]).isEmpty
                ? dicts((obj["playlist"] as? [String: Any])?["media_resources"]) : dicts(obj["media_resources"])
            var pageCount = 0
            for item in resources where str(item["type"]) == "track" || item["entity"] != nil {
                let entity = item["entity"] as? [String: Any] ?? [:]
                let wrapper = entity["track_wrapper"] as? [String: Any] ?? [:]
                let t = wrapper["track"] as? [String: Any] ?? [:]
                let tid = str(t["id"])
                if tid.isEmpty || seenIds.contains(tid) { continue }
                seenIds.insert(tid); pageCount += 1
                let album = t["album"] as? [String: Any] ?? [:]
                let dur = int(t["duration"])
                out.append(Song(id: "qs\(tid)", title: str(t["name"]),
                                artist: dicts(t["artists"]).map { str($0["name"]) }.joined(separator: "/"),
                                album: str(album["name"]), colors: colors("汽水"),
                                lyrics: [], platform: "汽水", source: "qs",
                                rawId: tid,
                                img: sodaCover(album).isEmpty ? sodaCover(t) : sodaCover(album),
                                durationSec: dur > 10000 ? Double(dur) / 1000 : Double(dur),
                                addedAt: addedAt([item, entity, wrapper, t])))
            }
            if pageCount == 0 { break }
            let next = str(obj["next_cursor"])
            if !next.isEmpty {
                if seenCursors.contains(next) { break }
                seenCursors.insert(next); cursor = next; continue
            }
            // 无 next_cursor：满页才按偏移续拉，不满页说明已到底
            if resources.count < 100 { break }
            offset += 100; cursor = String(offset)
            if seenCursors.contains(cursor) { break }
            seenCursors.insert(cursor)
        }
        if out.isEmpty { throw APIError(msg: "汽水歌单歌曲为空（playlist_id=\(id)，详情接口无 media_resources 或全是非歌曲条目）") }
        return out
    }
}

struct PlaylistsView: View {
    @ObservedObject var p: Player
    @State private var sections: [(String, [PlaylistInfo], String)] = []
    @State private var loading = true
    var body: some View {
        NavigationStack {
            List {
                if loading { HStack { ProgressView(); Text("拉取四家歌单中…") } }
                ForEach(sections, id: \.0) { sec in
                    Section(sec.0) {
                        if !sec.2.isEmpty { Text(sec.2).font(.caption).foregroundStyle(.secondary) }
                        ForEach(sec.1) { pl in
                            HStack {
                            NavigationLink {
                                PlaylistDetailView(p: p, playlist: pl)
                            } label: {
                                HStack {
CoverImage(img: pl.cover, colors: PlatformAPI.colors(pl.platform), size: 48)
                                    VStack(alignment: .leading) {
                                        Text(pl.name).font(.headline)
                                        Text(pl.count > 0 ? "\(pl.count) 首" : pl.platform).font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                            }
                            Button {
                                Haptics.tap()
                                Task {
                                    if let tracks = try? await PlatformAPI.tracks(pl), let first = tracks.first {
                                        p.playSong(first, all: tracks, playlist: pl)
                                    }
                                }
                            } label: {
                                MomentsPlayPauseIcon(playing: false, size: 30, color: .accentColor)
                            }
                            .buttonStyle(MomentsPressStyle(scale: 0.86))
                            }
                        }
                    }
                }
            }.navigationTitle("我的歌单").sheetDismissChevron()
            .toolbar {
                Button { Haptics.tap(); Task { await load() } } label: {
                    HStack(spacing: 5) {
                        MomentsRefreshIcon(spinning: loading, size: 13)
                        Text("刷新")
                    }
                }
                .buttonStyle(MomentsPressStyle())
            }
            .task { await load() }
        }
    }
    func load() async {
        loading = true
        var out: [(String, [PlaylistInfo], String)] = []
        for pf in platforms {
            do {
                let list = try await PlatformAPI.playlists(pf.name)
                out.append((pf.name, list, ""))
            } catch {
                out.append((pf.name, [], (error as? APIError)?.msg ?? error.localizedDescription))
            }
        }
        sections = out; loading = false
    }
}

struct PlaylistDetailView: View {
    @ObservedObject var p: Player
    var playlist: PlaylistInfo
    @State private var tracks: [Song] = []
    @State private var msg = "加载中…"
    @AppStorage("playlistSortMode") private var sortModeRaw = SongSortMode.original.rawValue
    @AppStorage("playlistSortAscending") private var sortAscending = true
    private var displayTracks: [Song] {
        sortedSongs(tracks, mode: SongSortMode(rawValue: sortModeRaw) ?? .original, ascending: sortAscending)
    }
    var body: some View {
        List {
            if !msg.isEmpty { Text(msg).font(.caption).foregroundStyle(.secondary) }
            ForEach(displayTracks) { s in
                SongRow(song: s, p: p) { p.playSong(s, all: displayTracks, playlist: playlist) }
            }
        }.navigationTitle(playlist.name).sheetDismissChevron()
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                SongSortMenu(modeRaw: $sortModeRaw, ascending: $sortAscending)
            }
        }
        .task {
            do {
                tracks = try await PlatformAPI.tracks(playlist)
                msg = tracks.isEmpty ? "没有歌曲" : "\(tracks.count) 首，点歌加入待放并用音源解析播放"
            } catch {
                msg = "拉取失败：\((error as? APIError)?.msg ?? error.localizedDescription)"
            }
        }
    }
}

// MARK: - 音源解析播放链接（lx on request 处理器，action musicUrl）
extension SourceEngine {
    // 音源脚本歌词能力（lx source 的 lyric action）：平台歌词为空或只有
    // 制作信息、跨平台也没补到时最后试。脚本不支持 lyric 会报错/超时，
    // 静默换下一个音源，都不行返回 nil。
    func fetchLyric(song: Song, sources: [String]) async -> String? {
        let enabled = sources.filter { entry in
            let parts = entry.split(separator: "|").map(String.init)
            return parts.count < 4 || parts[3] != "0"
        }
        guard !enabled.isEmpty, !song.source.isEmpty else { return nil }
        for entry in enabled {
            let parts = entry.split(separator: "|").map(String.init)
            guard parts.count >= 2 else { continue }
            do {
                if loadedLink != parts[1] || contexts.isEmpty {
                    let script = try await SourceDownload.fetch(parts[1])
                    if case .failure = await load(script: script, name: parts[0]) { continue }
                    loadedLink = parts[1]
                }
                let text = try await callHandler(song: song, quality: "320k",
                                                 timeoutSec: 10, action: "lyric")
                if text.contains("[") { return text }
            } catch {
                continue
            }
        }
        return nil
    }
    // quality：所选音质（128k/320k/flac）。按所选请求，拿不到自动降级
    // （flac -> 320k -> 128k），降级只在快速失败时下探，超时不叠加等待
    // 返回链接和实际拿到的音质（降级后可能是低一档），缓存按实际音质存
    func resolve(song: Song, sources: [String], quality: String = "320k") async throws -> (url: String, quality: String) {
        let enabled = sources.filter { entry in
            let parts = entry.split(separator: "|").map(String.init)
            return parts.count < 4 || parts[3] != "0"
        }
        guard !enabled.isEmpty else { throw APIError(msg: "还没导入音源，去设置里导入") }
        guard !song.source.isEmpty else { throw APIError(msg: "这首歌没有平台信息，解析不了") }
        var lastErr = ""
        for entry in enabled {
            let parts = entry.split(separator: "|").map(String.init)
            guard parts.count >= 2 else { continue }
            do {
                let name = parts[0]
                if loadedLink != parts[1] || contexts.isEmpty {
                    let script = try await SourceDownload.fetch(parts[1])
                    if case .failure(let e) = await load(script: script, name: name) {
                        lastErr = "\(name)：\(e)"; continue
                    }
                    loadedLink = parts[1]
                }
                // 按所选音质请求；快速失败先同音质重试一次（脚本已把坏线路
                // 冷却，第二遍通常很快），还不行就降一档再试，直到 128k。
                // 超时不降级叠加等待，避免一首歌等好几轮
                var ladder = ["flac", "320k", "128k"]
                if let i = ladder.firstIndex(of: quality) { ladder = Array(ladder[i...]) }
                for (step, q) in ladder.enumerated() {
                    do {
                        return (url: try await callHandler(song: song, quality: q, timeoutSec: step == 0 ? 18 : 12), quality: q)
                    } catch {
                        let m = (error as? APIError)?.msg ?? error.localizedDescription
                        lastErr = "\(name)：\(m)"
                        if m.contains("超时") { break }
                        if step == 0 {
                            do { return (url: try await callHandler(song: song, quality: q, timeoutSec: 12), quality: q) }
                            catch { lastErr = "\(name)：\((error as? APIError)?.msg ?? error.localizedDescription)" }
                        }
                    }
                }
            } catch {
                lastErr = (error as? APIError)?.msg ?? error.localizedDescription
            }
        }
        throw APIError(msg: lastErr.isEmpty ? "音源没返回链接" : lastErr)
    }
    func callHandler(song: Song, quality: String, timeoutSec: Double = 18, action: String = "musicUrl") async throws -> String {
        let info: [String: Any] = [
            "id": song.rawId, "songmid": song.rawId, "hash": song.hash, "media_mid": song.hash,
            "rid": song.rawId, "copyrightId": song.rawId,
            "name": song.title, "title": song.title, "singer": song.artist, "artist": song.artist,
            "albumName": song.album, "album": song.album, "albumId": "", "source": song.source,
            "interval": song.durationSec > 0 ? String(format: "%d:%02d", Int(song.durationSec) / 60, Int(song.durationSec) % 60) : "",
            "img": song.img, "picUrl": song.img,
            "types": [["type": "flac", "size": ""], ["type": "320k", "size": ""], ["type": "128k", "size": ""]],
            "_types": ["flac": ["size": ""], "320k": ["size": ""], "128k": ["size": ""]],
        ]
        let infoJson = String(data: (try? JSONSerialization.data(withJSONObject: info)) ?? Data(), encoding: .utf8) ?? "{}"
        return try await withCheckedThrowingContinuation { cont in
            queue.async {
                guard let ctx = self.contexts.last else {
                    cont.resume(throwing: APIError(msg: "音源没加载")); return
                }
                var resumed = false
                func finish(_ r: Result<String, Error>) {
                    if !resumed { resumed = true; cont.resume(with: r) }
                }
                let doneBlock: @convention(block) (String?, String?) -> Void = { err, url in
                    if let url = url, !url.isEmpty, action != "musicUrl" || url.hasPrefix("http") { finish(.success(url)) }
                    else { finish(.failure(APIError(msg: err ?? "音源没返回链接"))) }
                }
                // 每次调用用独立回调名：共用 __nativeDone 时切歌并发解析会互相
                // 覆盖回调，先后两首的解析都收不到结果，切了歌不播放
                self.handlerSeq += 1
                let cbName = "__nativeDone\(self.handlerSeq)"
                ctx.setObject(doneBlock, forKeyedSubscript: cbName as NSString)
                let js = """
                (function(){
                  try{
                    var h = __lxHandlers['request'];
                    if(!h){ \(cbName)('音源没有 request 处理器', null); return; }
                    var r = h({source:'\(song.source)', action:'\(action)', info:{type:'\(quality)', musicInfo:\(infoJson)}});
                    Promise.resolve(r).then(function(u){
                      if(typeof u === 'string'){ \(cbName)(null, u); }
                      else if(u && (u.lyric || u.lrc)){ \(cbName)(null, u.lyric || u.lrc); }
                      else if(u && u.url){ \(cbName)(null, u.url); }
                      else if(u && u.data && (u.data.lyric || u.data.lrc)){ \(cbName)(null, u.data.lyric || u.data.lrc); }
                      else if(u && u.data && u.data.url){ \(cbName)(null, u.data.url); }
                      else { \(cbName)('音源返回了非链接：' + JSON.stringify(u).slice(0,120), null); }
                    }).catch(function(e){ \(cbName)(String((e && e.message) || e), null); });
                  }catch(e){ \(cbName)(String((e && e.message) || e), null); }
                })();
                """
                let logStart = self.requestLog.count
                ctx.evaluateScript(js)
                self.queue.asyncAfter(deadline: .now() + timeoutSec) {
                    let tail = self.requestLog.dropFirst(logStart).suffix(4).joined(separator: "；")
                    finish(.failure(APIError(msg: "解析超时（\(Int(timeoutSec)) 秒）" + (tail.isEmpty ? "，脚本没发请求" : "，最近请求：\(tail)"))))
                }
            }
        }
    }
}

enum SourceDownload {
    static func fetch(_ link: String) async throws -> String {
        var candidates: [String] = []
        if let m = mirror(link) { candidates.append(m) }
        candidates.append(link)
        var lastErr = ""
        for c in candidates {
            guard let url = URL(string: c) else { continue }
            var req = URLRequest(url: url); req.timeoutInterval = 8
            req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X)", forHTTPHeaderField: "User-Agent")
            do {
                let (data, resp) = try await URLSession.shared.data(for: req)
                let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
                let text = String(data: data, encoding: .utf8) ?? ""
                let head = text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(1)
                if code == 200, head != "{", head != "<", text.count > 100 { return text }
                lastErr = "HTTP \(code)，下载到的不是脚本"
            } catch { lastErr = error.localizedDescription }
        }
        throw APIError(msg: "音源下载失败：\(lastErr)")
    }
    static func mirror(_ s: String) -> String? {
        let parts = s.replacingOccurrences(of: "https://raw.githubusercontent.com/", with: "")
            .split(separator: "/").map(String.init)
        guard s.contains("raw.githubusercontent.com"), parts.count >= 4 else { return nil }
        return "https://cdn.jsdelivr.net/gh/\(parts[0])/\(parts[1])@\(parts[2])/\(parts[3...].joined(separator: "/"))"
    }
}


@main struct CMusicApp: App {
    var body: some Scene { WindowGroup{ ContentView() } }
}
