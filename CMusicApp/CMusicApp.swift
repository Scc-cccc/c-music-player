import SwiftUI
import AVFoundation
import JavaScriptCore
import WebKit

struct Song: Identifiable, Codable, Hashable {
    var id: String; var title: String; var artist: String; var album: String
    var colors: [String]; var lyrics: [String]; var platform: String = "演示"
    var url: String? = nil
}

let demoSongs: [Song] = [
    Song(id:"1",title:"落日电台",artist:"晚风合唱团",album:"黄昏",colors:["F59E0B","7C3AED","EC4899"],lyrics:["黄昏把海面染成橘子汽水","晚风路过小镇的屋顶","像极了我们没说完的话","帆船把影子拖得很长","灯火一盏一盏亮起来"]),
    Song(id:"2",title:"深海来信",artist:"蓝鲸乐队",album:"深海",colors:["0EA5E9","164E63","22D3EE"],lyrics:["海底的信漂了三千里","字迹被潮汐慢慢洗去","你说等春天再拆开看","可春天早就沉进海里"]),
    Song(id:"3",title:"霓虹雨",artist:"夜行者",album:"城市",colors:["A855F7","EC4899","312E81"],lyrics:["霓虹在雨里开成花","街道把影子拉得很长","我们淋着雨也不说话","心跳比鼓点还要响"]),
    Song(id:"4",title:"青柠清晨",artist:"小满",album:"清晨",colors:["84CC16","FEF08A","10B981"],lyrics:["青柠的香气飘进窗","清晨把梦轻轻叫醒","你笑着说今天很好","阳光落在你的肩膀"]),
]

func hex(_ s:String)->Color{
    var v:UInt64=0; Scanner(string:s).scanHexInt64(&v)
    return Color(red:Double((v>>16)&255)/255,green:Double((v>>8)&255)/255,blue:Double(v&255)/255)
}

@MainActor final class Player: ObservableObject {
    @Published var queue:[Song]=demoSongs
    @Published var index=0
    @Published var playing=false
    @Published var progress:Double=0
    @Published var favorites:Set<String>=Set(UserDefaults.standard.stringArray(forKey:"favs") ?? [])
    @Published var sources:[String]=UserDefaults.standard.stringArray(forKey:"sources") ?? []
    // 用 AVAudioPlayer 播内存生成的 wav，不再用 AVAudioEngine：
    // 旧写法把 44100 单声道 buffer schedule 到默认格式(立体声)连接的 node 上，格式不一致直接崩。
    private var audio:AVAudioPlayer?
    private var loadedIndex = -1
    private var timer:Timer?
    private var wavCache:[Int:Data]=[:]
    var song:Song{ queue[min(index,max(0,queue.count-1))] }
    var duration:Double{48}
    func toggle(){ playing ? pause() : play() }
    func play(){
        guard !queue.isEmpty else{return}
        try? AVAudioSession.sharedInstance().setCategory(.playback)
        try? AVAudioSession.sharedInstance().setActive(true)
        if audio==nil || loadedIndex != index { loadCurrent() }
        guard let a=audio else{ playing=false; return }
        if a.currentTime>=duration-0.1 { a.currentTime=0 }
        a.play(); playing=true; startTimer()
    }
    func pause(){ audio?.pause(); playing=false; timer?.invalidate() }
    func seek(_ p:Double){
        progress=min(1,max(0,p))
        if audio==nil || loadedIndex != index { loadCurrent() }
        audio?.currentTime=progress*duration
    }
    func next(){ guard !queue.isEmpty else{return}; index=(index+1)%queue.count; restart() }
    func prev(){ guard !queue.isEmpty else{return}; index=(index-1+queue.count)%queue.count; restart() }
    func jump(_ i:Int){ guard queue.indices.contains(i) else{return}; index=i; restart() }
    private func restart(){
        progress=0; loadCurrent()
        if playing { audio?.play(); startTimer() }
    }
    private func loadCurrent(){
        audio?.stop(); audio=nil; loadedIndex=index
        let data=wavCache[index] ?? makeWav(index)
        wavCache[index]=data
        audio=try? AVAudioPlayer(data:data)
        audio?.prepareToPlay()
    }
    private func startTimer(){
        timer?.invalidate()
        timer=Timer.scheduledTimer(withTimeInterval:0.25,repeats:true){[weak self] _ in
            Task{@MainActor in guard let s=self,s.playing,let a=s.audio else{return}
                s.progress=min(1,a.currentTime/s.duration)
                if !a.isPlaying && a.currentTime>=s.duration-0.3 { s.next() } } }
    }
    // 生成 16bit 单声道 wav 数据（演示氛围音），AVAudioPlayer 直接播，无格式协商问题
    private func makeWav(_ idx:Int)->Data{
        let sr=22050; let frames=sr*Int(duration)
        var data=Data(); data.reserveCapacity(44+frames*2)
        func u32(_ v:UInt32){ var x=v.littleEndian; withUnsafeBytes(of:&x){data.append(contentsOf:$0)} }
        func u16(_ v:UInt16){ var x=v.littleEndian; withUnsafeBytes(of:&x){data.append(contentsOf:$0)} }
        data.append("RIFF".data(using:.ascii)!); u32(UInt32(36+frames*2))
        data.append("WAVEfmt ".data(using:.ascii)!); u32(16); u16(1); u16(1)
        u32(UInt32(sr)); u32(UInt32(sr*2)); u16(2); u16(16)
        data.append("data".data(using:.ascii)!); u32(UInt32(frames*2))
        let base=[261.6,293.7,329.6,349.2][idx%4]
        let notes=[1.0,1.25,1.5,2.0,1.5,1.25]
        var samples=[Int16](); samples.reserveCapacity(frames)
        for i in 0..<frames{
            let t=Double(i)/Double(sr); let f=base*notes[Int(t/2)%notes.count]
            let env=min(1.0,t/0.5)*min(1.0,(duration-t)/2)
            let v=sin(2*Double.pi*f*t)*0.18*env + sin(2*Double.pi*f*2*t)*0.05*env
            samples.append(Int16(max(-1,min(1,v))*32767))
        }
        samples.withUnsafeBufferPointer{ data.append(Data(buffer:$0)) }
        return data
    }
    func toggleFav(_ s:Song){ if favorites.contains(s.id){favorites.remove(s.id)}else{favorites.insert(s.id)}
        UserDefaults.standard.set(Array(favorites),forKey:"favs") }
}

