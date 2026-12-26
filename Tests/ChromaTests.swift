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
// `--chroma-sheets [pads] [silk] [one] [solid] [motion] [on=helix] [at=9.4]
// [palette=1] [size=360]` writes contact sheets to build/.
func chromaSheets()throws {
    let args=CommandLine.arguments
    func on(_ s:String)->Bool {args.contains(s) || !args.contains{["pads","silk","one","solid","motion"].contains($0)}}
    func option(_ name:String)->String? {args.first{$0.hasPrefix(name+"=")}.map{String($0.dropFirst(name.count+1))}}
    let size=option("size").flatMap(Int.init) ?? 360,palette=option("palette").flatMap(Int.init) ?? 1,at=option("at").flatMap(Double.init) ?? 9.4
    let bases:[String:Project]=["lattice":.latticeDemo(),"helix":.helixDemo(),"solids":.solidsDemo(),"pop":.popDemo(),"passage":.passageDemo(),"murmur":.murmurDemo(),
                                "rosette":.rosetteDemo(),"loom":.loomDemo(),"garden":.glassGarden(),"glade":Staging.glade.demo(),"tide":.eventide()]
    func sheet(_ base:Project,_ file:String,_ t:Double)throws {
        // The sun needs a note that ends, to be up in time.
        try captioned((0..<12).map{Scene(colored(base,[note($0,palette,floor(t/4)*4-($0==9 ? 2:0),$0==9 ? 4:64)])).render(t,size:size)},Array(chromaNames[0..<12]),6,file)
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
    // Solids over Lattice, laid back by what they cover: the rest of the stage
    // is what the plain picture shows beside them.
    if on("solid") {
        var p=Project.latticeDemo().forEditing(),t=Project.solidsDemo().tracks.last!
        t.name="Front";t.parent=nil;t.laneOrder=nil;p.tracks.append(t)
        var solo=p;for i in solo.tracks.indices where i != solo.tracks.count-1 {solo.tracks[i].mute=true}
        func bytes(_ p:Project,_ beat:Double)->[UInt8] {Array(Scene(p).render(beat,size:size).dataProvider!.data! as Data)}
        var images=[CGImage](),names=[String]()
        for j in 0..<12 {
            let beat=[9.4,17.4,25.4][j%3],add=[note(j,palette,floor(beat/4)*4-(j==9 ? 2:0),j==9 ? 4:64)]
            let whole=bytes(p,beat),alone=bytes(solo,beat),painted=bytes(colored(solo,add,on:["Front"]),beat)
            let c=bitmap(size),out=c.data!.assumingMemoryBound(to:UInt8.self)
            for i in 0..<whole.count {out[i]=UInt8(clamp(Int(whole[i])-Int(alone[i])+Int(painted[i]),0,255))}
            images.append(c.makeImage()!);names.append(chromaNames[j])
        }
        try captioned(images,names,6,"build/chroma-solid.png")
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

func checkChroma()throws {
}
