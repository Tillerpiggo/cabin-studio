import AppKit
import simd

private func bytes(_ im:CGImage)->[UInt8] {
    let c=CGContext(data:nil,width:im.width,height:im.height,bitsPerComponent:8,bytesPerRow:im.width*4,space:rgbSpace,bitmapInfo:flags)!
    c.draw(im,in:CGRect(x:0,y:0,width:im.width,height:im.height))
    return Array(UnsafeRawBufferPointer(start:c.data!,count:im.width*4*im.height))
}
// Contact sheets: the pads of every preset, chords, the way a structure opens,
// and every instrument.
func cloneSheets()throws {
    let args=CommandLine.arguments,only=args.firstIndex(of:"--clone-sheets").flatMap{args.count>$0+1 ? args[$0+1]:nil}
    func on(_ s:String)->Bool {only==nil || only!.hasPrefix("--") || only!.split(separator:",").contains(Substring(s))}
    func note(_ k:Int,_ t:Double=1,_ d:Double=8)->Pitch {Pitch(pitch:60+k,start:t,duration:d,velocity:1)}
    if on("presets") {
        for i in clonePresets.indices {
            let list=(0..<12).map{j in autoreleasepool{Scene(.cloneStudy(helixID,i,[note(j)])).render(3.5,size:360)}}
            try contact(list,6,"build/clones-\(clonePresets[i].name).png")
        }
    }
    if on("motion") {
        let list=[[4],[2],[4,2],[6,4,0]].flatMap{chord in
            [0.02,0.12,0.25,0.4,1,5,8.1,8.3].map{Scene(.cloneStudy(helixID,0,chord.map{note($0)})).render(1+$0,size:240)}
        }
        try contact(list,8,"build/clones-motion.png")
    }
    if on("hosts") {
        let list=instruments.indices.filter{$0 != riftID}.flatMap{host in [2,4].map{Scene(.cloneStudy(host,0,[note($0,0.5)])).render(1.9,size:300)}}
        try contact(list,6,"build/clones-hosts.png")
    }
}

