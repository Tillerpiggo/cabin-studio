import AppKit

// `--shot NAME… at=1,2.5 [size=480] [columns=4] [out=build/shot.png] [file=a.cabin]
// [steps] [look=1] [model=koi,moth] [pads=0,3]`: moments of a demo or a saved
// project on one sheet, to look at. With `steps` it prints how far each moment is
// from the one before. `look` is another look of the instrument, `model` puts
// other models on the Exhibit, and `pads` plays only these, one every 8 beats.
// With `notes` it says which notes sound in each picture, and for how long already.
func shoot()throws {
    let args=Array(CommandLine.arguments[(CommandLine.arguments.firstIndex(of:"--shot")!+1)...])
    func option(_ name:String)->String? {args.first{$0.hasPrefix(name+"=")}.map{String($0.dropFirst(name.count+1))}}
    var list=[Project]()
    if let f=option("file") {list=[try JSONDecoder().decode(Project.self,from:Data(contentsOf:URL(fileURLWithPath:f)))]}
    else{
        let names=args.filter{!$0.contains("=") && !["steps","notes"].contains($0)},all=try benchProjects()+[.fxDemo(),.cloneDemo()]
        list=names.compactMap{n in all.first{$0.name.lowercased()==n.lowercased()}}
        guard !list.isEmpty else{throw Problem("No demo has that name. There are: "+all.map(\.name).joined(separator:", "))}
    }
    let look=option("look").flatMap{Int($0)},pads=(option("pads") ?? "").split(separator:",").compactMap{Int($0)}
    list=list.flatMap{p in (option("model")?.split(separator:",").map(String.init) ?? [""]).map{id in
        var p=p
        // One model or a few pads are looked at alone.
        if !id.isEmpty || !pads.isEmpty,let r=p.tracks.firstIndex(where:\.staged) {
            let own=p.tracks[r].midi?.id
            p.tracks[r].curves=nil;p.tracks.removeAll{$0.staged && $0.midi?.id != own}
        }
        for r in p.tracks.indices where p.tracks[r].staged {
            if !id.isEmpty {p.tracks[r].show(id)}
            if let look {p.tracks[r].helixMode=look}
            if !pads.isEmpty {
                p.tracks[r].midi?.regions=nil;p.bars=pads.count*2
                p.tracks[r].midi?.notes=pads.enumerated().map{Pitch(pitch:60+$1,start:Double($0*8),duration:2,velocity:1)}
            }
        }
        return p
    }}
    // Times are beats, or `from-to/count` for a run of them.
    let times=(option("at") ?? "1,2,3,4").split(separator:",").flatMap{part->[Double] in
        if let v=Double(part) {return [v]}
        let a=part.split(whereSeparator:{$0=="-" || $0=="/"}).compactMap{Double($0)}
        guard a.count==3,a[2]>=1 else{return []}
        return (0..<Int(a[2])).map{a[0]+(a[1]-a[0])*Double($0)/max(1,a[2]-1)}
    }
    let n=Int(option("size") ?? "") ?? 480
    var images=[CGImage](),before:[UInt8]?
    for p in list {
        let s=Scene(p.forEditing())
        for t in times {
            let im=s.render(t,size:n)
            images.append(im)
            if args.contains("notes") {
                let sounding=s.project.tracks.filter{!$0.mute}.flatMap{lane in
                    (lane.midi?.notes ?? []).filter{$0.start<=t && $0.end>t-0.25}.map{String(format:"%@ (%.2f beats old%@)",lane.effectLabel($0.pitch),t-$0.start,$0.end>t ? "":", just ended")}
                }
                print("picture \(images.count), beat",String(format:"%.2f:",t),sounding.isEmpty ? "nothing":sounding.joined(separator:", "))
            }
            if args.contains("steps") {
                let now=Array(im.dataProvider!.data! as Data)
                if let before {print(p.name,"beat",t,"changed by",Double(zip(before,now).reduce(0){$0+abs(Int($1.0)-Int($1.1))})/Double(now.count))}
                before=now
            }
        }
    }
    try contact(images,min(images.count,Int(option("columns") ?? "") ?? 4),option("out") ?? "build/shot.png")
}

// `--screens --window NAME [at=2.5] [track=3] [loop=8-24] [from=0] [bars=8] [pick=4] [size=1400x900]`
// is a picture of the whole window with a demo in it, in build/window.png.
func windowPicture(_ e:Editor,_ capture:(String)throws->Void)throws {
    let args=Array(CommandLine.arguments[(CommandLine.arguments.firstIndex(of:"--window")!+1)...])
    func option(_ name:String)->String? {args.first{$0.hasPrefix(name+"=")}.map{String($0.dropFirst(name.count+1))}}
    let all=try benchProjects()+[.fxDemo(),.cloneDemo(),.stackedDemo()]
    guard let want=args.first(where:{!$0.contains("=")}),var p=all.first(where:{$0.name.lowercased()==want.lowercased()}) else{throw Problem("Name one of "+all.map(\.name).joined(separator:", "))}
    let size=(option("size") ?? "1400x900").split(separator:"x").compactMap{Double($0)}
    e.window?.setContentSize(NSSize(width:size[0],height:size[1]))
    if let l=option("loop")?.split(separator:"-").compactMap({Double($0)}),l.count==2 {p.loopArea=LoopArea(start:l[0],end:l[1],on:option("off")==nil)}
    e.shelf=0;e.saved=e.p;e.replace(p)
    if let r=option("track").flatMap({Int($0)}) {e.openDock(r)}
    if let b=option("bars").flatMap({Double($0)}) {e.viewLength=b*4;e.rollLength=b*4}
    if let f=option("from").flatMap({Double($0)}) {e.viewStart=f;e.rollStart=f;e.follow=false;e.rollFollow=false}
    if let n=option("pick").flatMap({Int($0)}) {e.selection=Set((e.p.tracks[e.selected].midi?.notes ?? []).filter{$0.start>=e.viewStart+8 && $0.pitch>60 && $0.pitch<71}.sorted{$0.start<$1.start}.prefix(n).map(\.id))}
    e.seek(Double(option("at") ?? "2.5")!);e.constrainWindow()
    for _ in 0..<3 {e.redraw();e.displayIfNeeded();RunLoop.main.run(until:Date(timeIntervalSinceNow:0.05))}
    try capture("window")
}
