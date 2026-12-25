import AppKit
import simd

// `--import-check`: a small scene is made in Blender and saved in every kind of
// file, and each has to arrive the same way up and at the same size. Then the
// files that cannot be read, which have to say why.
func checkImport()throws {
    setvbuf(stdout,nil,_IOLBF,0)
    func check(_ ok:Bool,_ what:String)throws {if !ok {throw Problem("Import: "+what)};print("ok  "+what)}
    let files=FileManager.default,desk=files.temporaryDirectory.appendingPathComponent("cabin-import-check-\(getpid())")
    try files.createDirectory(at:desk,withIntermediateDirectories:true)
    // Never the user's own models.
    Models.folder=desk.appendingPathComponent("Models");Models.forget()
    defer{try? files.removeItem(at:desk)}
    guard let tool=Importer.blender else{throw Problem("Install Blender to check the import")}
    let script="""
    import bpy,sys,math
    out=sys.argv[-1]
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.wm.save_as_mainfile(filepath=out+"/nothing.blend")
    def paint(name,color,metal,rough,glow):
        m=bpy.data.materials.new(name);m.use_nodes=True;b=m.node_tree.nodes["Principled BSDF"]
        b.inputs["Base Color"].default_value=(*color,1);b.inputs["Metallic"].default_value=metal;b.inputs["Roughness"].default_value=rough
        b.inputs["Emission Color"].default_value=(*color,1);b.inputs["Emission Strength"].default_value=glow
        return m
    # A tall red tower with a green ball on the side that Blender calls right and front.
    bpy.ops.mesh.primitive_cube_add(size=1,location=(0,0,2));tower=bpy.context.object;tower.name="Tower";tower.scale=(1,1,4);tower.data.materials.append(paint("Red metal",(0.8,0.05,0.02),1,0.2,0))
    bpy.ops.mesh.primitive_uv_sphere_add(radius=0.5,location=(2,-1,0.5),segments=48,ring_count=24);ball=bpy.context.object;ball.name="Ball";ball.data.materials.append(paint("Green glow",(0.02,0.9,0.1),0,0.5,2))
    bpy.context.scene.render.fps=24;bpy.context.scene.frame_start=1;bpy.context.scene.frame_end=24
    for kind,how in (("glb",lambda f:bpy.ops.export_scene.gltf(filepath=f)),("fbx",lambda f:bpy.ops.export_scene.fbx(filepath=f)),("obj",lambda f:bpy.ops.wm.obj_export(filepath=f)),
                     ("stl",lambda f:bpy.ops.wm.stl_export(filepath=f)),("ply",lambda f:bpy.ops.wm.ply_export(filepath=f)),("usdc",lambda f:bpy.ops.wm.usd_export(filepath=f)),("abc",lambda f:bpy.ops.wm.alembic_export(filepath=f))):
        how(out+"/tower."+kind)
    # The Blender file also has a lamp, something that is hidden, and motion.
    bpy.ops.object.light_add(type="POINT",location=(0,-3,4));lamp=bpy.context.object;lamp.name="Lamp";lamp.data.energy=100;lamp.data.color=(0.2,0.4,1)
    bpy.ops.mesh.primitive_cube_add(size=50);bpy.context.object.hide_render=True
    ball.keyframe_insert("location",frame=1);ball.location.z=2.5;ball.keyframe_insert("location",frame=13);ball.location.z=0.5;ball.keyframe_insert("location",frame=25)
    bpy.ops.wm.save_as_mainfile(filepath=out+"/old_radio-tower.blend")
    """
    try script.write(to:desk.appendingPathComponent("make.py"),atomically:true,encoding:.utf8)
    let p=Process(),pipe=Pipe();p.executableURL=tool;p.arguments=["-b","--factory-startup","--python-exit-code","4","--python",desk.appendingPathComponent("make.py").path,"--",desk.path]
    p.standardOutput=pipe;p.standardError=pipe
    try p.run();let said=pipe.fileHandleForReading.readDataToEndOfFile();p.waitUntilExit()
    guard p.terminationStatus==0 else{throw Problem("Blender could not make the test files\n"+String(decoding:said.suffix(1500),as:UTF8.self))}
    try Data("this is not a model".utf8).write(to:desk.appendingPathComponent("broken.glb"))
    try Data("nor is this".utf8).write(to:desk.appendingPathComponent("broken.blend"))
    // All of them at once.
    let names=["old_radio-tower.blend","tower.glb","tower.fbx","tower.obj","tower.stl","tower.ply","tower.usdc","tower.abc","nothing.blend","broken.glb","broken.blend"]
    var results=[Result<String,Error>?](repeating:nil,count:names.count);let gate=NSLock()
    DispatchQueue.concurrentPerform(iterations:names.count){i in
        let r=Result{try Importer(desk.appendingPathComponent(names[i])).run()}
        gate.withLock{results[i]=r}
    }
    func model(_ i:Int)throws->Model {
        let id=try results[i]!.get()
        guard let m=Models.find(id) else{throw Problem(names[i]+" was not kept")}
        return m
    }
    func close(_ a:V3,_ b:V3,_ by:Float)->Bool {simd_length(a-b)<by}
    // Blender's up is z, and its front is minus y. On stage up is y and the front is z.
    let full=try model(0),low=V3(-0.5,0,-0.5),high=V3(2.5,4,1.5)
    try check(full.head.name=="Old Radio Tower" && Models.title(try results[0]!.get())=="Old Radio Tower","a model is called after its file")
    try check(close(full.center-full.extent,low,0.01) && close(full.center+full.extent,high,0.01),"Blender's right, front and up arrive as right, front and up, and what is hidden stays away")
    let kinds=Dictionary(full.head.materials.map{($0.name,$0)}){a,_ in a}
    try check(kinds.count==2 && kinds["Red metal"].map{$0.metal>0.99 && abs($0.rough-0.2)<0.01 && $0.base[0]>0.7 && $0.base[1]<0.1}==true && kinds["Green glow"].map{$0.glow[1]>1.5 && $0.glow[0]<0.1}==true,"materials keep their color, metal, roughness and light")
    try check(full.head.marks?.count==1 && full.head.marks![0].name=="Lamp" && close(V3(full.head.marks![0].at[0],full.head.marks![0].at[1],full.head.marks![0].at[2]),V3(0,4,3),0.001) && full.head.marks![0].color[2]>full.head.marks![0].color[0]*4,"a lamp comes along with its place and color")
    try check(full.head.poses>=12 && abs(full.head.seconds-1)<0.01,"motion comes along: \(full.head.poses) poses in \(full.head.seconds) s")
    for i in 1...7 {
        let m=try model(i)
        // Alembic cannot carry colors, STL has none at all.
        try check(close(m.center-m.extent,low,0.02) && close(m.center+m.extent,V3(2.5,4,1.5),0.02) && m.head.poses<2,"\(names[i]) stands the same way at the same size")
        if [1,2,3,6].contains(i) {try check(m.head.materials.contains{$0.base[0]>0.6 && $0.base[1]<0.15 && $0.metal>0.9},"\(names[i]) is still made of red metal")}
    }
    func fails(_ i:Int)->String {if case .failure(let e)=results[i]! {return e.localizedDescription};return ""}
    try check(fails(8).contains("nothing to see"),"an empty file says so: "+fails(8))
    try check(fails(9).contains("broken.glb"),"a broken file is named: "+fails(9))
    try check(fails(10).contains("broken.blend"),"a broken Blender file too: "+fails(10))
    do{_=try Importer(desk.appendingPathComponent(names[1])).run(blender:nil);throw Problem("Import: ran without Blender")}catch is Importer.NoBlender {print("ok  without Blender it says what to install")}
    let job=Importer(desk.appendingPathComponent(names[0])),began=Date()
    DispatchQueue.global().asyncAfter(deadline:.now()+0.3){job.cancel()}
    do{_=try job.run();throw Problem("Import: could not be cancelled")}catch{try check(job.cancelled && error.localizedDescription=="Import cancelled" && Date().timeIntervalSince(began)<3,"an import stops when told to")}
    // The kept file is a model of its own and can be imported on another computer.
    let id=try results[0]!.get(),kept=Models.folder.appendingPathComponent(id+".prop")
    try check(try Importer(kept).run(blender:nil)==id && Models.own.count==8,"a kept model can be passed on, and the same model is kept once")
    try check(Models.mine.count==8 && Models.mine.contains(id),"imports are listed, the newest first")
    // On stage: it is there, it saves, and it does not fail when the file is gone.
    var q=Project.exhibitDemo();let r=q.tracks.firstIndex{$0.instrument==exhibitID}!
    q.tracks[r].show(id);try q.validate()
    try check(q.tracks[r].name=="Old Radio Tower" && (try JSONDecoder().decode(Project.self,from:JSONEncoder().encode(q)))==q,"a project remembers its model")
    func pixels(_ q:Project)->[UInt8] {Array(Scene(q).render(1.2,size:240).dataProvider!.data! as Data)}
    let there=pixels(q)
    try check(there != pixels(.exhibitDemo()),"the model stands on the stage")
    if let out=CommandLine.arguments.last,out.hasSuffix(".png") {try png(Scene(q).render(1.2,size:720),out)}
    try files.removeItem(at:kept);Models.forget()
    try check(pixels(q) != there && Models.url(id)==nil,"without its file the stage still works")
}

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
