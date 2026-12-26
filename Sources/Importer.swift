import AppKit
import CryptoKit
import UniformTypeIdentifiers

// Brings 3D models into the studio. Blender opens the file, out of sight and
// without running any scripts in it, and Resources/Blender/export.py turns what
// it shows into one model. The result is kept in the user's Models folder, so
// Blender is not needed again to play it.
final class Importer {
    static let kinds=["blend","glb","gltf","fbx","obj","stl","ply","usd","usda","usdc","usdz","abc","prop"]
    static func reads(_ url:URL)->Bool {kinds.contains(url.pathExtension.lowercased())}
    static let page=URL(string:"https://www.blender.org/download/")!
    struct NoBlender:LocalizedError {var errorDescription:String? {"Cabin Studio opens 3D files with Blender, which is free. Install Blender, then import the file again."}}
    // Blender wherever it was installed.
    static var blender:URL? {
        let files=FileManager.default,home=files.homeDirectoryForCurrentUser.path
        if let app=NSWorkspace.shared.urlForApplication(withBundleIdentifier:"org.blenderfoundation.blender") {
            let tool=app.appendingPathComponent("Contents/MacOS/Blender")
            if files.isExecutableFile(atPath:tool.path) {return tool}
        }
        return ["/Applications/Blender.app/Contents/MacOS/Blender",home+"/Applications/Blender.app/Contents/MacOS/Blender",
                home+"/Library/Application Support/Steam/steamapps/common/Blender/Blender.app/Contents/MacOS/Blender","/opt/homebrew/bin/blender","/usr/local/bin/blender"]
            .first(where:files.isExecutableFile).map{URL(fileURLWithPath:$0)}
    }
    // "old_radio-final.blend" is called Old Radio Final.
    static func title(_ file:String)->String {
        let words=file.split{!$0.isLetter && !$0.isNumber}.map{$0.prefix(1).uppercased()+$0.dropFirst()}
        return words.isEmpty ? "Model":String(words.joined(separator:" ").prefix(40))
    }

    let url:URL
    private let lock=NSLock()
    private var task:Process?,stopped=false
    init(_ url:URL) {self.url=url}
    var cancelled:Bool {lock.withLock{stopped}}
    func cancel() {lock.withLock{stopped=true;task?.terminate()}}

    // Reads the file and returns the name it is kept under. Takes seconds to
    // minutes, so it runs away from the main thread.
    func run(blender tool:URL?=Importer.blender)throws->String {
        let name=Importer.title(url.deletingPathExtension().lastPathComponent)
        var file:ModelFile
        if url.pathExtension.lowercased()=="prop" {file=try ModelFile(Data(contentsOf:url))}
        else{
            guard let tool else{throw NoBlender()}
            let files=FileManager.default,desk=files.temporaryDirectory.appendingPathComponent("cabin-"+UUID().uuidString)
            try files.createDirectory(at:desk,withIntermediateDirectories:true)
            defer{try? files.removeItem(at:desk)}
            guard let script=Bundle.main.url(forResource:"export",withExtension:"py",subdirectory:"Blender") else{throw Problem("The importer is missing from the app")}
            let out=desk.appendingPathComponent("model.prop"),log=desk.appendingPathComponent("log.txt"),own=url.pathExtension.lowercased()=="blend"
            files.createFile(atPath:log.path,contents:nil)
            let p=Process(),pen=try FileHandle(forWritingTo:log)
            p.executableURL=tool;p.currentDirectoryURL=desk;p.standardOutput=pen;p.standardError=pen;p.standardInput=FileHandle.nullDevice
            // -Y keeps scripts inside the file from running.
            var words=["-b","-Y","--factory-startup","--python-exit-code","4"]
            if own {words.append(url.path)}
            words+=["--python",script.path,"--",out.path,"name="+name]
            if !own {words.append("in="+url.path)}
            p.arguments=words
            try lock.withLock{
                if stopped {throw Problem("Import cancelled")}
                try p.run();task=p
            }
            let limit=Date(timeIntervalSinceNow:900)
            while p.isRunning {
                if Date()>limit {p.terminate();throw Problem("Blender took too long with this file. Try a smaller part of it.")}
                Thread.sleep(forTimeInterval:0.05)
            }
            lock.withLock{task=nil}
            if cancelled {throw Problem("Import cancelled")}
            let said=((try? String(contentsOf:log,encoding:.utf8)) ?? "").components(separatedBy:.newlines)
            if let why=said.last(where:{$0.hasPrefix("CABIN stop ")}) {throw Problem(String(why.dropFirst(11)))}
            guard let data=try? Data(contentsOf:out) else{
                // The last thing that went wrong, without the names of errors.
                let why=said.last{$0.contains("Error: ") && !$0.contains("script failed")}?.components(separatedBy:"Error: ").last?.trimmingCharacters(in:.whitespaces)
                throw Problem("Blender could not read \(url.lastPathComponent)"+(why.map{": "+$0} ?? ". The file may be damaged, or made by a newer version."))
            }
            file=try ModelFile(data)
        }
        file=try Model.finished(file)
        _=try Model(file)
        if cancelled {throw Problem("Import cancelled")}
        return try Models.keep(file,from:url)
    }
}

