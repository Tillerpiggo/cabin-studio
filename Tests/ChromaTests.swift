import AppKit
import Metal

// A contact sheet with a name under each picture.
private func captioned(_ images:[CGImage],_ names:[String],_ columns:Int,_ file:String)throws {
    let n=images[0].width,foot=max(24,n/14),rows=(images.count+columns-1)/columns,w=columns*n,h=rows*(n+foot)
    let c=CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,space:rgbSpace,bitmapInfo:flags)!
    c.setFillColor(rgb(0x101014));c.fill(CGRect(x:0,y:0,width:w,height:h))
    NSGraphicsContext.current=NSGraphicsContext(cgContext:c,flipped:false)
    for (i,im) in images.enumerated() {
        let x=i%columns*n,y=(rows-1-i/columns)*(n+foot)
        c.draw(im,in:CGRect(x:x+2,y:y+foot+2,width:n-4,height:n-4))
        let text=NSAttributedString(string:names[i],attributes:[.font:NSFont.systemFont(ofSize:Double(foot)*0.52,weight:.medium),.foregroundColor:NSColor(white:0.92,alpha:1)])
        let wide=Double(text.size().width),left=Double(x)+0.5*(Double(n)-wide)
        text.draw(at:NSPoint(x:left,y:Double(y)+0.2*Double(foot)))
    }
    try png(c.makeImage()!,file)
}
private func note(_ j:Int,_ palette:Int=1,_ start:Double=0,_ long:Double=64,_ v:Double=1)->Pitch {Pitch(pitch:48+12*palette+j,start:start,duration:long,velocity:v)}
// `base` with one more Chroma lane. `on` names the tracks it colors.
private func colored(_ base:Project,_ notes:[Pitch],on names:[String]?=nil,_ change:(inout Track)->Void={_ in})->Project {
    var p=base.forEditing(),t=Track(name:"Chroma",color:4,instrument:chromaID,volume:1,midi:Part(notes:notes,sound:-1))
    t.gap=0.75
    t.paints=names.map{list in p.tracks.filter{list.contains($0.name)}.compactMap{$0.midi?.id}}
    change(&t);p.tracks.append(t)
    return p
}
// `--chroma-sheets [pads] [silk] [one] [solid] [demo] [motion] [on=helix] [at=9.4]
// [palette=1] [size=360]` writes contact sheets to build/.
func chromaSheets()throws {
    let args=CommandLine.arguments
    func on(_ s:String)->Bool {args.contains(s) || !args.contains{["pads","silk","one","solid","demo","motion"].contains($0)}}
    func option(_ name:String)->String? {args.first{$0.hasPrefix(name+"=")}.map{String($0.dropFirst(name.count+1))}}
    let size=option("size").flatMap(Int.init) ?? 360,palette=option("palette").flatMap(Int.init) ?? 1,at=option("at").flatMap(Double.init) ?? 9.4
    let bases:[String:Project]=["lattice":.latticeDemo(),"helix":.helixDemo(),"solids":.solidsDemo(),"pop":.popDemo(),"passage":.passageDemo(),"murmur":.murmurDemo(),
                                "rosette":.rosetteDemo(),"loom":.loomDemo(),"garden":.glassGarden(),"glade":Staging.glade.demo(),"tide":.eventide()]
    func sheet(_ base:Project,_ file:String,_ t:Double,on names:[String]?=nil)throws {
        // The sun needs a note that ends, to be up in time.
        try captioned((0..<12).map{Scene(colored(base,[note($0,palette,floor(t/4)*4-($0==9 ? 2:0),$0==9 ? 4:64)],on:names)).render(t,size:size)},Array(chromaNames[0..<12]),6,file)
    }
    if on("pads") {let name=option("on") ?? "lattice";try sheet(bases[name]!,"build/chroma-\(name).png",at)}
    if on("silk") {var p=Project();p.bars=8;for r in 0..<3 {p.tracks[r].mute=true};try sheet(p,"build/chroma-silk.png",at)}
    // One of two instruments is colored, and the other keeps its colors.
    if on("one") {
        var images=[CGImage](),names=[String]()
        for (behind,front) in [(Project.latticeDemo(),Project.solidsDemo()),(.passageDemo(),.solidsDemo()),(.latticeDemo(),.murmurDemo()),(.rosetteDemo(),.solidsDemo())] {
            var p=behind.forEditing(),t=front.tracks.last!
            t.name="Front";t.parent=nil;t.laneOrder=nil;p.tracks.append(t)
            let back=p.tracks.firstIndex{$0.instrument>5 && $0.name != "Front"}!
            p.tracks[back].name="Back"
            images.append(Scene(p).render(at,size:size));names.append("Not colored")
            for (j,who) in [(1,["Front"]),(4,["Front"]),(11,["Front"]),(4,["Back"]),(11,["Back"]),(6,["Front","Back"])] {
                images.append(Scene(colored(p,[note(j,palette,floor(at/4)*4)],on:who)).render(at,size:size));names.append("\(chromaNames[j]) on \(who.joined(separator:" and "))")
            }
        }
        try captioned(images,names,7,"build/chroma-one.png")
    }
    // Every pad on only the solid in front of Lattice.
    if on("solid") {
        var p=Project.latticeDemo().forEditing(),t=Project.solidsDemo().tracks.last!
        t.name="Front";t.parent=nil;t.laneOrder=nil;p.tracks.append(t)
        try sheet(p,"build/chroma-solid.png",at,on:["Front"])
    }
    // Moments of the demo, and what colors what in them.
    if on("demo") {
        let p=Project.chromaDemo(),s=Scene(p),beats=[0.6,3.6,6.4,9.4,14.4,17.4,21.4,26.4,30.4,33.5,38.4,41.6,46.4,51,55.2,57.4,59.4,60.6,61.5,63.6]
        let names=beats.map{t in p.tracks.indices.filter{p.tracks[$0].instrument==chromaID}.flatMap{r in
            p.tracks[r].midi!.notes.filter{$0.start<=t && t<$0.start+$0.duration}.map{"\(chromaNames[$0.pitch%12]) · \(p.paintLabel(r))"}}.joined(separator:"   ")}
        try captioned(beats.map{s.render($0,size:size)},names,5,"build/chroma-demo.png")
    }
    if on("motion") {
        var images=[CGImage](),names=[String]()
        for j in 0..<12 {
            let s=Scene(colored(bases[option("on") ?? "lattice"]!,[note(j,palette,8,3)]))
            for x in [0.02,0.12,0.3,0.7,1.05,1.6,3.2,3.5] {images.append(s.render(8+x,size:size));names.append("\(chromaNames[j]) \(x)")}
        }
        try captioned(images,names,16,"build/chroma-motion.png")
    }
}