struct SpringButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed ? 0.88 : 1)
            .animation(.spring(response:0.3,dampingFraction:0.45),value:configuration.isPressed)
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

struct Vinyl: View {
    var song:Song; var playing:Bool
    @State private var angle:Double=0
    var d:CGFloat{ min(UIScreen.main.bounds.width*0.68,272) }
    var body: some View {
        ZStack{
            Circle().fill(Color.black.opacity(0.92)).frame(width:d,height:d)
                .shadow(color:hex(song.colors.first ?? "7C3AED").opacity(0.65),radius:playing ? 36:12,y:16)
            ForEach(0..<7,id:\.self){i in Circle().stroke(Color.white.opacity(0.08),lineWidth:1).frame(width:d*CGFloat(0.93-Double(i)*0.075),height:d*CGFloat(0.93-Double(i)*0.075))}
            Circle().fill(LinearGradient(colors:song.colors.map(hex),startPoint:.topLeading,endPoint:.bottomTrailing)).frame(width:d*0.41,height:d*0.41)
            Circle().fill(Color.white).frame(width:14,height:14)
        }
        .rotationEffect(.degrees(angle))
        .scaleEffect(playing ? 1 : 0.85)
        .animation(.spring(response:0.55,dampingFraction:0.55),value:playing)
        .onChange(of:playing){ _,p in
            if p { withAnimation(.linear(duration:14).repeatForever(autoreverses:false)){ angle+=360 } }
            else { withAnimation(.easeOut(duration:0.4)){ angle=angle } }
        }
        .overlay(alignment:.topTrailing){
            Capsule().fill(Color.white.opacity(0.85)).frame(width:4,height:d*0.42)
                .rotationEffect(.degrees(playing ? 24 : 8),anchor:.top)
                .offset(x:-14,y:-20)
                .animation(.spring(response:0.6,dampingFraction:0.7),value:playing)
        }
    }
}

enum Sheet: Identifiable { case account,search,library,settings,queue,playlists,favorites
    var id:Int{hashValue} }