extension Models {
    // Stores a model and remembers which file it came from.
    static func keep(_ file:ModelFile,from url:URL)throws->String {
        let data=try file.data(),mark=SHA256.hash(data:data).prefix(4).map{String(format:"%02x",$0)}.joined()
        let word=file.head.name.lowercased().split{!$0.isLetter && !$0.isNumber}.joined(separator:"-")
        let id=(word.isEmpty ? "model":word)+"-"+mark
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        let place=folder.appendingPathComponent(id+".prop")
        if !FileManager.default.fileExists(atPath:place.path) {try data.write(to:place,options:.atomic)}
        sources[id]=url.path
        forget(id)
        return id
    }
    // The file a model was imported from, if it is still there.
    static func source(_ id:String)->URL? {
        guard let path=sources[id],FileManager.default.fileExists(atPath:path) else{return nil}
        return URL(fileURLWithPath:path)
    }
    // Imported models, the newest first. Of a file that was read again after a
    // change only the last version is listed. The ones before it stay on disk,
    // for undo and for projects that have them.
    static var mine:[String] {
        let list=sources
        var seen=Set<String>()
        func date(_ id:String)->Date {((try? FileManager.default.attributesOfItem(atPath:folder.appendingPathComponent(id+".prop").path))?[.modificationDate] as? Date) ?? .distantPast}
        return own.map{($0,date($0))}.sorted{$0.1>$1.1}.map(\.0).filter{seen.insert(list[$0] ?? $0).inserted}
    }
    // The studio's own models that stand well by themselves.
    static let shelf:[(name:String,icon:String,ids:[(id:String,title:String,note:String)])]=[
        ("Creatures","fish",[("jelly","Jellyfish","Swims with the beat"),("ray","Manta Ray","Flies in place"),("moth","Moth","Its veins light up")]),
        ("Plants","leaf",[("lotus","Lotus","Opens and closes"),("lantern","Lantern Plant","A lamp on a stem"),("fern","Fern","Light runs along it"),("caps","Mushrooms","Glow from below"),("reeds","Reeds","Tall and thin")]),
        ("Things","shippingbox",[("speaker","Speaker","Its cones move"),("mirrorball","Mirror Ball","Hangs on a chain"),("armillary","Armillary","Rings turn round a sun"),("planet","Ringed Planet","Bands and a ring"),("bubble","Bubble","Thin colored skin")]),
        ("Stones","mountain.2",[("crystal","Crystal","Smoky points on rock"),("moon","Dark Moon","Full of craters"),("stone","Mossy Stone","Heavy and quiet")])]
    static func title(_ id:String)->String {
        if let own=shelf.lazy.flatMap(\.ids).first(where:{$0.id==id}) {return own.title}
        // An import is called after its file, with a mark that tells versions apart.
        var words=id.split(separator:"-");if words.count>1 {words.removeLast()}
        return Importer.title(words.joined(separator:" "))
    }
}