func cloneChecks()throws {
    func check(_ ok:Bool,_ what:String)throws {if !ok {throw Problem("Clones: "+what)};print("ok  "+what);fflush(stdout)}
    func note(_ k:Int,_ t:Double=1,_ d:Double=2,_ v:Double=1)->Pitch {Pitch(pitch:60+k,start:t,duration:d,velocity:v)}
    let empty=FXInput(live:[],midi:[:],pads:[:],clock:nil,audition:false)
    func unit(_ notes:[Pitch],_ preset:Int=0)->FXUnit {
        let p=Project.cloneStudy(helixID,preset,notes);return FXUnit(p,p.tracks.firstIndex{$0.fx==clonesFX}!)
    }
    func build(_ notes:[Pitch],_ t:Double,_ preset:Int=0)->CloneBuild {let u=unit(notes,preset);return u.build(u.hits(t,empty),t,t)}
    // Geometry: the counter agrees with the shape at both ends of every range,
    // copies never share a place, and everything stays in the ball it is given.
    var wrong=[String]()
    for j in cloneShapes.indices {for end in 0..<3 {for middle in [false,true] {
        var l=CloneLevel(j,middle:middle)
        if end<2 {for c in cloneShapes[j].counts {l[keyPath:c.path]=end==0 ? c.range.lowerBound:c.range.upperBound}}
        let s=l.spots(0.3,1).list
        let reach=s.map{simd_length($0.p)}.max() ?? 0
        var seen=Set<SIMD3<Int>>();for q in s {seen.insert(SIMD3(Int((q.p.x*1e4).rounded()),Int((q.p.y*1e4).rounded()),Int((q.p.z*1e4).rounded())))}
        if s.count != l.step || reach>1.45 || seen.count != s.count || !s.allSatisfy({$0.s>0 && $0.s<=1}) || !l.valid {wrong.append("\(l.title) \(s.count)/\(l.step) reach \(reach) places \(seen.count)")}
    }}}
    try check(wrong.isEmpty,"every shape places what it counts"+(wrong.isEmpty ? "":" · \(wrong)"))
    // Presets.
    for (i,f) in clonePresets.enumerated() {
        let p=Project.cloneStudy(helixID,i,(0..<12).map{note($0)})
        try p.validate()
        guard try JSONDecoder().decode(Project.self,from:JSONEncoder().encode(p))==p else{throw Problem("Clones: \(f.name) does not save")}
        guard Set((f.rig ?? .standard).names).count==13 else{throw Problem("Clones: \(f.name) has two pads with one name")}
        for j in 0..<12 where build([note(j)],2.9,i).cards.isEmpty || build([note(j)],2.9,i).dropped>0 {throw Problem("Clones: \(f.name) pad \(j) is empty or too large")}
    }
    try check(true,"all \(clonePresets.count) presets are whole, save and load")
    var broken=Project.cloneStudy(helixID,1,[]);broken.tracks[broken.tracks.count-1].rig?.pads.removeLast()
    try check((try? broken.validate())==nil,"a damaged rig is refused")
    // Chords nest.
    let ring=build([note(4)],2.9).cards.count,cube=build([note(2)],2.9).cards.count
    let both=build([note(4),note(2,1.5,1.5)],2.9),swapped=build([note(2),note(4,1.5,1.5)],2.9)
    try check(ring==8 && cube==27 && both.cards.count==216 && swapped.cards.count==216,"two pads multiply")
    func far(_ a:CloneBuild,_ b:CloneBuild)->Double {zip(a.cards,b.cards).reduce(0){$0+Double(simd_length($1.0.place-$1.1.place))}/Double(a.cards.count)}
    try check(far(both,swapped)>0.05,"the first pad struck is the outer one")
    var high=note(4,1.5,1.5);high.pitch+=12
    try check(build([note(4),high],2.9).cards.count==64,"the same pad an octave up nests inside itself")
    try check(build([note(4)],2.9,2).cards.count==36,"the base holds what a pad builds")
    let full=build((0..<12).map{note($0)},2.9)
    try check(full.cards.count<=cloneLimit && full.cards.count>500 && full.dropped>0,"twelve pads at once stay under the limit, \(full.cards.count) copies")
    // Motion.
    let start=Project.cloneStudy(helixID,0,[note(2)]);var without=start;without.tracks[without.tracks.count-1].mute=true
    let s=Scene(start),plain=Scene(without),n=240
    try check(bytes(s.render(0.9,size:n))==bytes(plain.render(0.9,size:n)) && bytes(s.render(4.2,size:n))==bytes(plain.render(4.2,size:n)),"nothing changes before a note or after its tail")
    let open=[1.001,1.1,1.5].map{change(bytes(s.render($0,size:n)),bytes(plain.render($0,size:n)))}
    try check(open[0]>0.15 && open[0]<open[2],"a structure opens out of the single picture on its first frame")
    let once=bytes(s.render(2.3,size:n));_=s.render(1.2,size:n)
    try check(once==bytes(s.render(2.3,size:n)),"a moment always draws the same")
    // Copies that take over from one another never leave the stage empty.
    let hand=Scene(.cloneStudy(helixID,0,[note(4,1,1),note(6,2,1)]))
    let light=stride(from:1.8,to:2.6,by:0.05).map{t in bytes(hand.render(t,size:120)).reduce(0){$0+Int($1)}}
    try check(light.min()!*3>light.max()!,"one structure hands over to the next")
    // Speed at the size of a movie.
    for (name,notes) in [("64 copies",[note(10)]),("400 copies",[note(9)]),("\(full.cards.count) copies",(0..<12).map{note($0)})] {
        let q=Scene(.cloneStudy(helixID,0,notes));_=q.render(2,size:1080)
        let begin=ProcessInfo.processInfo.systemUptime
        for i in 0..<20 {autoreleasepool{_=q.render(2+Double(i)*0.02,size:1080)}}
        print("    1080 with \(name): \(Int((ProcessInfo.processInfo.systemUptime-begin)*50)) ms")
    }
}