struct ContentView: View {
    @StateObject var p=Player()
    @State private var sheet:Sheet?
    var body: some View {
        ZStack{
            MeshBG(colors:p.song.colors)
            VStack(spacing:10){
                Spacer().frame(height:26)
                Vinyl(song:p.song,playing:p.playing)
                VStack(spacing:5){
                    Text(p.song.title).font(.system(size:26,weight:.bold)).foregroundStyle(.white)
                    Text("\(p.song.artist) · \(p.song.album)").font(.system(size:15)).foregroundStyle(.white.opacity(0.75))
                    HStack(spacing:7){ ForEach(p.song.colors,id:\.self){c in Circle().fill(hex(c)).frame(width:12,height:12)}
                        Text("封面取色").font(.caption).foregroundStyle(.white.opacity(0.6)) }
                }
                LyricsView(song:p.song,progress:p.progress)
                VStack(spacing:8){
                    Slider(value:Binding(get:{p.progress},set:{p.seek($0)}),in:0...1).tint(.white)
                    HStack{ Text(fmt(p.progress*p.duration)); Spacer(); Text(fmt(p.duration)) }
                        .font(.caption).foregroundStyle(.white.opacity(0.7))
                }.padding(.horizontal,24)
                HStack{
                    Button{p.toggleFav(p.song)}label:{Image(systemName:p.favorites.contains(p.song.id) ? "heart.fill":"heart").font(.system(size:17)).frame(width:36,height:36).foregroundStyle(.white)}
                        .buttonStyle(SpringButton())
                    Spacer()
                    HStack(spacing:28){
                        Button{p.prev()}label:{Image(systemName:"backward.fill").font(.system(size:26)).frame(width:44,height:44).foregroundStyle(.white)}.buttonStyle(SpringButton())
                        Button{p.toggle()}label:{Image(systemName:p.playing ? "pause.circle.fill":"play.circle.fill").font(.system(size:64)).foregroundStyle(.white)}.buttonStyle(SpringButton())
                        Button{p.next()}label:{Image(systemName:"forward.fill").font(.system(size:26)).frame(width:44,height:44).foregroundStyle(.white)}.buttonStyle(SpringButton())
                    }
                    Spacer()
                    Button{sheet = .queue}label:{Image(systemName:"list.bullet").font(.system(size:17)).frame(width:36,height:36).foregroundStyle(.white)}.buttonStyle(SpringButton())
                }.padding(.horizontal,24).padding(.bottom,10)
            }
            VStack(spacing:10){
                iconBtn("person"){sheet = .account}
                iconBtn("magnifyingglass"){sheet = .search}
                iconBtn("opticaldisc"){sheet = .library}
                iconBtn("gearshape"){sheet = .settings}
            }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topTrailing)
            .padding(.trailing,16).padding(.top,6)
        }
        .sheet(item:$sheet){ s in
            switch s{
            case .account: AccountView()
            case .search: SearchView(p:p)
            case .library: LibraryView(p:p,sheet:$sheet)
            case .settings: SettingsView(p:p)
            case .queue: QueueView(p:p)
            case .playlists: PlaylistsView()
            case .favorites: FavoritesView(p:p)
            }
        }
    }
    func fmt(_ t:Double)->String{ String(format:"%d:%02d",Int(t)/60,Int(t)%60) }
    func iconBtn(_ name:String,action:@escaping ()->Void)->some View{
        Button(action:action){ Image(systemName:name).font(.system(size:17)).foregroundStyle(.white)
            .frame(width:40,height:40).background(.white.opacity(0.16),in:Circle()) }
        .buttonStyle(SpringButton())
    }
}

struct LyricsView: View {
    var song:Song; var progress:Double
    var body: some View {
        let cur=min(song.lyrics.count-1,Int(progress*Double(song.lyrics.count)))
        VStack(alignment:.leading,spacing:8){
            ForEach(Array(song.lyrics.enumerated()),id:\.offset){ i,line in
                Text(line).font(.system(size:i==cur ? 24:19,weight:.bold))
                    .foregroundStyle(.white.opacity(i==cur ? 1:0.45))
                    .blur(radius:i==cur ? 0:1.2)
                    .shadow(color:i==cur ? .white.opacity(0.6):.clear,radius:8)
            }
        }.frame(maxWidth:.infinity,alignment:.leading).padding(.horizontal,24)
        .animation(.spring(response:0.45,dampingFraction:0.7),value:cur)
    }
}

struct SongRow: View {
    var song:Song; var p:Player; var action:()->Void
    var body: some View {
        HStack{
            RoundedRectangle(cornerRadius:10).fill(LinearGradient(colors:song.colors.map(hex),startPoint:.topLeading,endPoint:.bottomTrailing)).frame(width:48,height:48)
            VStack(alignment:.leading){ Text(song.title).font(.headline); Text("\(song.artist) · \(song.platform)").font(.caption).foregroundStyle(.secondary) }
            Spacer()
            Button{p.toggleFav(song)}label:{Image(systemName:p.favorites.contains(song.id) ? "heart.fill":"heart")}
        }.contentShape(Rectangle()).onTapGesture{action()}
    }
}

