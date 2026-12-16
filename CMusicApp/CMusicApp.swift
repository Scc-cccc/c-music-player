import SwiftUI
import AVFoundation
import JavaScriptCore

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
    private var engine=AVAudioEngine(); private var node=AVAudioPlayerNode()
    private var timer:Timer?; private var startDate=Date(); private var elapsed:Double=0
    var song:Song{ queue[min(index,max(0,queue.count-1))] }
    var duration:Double{48}
    init(){ engine.attach(node); engine.connect(node,to:engine.mainMixerNode,format:nil) }
    func toggle(){ playing ? pause() : play() }
    func play(){
        try? AVAudioSession.sharedInstance().setCategory(.playback); try? AVAudioSession.sharedInstance().setActive(true)
        if !engine.isRunning { try? engine.start() }
        if !node.isPlaying { scheduleTone(); node.play() }
        playing=true; startDate=Date()
        timer?.invalidate(); timer=Timer.scheduledTimer(withTimeInterval:0.25,repeats:true){[weak self] _ in
            Task{@MainActor in guard let s=self,s.playing else{return}
                s.progress=min(1,(s.elapsed+Date().timeIntervalSince(s.startDate))/s.duration)
                if s.progress>=1 { s.next() } } }
    }
    func pause(){ elapsed+=Date().timeIntervalSince(startDate); node.pause(); playing=false; timer?.invalidate() }
    func seek(_ p:Double){ elapsed=p*duration; progress=p; if playing{startDate=Date()} }
    func next(){ index=(index+1)%queue.count; restart() }
    func prev(){ index=(index-1+queue.count)%queue.count; restart() }
    func jump(_ i:Int){ index=i; restart() }
    private func restart(){ elapsed=0; progress=0; node.stop(); if playing{ scheduleTone(); node.play(); startDate=Date() } }
    private func scheduleTone(){
        let sr=44100.0; let fmt=AVAudioFormat(standardFormatWithSampleRate:sr,channels:1)!
        let frames=AVAudioFrameCount(sr*duration)
        guard let buf=AVAudioPCMBuffer(pcmFormat:fmt,frameCapacity:frames) else{return}
        buf.frameLength=frames; let ch=buf.floatChannelData![0]
        let base=[261.6,293.7,329.6,349.2][index%4]
        let notes=[1.0,1.25,1.5,2.0,1.5,1.25]
        for i in 0..<Int(frames){
            let t=Double(i)/sr; let f=base*notes[Int(t/2)%notes.count]
            let env=min(1.0, t/0.5)*min(1.0,(duration-t)/2)
            ch[i]=Float(sin(2*Double.pi*f*t)*0.18*env + sin(2*Double.pi*f*2*t)*0.05*env)
        }
        node.scheduleBuffer(buf,at:nil,options:[],completionHandler:nil)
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

struct AccountView: View {
    var body: some View {
        NavigationStack{
            List(["网易云","QQ音乐","酷狗","汽水"],id:\.self){ name in
                HStack{ Text(name); Spacer(); Button("登录"){} }
            }.navigationTitle("账号")
        }
    }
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
    @State private var link=""; @State private var msg=""
    var body: some View {
        NavigationStack{
            Form{
                Section("音源"){
                    TextField("音源链接（.js 脚本地址）",text:$link).autocorrectionDisabled()
                    Button("从链接导入"){ Task{ await importSource() } }
                    Button("填入示例链接"){ link="https://raw.githubusercontent.com/dialen2/lx-music-source/main/lx-source.js" }
                    if !msg.isEmpty{ Text(msg).font(.caption).foregroundStyle(.secondary) }
                    ForEach(p.sources,id:\.self){ s in Text(s).font(.caption).lineLimit(1) }
                        .onDelete{ p.sources.remove(atOffsets:$0); UserDefaults.standard.set(p.sources,forKey:"sources") }
                }
                Section("关于"){ Text("C Music v1 原型") }
            }.navigationTitle("设置")
        }
    }
    func importSource() async {
        guard let url=URL(string:link), let (data,_)=try? await URLSession.shared.data(from:url),
              let js=String(data:data,encoding:.utf8) else { msg="导入失败，链接打不开"; return }
        // JavaScriptCore 沙箱试运行，验证脚本可加载
        let ctx=JSContext()!
        ctx.evaluateScript("var lx={EVENT_NAMES:{request:'request',inited:'inited'},on:function(){},send:function(){},request:function(u,o,cb){}};")
        ctx.evaluateScript(js)
        if let ex=ctx.exception { msg="脚本运行报错：\(ex)"; return }
        if !p.sources.contains(link){ p.sources.append(link); UserDefaults.standard.set(p.sources,forKey:"sources") }
        msg="导入成功（解析播放下一版接）"
    }
}

@main struct CMusicApp: App {
    var body: some Scene { WindowGroup{ ContentView() } }
}