// The device windows of Clones and Mute, driven by real events.
func clonesUI(_ e:Editor,_ capture:(String)throws->Void)throws {
    func check(_ ok:Bool,_ what:String)throws {if !ok {throw Problem("Clones window: "+what)};print("ok  "+what)}
    func paint(_ v:NSView) {let rep=v.bitmapImageRepForCachingDisplay(in:v.bounds)!;v.cacheDisplay(in:v.bounds,to:rep)}
    func shot(_ v:Desk,_ name:String)throws {
        v.printing=true;defer{v.printing=false}
        let rep=v.bitmapImageRepForCachingDisplay(in:v.bounds)!;v.cacheDisplay(in:v.bounds,to:rep)
        try png(rep.cgImage!,"build/\(name).png")
    }
    PresetStore.memory=[:]
    e.replace(.cloneDemo())
    let host=e.p.tracks.firstIndex{$0.instrument==helixID}!,r=e.p.rack(host)[0],mute=e.p.rack(host)[1]
    e.selectLane(r);e.seek(13.4);try capture("Clones")
    e.openPlugin(r)
    guard let view=e.plugins[e.p.tracks[r].midi!.id]?.view else{throw Problem("No Clones window")}
    paint(view)
    func click(_ help:String)throws {
        guard let z=view.zones.last(where:{$0.help==help}) ?? view.zones.last(where:{$0.help.contains(help)}) else{throw Problem("No control: "+help)}
        let at=view.convert(P(x:z.rect.midX,y:z.rect.midY),to:nil)
        for type in [NSEvent.EventType.leftMouseDown,.leftMouseUp] {
            let ev=NSEvent.mouseEvent(with:type,location:at,modifierFlags:[],timestamp:0,windowNumber:view.window!.windowNumber,context:nil,eventNumber:0,clickCount:1,pressure:1)!
            type == .leftMouseDown ? view.mouseDown(with:ev):view.mouseUp(with:ev)
        }
        paint(view)
    }
    func rig()->CloneRig {e.p.tracks[r].clonePads}
    try check(view.bounds.height==PluginView.size(e.p.tracks[r]).height && view.bounds.height>600,"the window has room for the rig")
    let before=e.p
    try click("Edit what this pad builds: Ring");try check(view.chain==4,"a key picks its pad")
    try click("Copies of the ring · More");try check(rig().pads[4].levels[0].x==9 && rig().names[4]=="Ring 9","the stepper adds a copy and the pad says so")
    try click("Nest another level");try check(rig().pads[4].levels.count==2 && view.level==1,"a level can be nested")
    try click("A block of copies");try check(rig().pads[4].levels[1].shape==2 && rig().names[4]=="Ring 9 › Cube 3","and turned into another shape")
    try click("How often the shape repeats inside itself. 2 or more is a fractal · More");try check(rig().pads[4].levels[1].depth==2,"depth makes a fractal")
    try click("Move this level outwards");try check(rig().pads[4].levels.map(\.shape)==[2,4] && view.level==0,"levels can trade places")
    try click("Which way the shape lies");try click("Add a copy in the middle");try check(rig().pads[4].levels[0].middle,"a shape can keep its middle")
    let knob=Knob.clone(view.id,4,0,2);e.setAmount(knob,-0.5);e.sync();try check(e.amount(knob) == -0.5 && rig().pads[4].levels[0].spin == -0.5,"dials reach a level")
    try click("Levels that are there under every pad");try click("Nest another level");try check(rig().base.count==1,"the base holds levels too")
    try e.p.validate()
    try shot(view,"PluginClonesEdit")
    try click("Goes all the way round");try click("Copies lie on the structure");try click("The whole square picture");try click("Copies shine through")
    try check(["view","face","cut","blend"].allSatisfy{e.p.tracks[r].setting($0)==1},"the switches reach the effect")
    while e.p != before && !e.history.isEmpty {e.restore()}
    try check(e.p==before,"every step can be undone")
    try click("Next preset");try check(e.p.tracks[r].rig==CloneRig.worlds && view.track.effectNames[0]=="Cubes","a preset gives the pads new jobs")
    view.mix(pads:.fractals,base:CloneRig.radial.base);try check(rig().pads==CloneRig.fractals.pads && rig().base.count==1,"pads and base can come from different presets")
    for _ in 0..<20 {view.scatter();try e.p.validate()}
    try check(true,"Surprise me always gives something valid")
    e.p.tracks[r].rig = .worlds;e.sync();e.seek(4);try shot(view,"PluginClones")
    // Any other effect in the slot brings the window back to its usual size.
    e.swapEffect(r,echoFX);paint(view);try check(view.bounds.height==404 && e.p.tracks[r].rig==nil,"replacing the effect lets go of the rig")
    e.restore()
    e.openPlugin(mute);e.seek(31)
    let other=e.plugins[e.p.tracks[mute].midi!.id]!.view
    paint(other);guard let z=other.zones.last(where:{$0.help.contains("go quiet")}) else{throw Problem("No sound switch")}
    z.action(z.rect.origin,true);try check(e.p.tracks[mute].silences,"Mute has a sound switch")
    try shot(other,"PluginMute")
    for panel in e.plugins.values {panel.close()}
    e.shelf=1;e.redraw();try capture("ClonesShelf");e.shelf=0
    e.saved=e.p
    print("Clones and Mute windows passed")
}