struct LibraryView: View {
    @ObservedObject var p:Player; @Binding var sheet:Sheet?
    @State private var tab=0
    var body: some View {
        NavigationStack{
            VStack{
                HStack(spacing:14){
                    Button{sheet = .playlists}label:{card("我的歌单","music.note.list")}
                    Button{sheet = .favorites}label:{card("我的收藏","heart.fill")}
                }.padding(.horizontal)
                Picker("",selection:$tab){ Text("专辑墙").tag(0); Text("歌手").tag(1); Text("曲目").tag(2) }
                    .pickerStyle(.segmented).padding(.horizontal)
                if tab==0{
                    ScrollView{ LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible())],spacing:16){
                        ForEach(demoSongs){ s in
                            VStack(alignment:.leading){
                                RoundedRectangle(cornerRadius:18).fill(LinearGradient(colors:s.colors.map(hex),startPoint:.topLeading,endPoint:.bottomTrailing)).frame(height:150)
                                Text(s.album).font(.headline); Text(s.artist).font(.caption).foregroundStyle(.secondary)
                            }.onTapGesture{ if let i=p.queue.firstIndex(of:s){p.jump(i);p.play()} }
                        } }.padding() }
                } else if tab==1{
                    List(Array(Set(demoSongs.map(\.artist))),id:\.self){ a in
                        NavigationLink(a){ List(demoSongs.filter{$0.artist==a}){ s in SongRow(song:s,p:p){ if let i=p.queue.firstIndex(of:s){p.jump(i);p.play()} } } }
                    }
                } else {
                    List(demoSongs){ s in SongRow(song:s,p:p){ if let i=p.queue.firstIndex(of:s){p.jump(i);p.play()} } }
                }
            }.navigationTitle("曲库")
        }
    }
    func card(_ t:String,_ icon:String)->some View{
        HStack{ Image(systemName:icon); Text(t).bold() }.frame(maxWidth:.infinity).padding()
            .background(.ultraThinMaterial,in:RoundedRectangle(cornerRadius:18))
    }
}

struct QueueView: View {
    @ObservedObject var p:Player
    var body: some View {
        NavigationStack{
            List{
                ForEach(Array(p.queue.enumerated()),id:\.element.id){ i,s in
                    HStack{ SongRow(song:s,p:p){p.jump(i);p.play()}
                        if i==p.index{ Text("正在播放").font(.caption).foregroundStyle(.green) }
                        else if i==p.index+1{ Text("下一首").font(.caption).foregroundStyle(.secondary) } }
                }.onDelete{ p.queue.remove(atOffsets:$0) }
            }.navigationTitle("待放歌单")
            .toolbar{ Button("清空"){ let cur=p.song; p.queue=[cur]; p.index=0 } }
        }
    }
}

struct FavoritesView: View {
    @ObservedObject var p:Player
    var body: some View {
        NavigationStack{
            List(demoSongs.filter{p.favorites.contains($0.id)}){ s in
                SongRow(song:s,p:p){ if let i=p.queue.firstIndex(of:s){p.jump(i);p.play()} }
            }.navigationTitle("我的收藏")
            .overlay{ if p.favorites.isEmpty{ Text("还没有收藏，点爱心收藏歌曲").foregroundStyle(.secondary) } }
        }
    }
}

struct PlaylistsView: View {
    var body: some View {
        NavigationStack{
            List(["网易云","QQ音乐","酷狗","汽水"],id:\.self){ name in
                HStack{ Text(name); Spacer(); Text("未登录").foregroundStyle(.secondary) }
            }.navigationTitle("我的歌单")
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

struct AccountView: View {
    @State private var loginPlatform:Platform?
    @State private var refresh=0
    var body: some View {
        NavigationStack{
            List(platforms){ pf in
                HStack{
                    VStack(alignment:.leading,spacing:3){
                        Text(pf.name)
                        Text(isLoggedIn(pf) ? "已登录（cookie 已存本地）" : "未登录")
                            .font(.caption).foregroundStyle(isLoggedIn(pf) ? .green : .secondary)
                    }
                    Spacer()
                    if isLoggedIn(pf){
                        Button("退出"){ logout(pf) }.foregroundStyle(.red)
                    }
                    Button(isLoggedIn(pf) ? "重新登录" : "登录"){ loginPlatform=pf }
                }
            }.navigationTitle("账号")
            .id(refresh)
            .sheet(item:$loginPlatform,onDismiss:{refresh+=1}){ pf in WebLoginView(platform:pf) }
        }
    }
    func isLoggedIn(_ pf:Platform)->Bool{ UserDefaults.standard.bool(forKey:"login_\(pf.name)") }
    func logout(_ pf:Platform){
        UserDefaults.standard.removeObject(forKey:"login_\(pf.name)")
        UserDefaults.standard.removeObject(forKey:"cookie_\(pf.name)")
        let store=WKWebsiteDataStore.default().httpCookieStore
        store.getAllCookies{ cookies in
            for c in cookies where c.domain.contains(pf.domain){ store.delete(c) }
        }
        refresh+=1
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
                    self.msg="已检测到登录，cookie 已存本地（\(mine.count) 个）。点完成返回。"
                } else if !auto{
                    self.msg="还没检测到登录 cookie。请先在页面里完成登录，再点「检测登录状态」。"
                }
            }
        }
    }
}