extension Editor {
    // The models by kind, then the user's own.
    func modelItems(_ current:String?=nil,_ pick:@escaping (String)->Void)->[MenuItem] {
        let own=Models.mine,from=Models.sources
        return Models.shelf.map{g in
            MenuItem(g.name,art:.symbol(g.icon),on:g.ids.contains{$0.id==current},children:g.ids.map{m in
                MenuItem(m.title,m.note,art:.model(m.id),on:m.id==current){pick(m.id)}
            })
        }+(own.isEmpty ? []:[MenuItem("My Models",art:.symbol("person.crop.square"),on:own.contains{$0==current},children:own.map{id in
            MenuItem(Models.title(id),from[id].map{($0 as NSString).lastPathComponent} ?? "Imported model",art:.model(id),on:id==current){pick(id)}
        })])
    }
    // A small picture of a model. It is drawn away from the main thread when a
    // menu first asks for it.
    func modelThumb(_ id:String)->CGImage? {
        if let image=modelThumbs[id] {return image}
        guard modelAsked.insert(id).inserted else{return nil}
        func draw()->CGImage? {Models.find(id).flatMap{still(.bench($0,turn:0.55,light:0.7,near:1.12),128)}}
        if CommandLine.arguments.contains("--screens") {modelThumbs[id]=draw();return modelThumbs[id]}
        DispatchQueue.global(qos:.utility).async{
            let image=draw()
            DispatchQueue.main.async{[weak self] in
                guard let self,let image else{return}
                self.modelThumbs[id]=image
                for panel in self.activeMenu?.panels ?? [] {panel.view.needsDisplay=true}
            }
        }
        return nil
    }
    // From a file to a track. Without a row it gets a track of its own.
    func chooseModel(into row:Int?=nil) {
        let panel=NSOpenPanel()
        panel.allowedContentTypes=Importer.kinds.compactMap{UTType(filenameExtension:$0)}
        panel.message="Choose a Blender file, or a model as glTF, FBX, OBJ, STL, PLY, USD or Alembic"
        if panel.runModal() == .OK,let url=panel.url {importModel(url,into:row)}
    }
    // `instead` is the model this one replaces, on every track that has it.
    func importModel(_ url:URL,into row:Int?=nil,instead old:String?=nil) {
        importing?.cancel()
        let job=Importer(url),goal=row.flatMap{p.tracks.indices.contains($0) ? p.tracks[$0].midi?.id:nil},began=now,name=url.lastPathComponent
        importing=job
        func note() {notice="Importing \(name) · \(Int(now-began)) s";until=now+60;redraw()}
        note()
        let clock=Timer(timeInterval:1,repeats:true){[weak self] t in
            if self?.importing===job {note()}else{t.invalidate()}
        }
        RunLoop.main.add(clock,forMode:.common)
        DispatchQueue.global(qos:.userInitiated).async{
            let result=Result{try job.run()}
            DispatchQueue.main.async{[weak self] in
                guard let self else{return}
                // Another import may have taken its place by now.
                guard self.importing===job else{return}
                self.importing=nil;clock.invalidate()
                switch result {
                case .success(let id):self.place(id,on:goal,instead:old)
                case .failure(let e):
                    if job.cancelled {self.message("Import cancelled")}
                    else if e is Importer.NoBlender {self.offerBlender(e)}
                    else{self.message("");self.errorPanel(e)}
                }
            }
        }
    }
    func place(_ id:String,on goal:UUID?,instead old:String?=nil) {
        let name=Models.title(id)
        if let old {
            edit{q in for i in q.tracks.indices where q.tracks[i].model==old {q.tracks[i].model=id}}
            message("\(name) is up to date");return
        }
        if let goal,let r=p.tracks.firstIndex(where:{$0.midi?.id==goal}),p.tracks[r].instrument==exhibitID,p.tracks[r].fx==nil {
            edit{$0.tracks[r].show(id)}
            message("\(p.tracks[r].name) shows \(name)");return
        }
        var fresh=Track.visual(exhibitID)
        fresh.show(id)
        let r=p.tracks.count,end=p.children(nil).count
        edit{q in q.tracks.append(fresh);q.place(.lane(r),in:nil,at:end)}
        all=false;openDock(r);pickLane(r)
        message("Added \(name) · ⌘K for Musical Typing · R to record")
    }
    private func offerBlender(_ e:Error) {
        message("")
        let a=NSAlert();a.messageText="Blender is needed for this";a.informativeText=e.localizedDescription
        a.addButton(withTitle:"Get Blender");a.addButton(withTitle:"Not Now")
        if a.runModal() == .alertFirstButtonReturn {NSWorkspace.shared.open(Importer.page)}
    }
}
extension Track {
    // Shows a model, and is called after it as long as nobody named the track.
    mutating func show(_ id:String) {
        if name==instruments[exhibitID] || name==Models.title(modelID) {name=Models.title(id)}
        model=id==Models.first ? nil:id
    }
}

extension PluginView {
    // The model an Exhibit shows, and a way to fetch it from Blender again.
    func modelRow(_ x:Double,_ y:Double,_ w:Double) {
        let t=track,c=tones[t.color],id=t.modelID,row=self.row,missing=Models.url(id)==nil,source=Models.source(id)
        text("Model",x,y+11,10.5,dim,.semibold)
        let busy=desk.importing != nil,side:Double=source==nil && !busy ? 74:148
        let b=R(x:x+58,y:y,width:w-58-side-4,height:22)
        chip(b,(missing ? "Missing: ":"")+Models.title(id)+"  ⌄",missing ? "This model is not on this Mac. Import it again or choose another":"Choose what stands on the set",false,c){
            let desk=self.desk
            desk.showMenu([MenuItem("Show a model")]+desk.modelItems(id){m in desk.edit{$0.tracks[row].show(m)}}+[.line,
                MenuItem("Import 3D Model…",art:.symbol("square.and.arrow.down")){desk.chooseModel(into:row)},
                MenuItem("Show My Models in Finder",art:.symbol("folder"),enabled:!Models.own.isEmpty){NSWorkspace.shared.open(Models.folder)}],nil,self,P(x:b.minX,y:b.maxY),search:true)
        }
        if busy {
            chip(R(x:x+w-148,y:y,width:144,height:22),"Cancel Import","Stop reading the file",true,c){self.desk.importing?.cancel()}
            return
        }
        chip(R(x:x+w-74,y:y,width:70,height:22),"Import…","Bring in a Blender file or another 3D model",false,c){self.desk.chooseModel(into:row)}
        if let source {
            chip(R(x:x+w-148,y:y,width:70,height:22),"Reload","Read \(source.lastPathComponent) again after changing it",false,c){self.desk.importModel(source,instead:id)}
        }
    }
}