// What a person would see if it broke: a pad that does nothing, a track that
// turns into a ghost or takes color meant for another, a moment that looks
// different the second time, or a cut where the loop begins again.
func checkChroma()throws {
    guard Chroma.engine != nil else{throw Problem("Chroma shader not ready")}
    func check(_ ok:Bool,_ what:String)throws {if !ok {throw Problem("Chroma: "+what)};print("ok  "+what);fflush(stdout)}
    func pixels(_ p:Project,_ t:Double)->[UInt8] {pixels(Scene(p),t)}
    func pixels(_ s:Scene,_ t:Double,_ midi:[UUID:[Pitch]]=[:])->[UInt8] {Array(s.render(t,size:240,midi:midi).dataProvider!.data! as Data)}
    var duo=Project.latticeDemo().forEditing(),front=Project.solidsDemo().tracks.last!
    // Glow spreads the light of one track over the others.
    duo.looping=true;duo.glow=0;duo.spin=0
    duo.tracks[duo.tracks.firstIndex{$0.instrument==latticeID}!].name="Back"
    front.name="Front";front.parent=nil;front.laneOrder=nil;duo.tracks.append(front)
    let t=9.4,both=pixels(duo,t)
    for on in [nil,["Front"]] {
        let p=colored(duo,[],on:on),lane=p.tracks.last!.midi!.id
        var s=Scene(p);s.audition=true
        let still=pixels(s,t),frame=p.tempo/3600
        for octave in 0..<6 {for j in 0..<12 {
            func hit(_ age:Double,_ long:Double)->[UUID:[Pitch]] {[lane:[Pitch(id:strikeID(5),pitch:48+12*octave+j,start:t-age,duration:long,velocity:1)]]}
            let first=change(still,pixels(s,t,hit(frame,frame))),held=change(still,pixels(s,t,hit(1.9,1.9))),gone=change(still,pixels(s,t,hit(9,1)))
            guard first>0.02,held>1,gone==0 else{throw Problem("Chroma: \(chromaNames[j]) in \(chromaPalettes[octave].name) first \(first) held \(held) gone \(gone)")}
        }}
        try check(still==both,"72 pads answer in one frame and let go of \(on==nil ? "the stage":"one track")")
    }
    // A solid before Lattice. Colored itself, it still hides what is behind it.
    // With only Lattice colored it stays as it is.
    func without(_ name:String,_ p:Project)->Project {var q=p;for i in q.tracks.indices where q.tracks[i].name==name {q.tracks[i].mute=true};return q}
    func far(_ a:[UInt8],_ b:[UInt8],_ i:Int)->Int {(0..<3).map{abs(Int(a[i+$0])-Int(b[i+$0]))}.max()!}
    let back=pixels(without("Front",duo),t),alone=pixels(without("Back",duo),t)
    let inside=stride(from:0,to:both.count,by:4).filter{far(both,alone,$0)<3 && far(both,back,$0)>24}
    for j in 0..<12 {
        let p=colored(duo,[note(j,1,t-1,2)],on:["Front"]),now=pixels(p,t),solo=pixels(without("Back",p),t),other=pixels(colored(duo,[note(j,1,t-1,2)],on:["Back"]),t)
        let ghost=inside.filter{far(now,solo,$0)>24}.count,same=inside.filter{far(now,both,$0)<9}.count,spill=inside.filter{far(other,both,$0)>8}.count
        guard ghost*50<inside.count,same*10<inside.count*9,spill*50<inside.count else{
            throw Problem("Chroma: \(chromaNames[j]) on one track shows through \(ghost), leaves \(same) and spills \(spill) of \(inside.count)")
        }
    }
    try check(inside.count*10>both.count/4,"only the chosen track is colored, and it stays solid")
    // As good as no color, which still draws the track apart from the others.
    for id in instruments.indices where !overlays.contains(id) {
        let plain=Project.crowd(id)
        var faint=plain,lane=Track.visual(chromaID)
        lane.paints=[plain.tracks[plain.tracks.indices.first{plain.tracks[$0].instrument==id && plain.enabled($0)}!].midi!.id]
        lane.volume=0.0015;lane.midi?.notes=[note(1,1,0,plain.length)]
        faint.tracks.append(lane)
        let far=[2.4,plain.length*0.7].map{change(pixels(plain,$0),pixels(faint,$0))}.max()!
        guard far<(id==exhibitID ? 1.5:0.4) else{throw Problem("Chroma: \(instruments[id]) looks different in a layer of its own by \(far)")}
    }
    try check(true,"every instrument keeps its place and stays solid when it is chosen")
    var lost=colored(duo,[note(4)]);lost.tracks[lost.tracks.count-1].paints=[UUID()]
    try check(pixels(lost,t)==both && pixels(without("Front",colored(duo,[note(4)],on:["Front"])),t)==back && pixels(colored(duo,[note(4,1,20,4)]),t)==both,
              "a deleted track, a muted one and a lane at rest change nothing")
    // Masque and Rift work on the colored picture, and Rift borrows earlier ones.
    var demo=Project.chromaDemo()
    for (id,pad) in [(masqueID,1),(riftID,2)] {
        var t=Track.visual(id)
        t.midi?.notes=stride(from:1.0,to:demo.length,by:4).map{Pitch(pitch:60+pad,start:$0,duration:1.5,velocity:1)};demo.tracks.append(t)
    }
    let scene=Scene(demo)
    try check(JSONDecoder().decode(Project.self,from:JSONEncoder().encode(demo))==demo,"save and load")
    for t in [9.4,21.4,33.5,53.2,58.3,59.2] {
        Archive.shared.empty()
        let jumped=pixels(demo,t)
        for k in stride(from:12.0,to:0,by:-1) {_=pixels(scene,t-k*demo.tempo/3600)}
        guard pixels(scene,t)==jumped else{throw Problem("Chroma: beat \(t) looks different after playing up to it")}
    }
    try check(true,"scrubbing shows what playing shows, under Masque and Rift too")
    var silk=colored(duo,[]);for i in silk.tracks.indices.dropLast() {silk.tracks[i].mute=true}
    let frame=silk.tempo/3600,first=pixels(silk,0)
    try check(change(pixels(silk,silk.length-frame),first)<1.5*change(first,pixels(silk,frame))+0.1 && change(pixels(colored(duo,[note(4,1,duo.length-2,2)]),0.1),pixels(duo,0.1))>0.5,
              "the end of the loop flows into its beginning")
}