struct WebLoginView: View {
    @StateObject var model:LoginModel
    @Environment(\.dismiss) var dismiss
    init(platform:Platform){ _model=StateObject(wrappedValue:LoginModel(platform)) }
    var body: some View {
        NavigationStack{
            VStack(spacing:0){
                WebViewBox(model:model)
                Text(model.msg).font(.caption).foregroundStyle(.secondary)
                    .frame(maxWidth:.infinity,alignment:.leading).padding(10)
                HStack(spacing:14){
                    Button("刷新"){ model.webView?.reload() }
                    Button("检测登录状态"){ model.check() }.bold()
                }.padding(.bottom,12)
            }.navigationTitle("\(model.platform.name)登录")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar{ ToolbarItem(placement:.confirmationAction){ Button("完成"){ dismiss() } } }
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
        w.allowsMagnification=true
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
    var body: some View {
        NavigationStack{
            VStack{
                Picker("",selection:$platform){ ForEach(["网易云","QQ音乐","酷狗","汽水"],id:\.self){Text($0).tag($0)} }
                    .pickerStyle(.segmented).padding(.horizontal)
                if !msg.isEmpty{ Text(msg).font(.caption).foregroundStyle(.secondary).padding(.horizontal) }
                List(results){ s in SongRow(song:s,p:p){ p.queue.append(s); p.jump(p.queue.count-1); p.play() } }
            }.navigationTitle("搜索")
            .searchable(text:$q,prompt:"搜歌曲")
            .onSubmit(of:.search){ Task{ await search() } }
        }
    }
    func search() async {
        msg="搜索中…"
        // 网易云公开搜索接口（其余平台 v1 占位提示）
        guard platform=="网易云" else { msg="\(platform)搜索 v1 占位，先用网易云或导入音源"; results=[]; return }
        let enc=q.addingPercentEncoding(withAllowedCharacters:.urlQueryAllowed) ?? q
        guard let url=URL(string:"https://music.163.com/api/search/get/web?csrf_token=&hlpretag=&hlposttag=&s=\(enc)&type=1&offset=0&total=true&limit=20"),
              let (data,_)=try? await URLSession.shared.data(from:url),
              let obj=try? JSONSerialization.jsonObject(with:data) as? [String:Any],
              let result=obj["result"] as? [String:Any],
              let songs=result["songs"] as? [[String:Any]] else { msg="搜索失败，检查网络"; return }
        results=songs.compactMap{ d in
            guard let id=d["id"] as? Int, let name=d["name"] as? String else{return nil}
            let artists=(d["artists"] as? [[String:Any]])?.compactMap{$0["name"] as? String}.joined(separator:"/") ?? ""
            let album=(d["album"] as? [String:Any])?["name"] as? String ?? ""
            return Song(id:"wy\(id)",title:name,artist:artists,album:album,colors:["EF4444","7C3AED","F59E0B"],lyrics:["（歌词待音源解析）"],platform:"网易云")
        }
        msg=results.isEmpty ? "没搜到" : "点歌曲加入待放（播放需导入音源解析）"
    }
}

struct SettingsView: View {
    @ObservedObject var p:Player
    @State private var link=""; @State private var msg=""; @State private var busy=false
    var body: some View {
        NavigationStack{
            Form{
                Section("音源"){
                    TextField("音源链接（.js 脚本地址）",text:$link).autocorrectionDisabled()
                        .textInputAutocapitalization(.never).keyboardType(.URL)
                    Button(busy ? "导入中…" : "从链接导入"){ Task{ await importSource() } }.disabled(busy)
                    Button("填入示例链接"){ link="https://cdn.jsdelivr.net/gh/dialen2/lx-music-source@main/lx-source.js" }
                    if !msg.isEmpty{ Text(msg).font(.caption).foregroundStyle(.secondary) }
                    ForEach(p.sources,id:\.self){ s in
                        let parts=s.split(separator:"|",maxSplits:2).map(String.init)
                        VStack(alignment:.leading,spacing:2){
                            Text(parts.first ?? s).font(.subheadline)
                            if parts.count>2{ Text(parts[2]).font(.caption).foregroundStyle(.secondary) }
                            Text(parts.count>1 ? parts[1] : s).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }.onDelete{ p.sources.remove(atOffsets:$0); UserDefaults.standard.set(p.sources,forKey:"sources") }
                }
                Section("关于"){ Text("C Music v1 原型") }
            }.navigationTitle("设置")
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

// 落雪音源运行环境：注入 lx 全局对象（on/send/request/utils），request 走 URLSession
final class SourceEngine {
    static let shared=SourceEngine()
    private let queue=DispatchQueue(label:"cmusic.lx")
    private var contexts:[JSContext]=[]   // 保持存活，后续解析播放链接要用
    enum LoadResult{ case success([String]); case failure(String) }
    func load(script:String,name:String) async -> LoadResult {
        await withCheckedContinuation{ cont in
            queue.async{
                var resumed=false
                func finish(_ r:LoadResult){ if !resumed{ resumed=true; cont.resume(returning:r) } }
                guard let ctx=JSContext() else{ finish(.failure("JS 引擎初始化失败")); return }
                self.contexts.append(ctx)
                var initedPlats:[String]?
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
                    if let d=optsJson.data(using:.utf8),
                       let o=try? JSONSerialization.jsonObject(with:d) as? [String:Any]{
                        req.httpMethod=(o["method"] as? String) ?? "GET"
                        req.timeoutInterval=((o["timeout"] as? Double) ?? 15000)/1000
                        if let h=o["headers"] as? [String:Any]{
                            for (k,v) in h{ req.setValue("\(v)",forHTTPHeaderField:k) }
                        }
                        if let b=o["body"] as? String{ req.httpBody=b.data(using:.utf8) }
                        else if let b=o["body"]{ req.httpBody=try? JSONSerialization.data(withJSONObject:b) }
                    }
                    URLSession.shared.dataTask(with:req){ data,resp,err in
                        self.queue.async{
                            if let err{ cb.call(withArguments:[err.localizedDescription,NSNull()]); return }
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
                let shim="""
                var console={log:function(){},warn:function(){},error:function(){}};
                var setTimeout=function(fn,ms){__nativeSetTimeout(fn,ms||0);return 0;};
                var clearTimeout=function(){};
                var btoa=function(s){return __b64enc(s);};
                var atob=function(s){return __b64dec(s);};
                var __lxHandlers={};
                var lx={
                  EVENT_NAMES:{request:'request',inited:'inited',updateAlert:'updateAlert'},
                  env:'mobile',version:'1.0.0',
                  currentScriptInfo:{name:'\(name.replacingOccurrences(of:"'",with:""))'},
                  on:function(n,fn){__lxHandlers[n]=fn;},
                  send:function(n,d){__nativeSend(n,JSON.stringify(d||{}));},
                  request:function(u,o,cb){ if(typeof o==='function'){cb=o;o={};} __nativeRequest(u,JSON.stringify(o||{}),cb); },
                  utils:{buffer:{
                    from:function(s,enc){ return {__s:String(s),__enc:enc||'utf-8'}; },
                    bufToString:function(buf,enc){
                      if(enc==='base64') return __b64enc(buf.__s);
                      if(buf.__enc==='base64') return __b64dec(buf.__s);
                      return buf.__s;
                    }
                  }}
                };
                globalThis.lx=lx;
                """
                ctx.evaluateScript(shim)
                ctx.evaluateScript(script)
                if let ex=ctx.exception{
                    finish(.failure("\(ex)")); return
                }
                // 有些脚本异步 inited，稍等一下
                self.queue.asyncAfter(deadline:.now()+1.5){
                    if let plats=initedPlats, !plats.isEmpty{ finish(.success(plats)) }
                    else{ finish(.failure("脚本跑起来了但没回报支持平台（没收到 inited）")) }
                }
            }
        }
    }
}

@main struct CMusicApp: App {
    var body: some Scene { WindowGroup{ ContentView() } }
}
