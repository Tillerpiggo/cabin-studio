import AppKit
import simd

// `--screens --model-ui [NAME…]`: every instrument made of models in the studio, then
// the Exhibit's choice of models and an import that lands on its track.
func modelUI(_ e:Editor,_ capture:(String)throws->Void)throws {
    func check(_ ok:Bool,_ what:String)throws {if !ok {throw Problem("Models: "+what)};print("ok  "+what)}
    e.window?.setContentSize(NSSize(width:1440,height:950))
    func paint(_ v:NSView) {let rep=v.bitmapImageRepForCachingDisplay(in:v.bounds)!;v.cacheDisplay(in:v.bounds,to:rep)}
    let only=CommandLine.arguments.dropFirst().filter{!$0.hasPrefix("-")}.map{$0.lowercased()}
    for s in stagings where only.isEmpty || only.contains(s.name.lowercased()) {
        e.saved=e.p;e.replace(s.demo());e.until=0
        let demo=e.p,r=e.p.tracks.firstIndex{$0.instrument==s.id}!
        try check(e.selected==r && e.scene.visualOnly,"\(s.name) opens on its own track")
        e.seek(s.still);try capture(s.name+"Studio")
        e.openPlugin(r)
        guard let view=e.plugins[demo.tracks[r].midi!.id]?.view else{throw Problem("No \(s.name) window")}
        for j in 1..<s.looks.count {
            paint(view)
            guard let z=view.zones.first(where:{$0.help.hasPrefix(s.lookHints[j])}) else{throw Problem("No control: "+s.lookHints[j])}
            z.action(z.rect.origin,true)
            try check(e.p.tracks[r].helixMode==j,"\(s.name) changes to \(s.looks[j])")
        }
        try e.p.validate()
        view.printing=true;let rep=view.bitmapImageRepForCachingDisplay(in:view.bounds)!;view.cacheDisplay(in:view.bounds,to:rep);view.printing=false
        try png(rep.cgImage!,"build/Plugin-\(s.name).png")
        for panel in e.plugins.values {panel.close()}
        for _ in 1..<s.looks.count {e.restore()}
        try check(e.p==demo,"\(s.name) comes back with undo")
        try liveMatchesExport(e.scene,s.still)
        e.saved=e.p;e.replace(Project(name:"Untitled"));e.addAtEnd(s.id)
        let lane=e.p.tracks.count-1
        e.arm();e.press(lane,60,1,"a");e.release("a");e.press(lane,64,0.8,"b");e.release("b");e.stop()
        try check(e.p.tracks[lane].midi!.notes.map(\.pitch)==[60,64] && e.scene.synthNotes([]).isEmpty,"\(s.name) records what is played, without a sound")
    }
    // The menu of models, and a model file that is dropped on the window.
    let files=FileManager.default,desk=files.temporaryDirectory.appendingPathComponent("cabin-model-ui-\(getpid())"),before=Models.folder
    Models.folder=desk.appendingPathComponent("Models");Models.forget()
    defer{Models.folder=before;Models.forget();try? files.removeItem(at:desk)}
    try files.createDirectory(at:desk,withIntermediateDirectories:true)
    let file=desk.appendingPathComponent("anything.prop")
    try files.copyItem(at:Models.url("planet")!,to:file)
    func settle()throws {
        let limit=Date(timeIntervalSinceNow:30)
        while e.importing != nil {if Date()>limit {throw Problem("Models: the import never ended")};RunLoop.main.run(until:Date(timeIntervalSinceNow:0.01))}
    }
    e.saved=e.p;e.replace(Project(name:"Untitled"));let start=e.p
    e.load(file)
    try check(e.importing != nil,"a model file starts an import");try settle()
    let r=e.p.tracks.count-1,mine=e.p.tracks[r].modelID
    try check(e.p.tracks.count==start.tracks.count+1 && e.p.tracks[r].instrument==exhibitID && e.p.tracks[r].name=="Ringed Planet" && Models.url(mine) != nil && e.selected==r,"it stands on a new Exhibit track with its own name")
    try check(e.modelItems(mine){_ in}.last?.title=="My Models" && e.modelItems(mine){_ in}.last?.children.first?.on==true,"the menu lists it under My Models")
    e.openPlugin(r)
    guard let view=e.plugins[e.p.tracks[r].midi!.id]?.view else{throw Problem("No Exhibit window")}
    paint(view)
    guard let z=view.zones.first(where:{$0.help.hasPrefix("Choose what stands")}) else{throw Problem("No model menu")}
    z.action(z.rect.origin,true)
    try check(e.activeMenu?.items.contains{$0.title=="My Models"}==true,"the instrument window opens the menu of models")
    for (k,path) in [["Creatures"],["My Models"]].enumerated() {
        e.activeMenu!.open(path)
        for (j,panel) in e.activeMenu!.panels.enumerated() {
            let v=panel.view,rep=v.bitmapImageRepForCachingDisplay(in:v.bounds)!;v.cacheDisplay(in:v.bounds,to:rep);try png(rep.cgImage!,"build/ModelMenu\(k)-\(j).png")
        }
    }
    try check(e.pick("Creatures","Manta Ray") && e.p.tracks[r].modelID=="ray" && e.p.tracks[r].name=="Manta Ray","a click changes the model and the name")
    e.restore();try check(e.p.tracks[r].modelID==mine,"undo brings the model back")
    // Importing from the instrument's window keeps the track.
    let count=e.p.tracks.count
    e.importModel(file,into:r);try settle()
    try check(e.p.tracks.count==count && e.p.tracks[r].modelID==mine,"importing from the window changes this track")
    e.importModel(Models.url("lotus")!,into:r);try settle()
    let lotus=e.p.tracks[r].modelID
    try check(e.p.tracks.count==count && lotus.hasPrefix("lotus-"),"and shows the new model at once")
    // Reading a changed file again replaces the model everywhere.
    e.duplicateTrack(r);e.importModel(file,instead:lotus);try settle()
    try check(e.p.tracks.filter{$0.instrument==exhibitID}.allSatisfy{$0.modelID==mine},"Reload changes every track with that model")
    for panel in e.plugins.values {panel.close()}
    e.saved=e.p
}
