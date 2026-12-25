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
// `--steady [NAME…]`: no demo may flash black. One bad pixel is enough for that,
// because the glow spreads it, so this looks at many moments of each.
func checkSteady()throws {
    let args=Array(CommandLine.arguments[(CommandLine.arguments.firstIndex(of:"--steady")!+1)...]).filter{!$0.hasPrefix("-")}
    let all=try benchProjects()+[.fxDemo(),.cloneDemo()],list=args.isEmpty ? all:all.filter{p in args.contains{$0.lowercased()==p.name.lowercased()}}
    guard !list.isEmpty else{throw Problem("No demo has that name")}
    for p in list {
        let s=Scene(p.forEditing()),beats=min(p.length,64),count=900
        var last=[Double]()
        for i in 0..<count {
            let t=beats*Double(i)/Double(count),d=s.render(t,size:144).dataProvider!.data! as Data
            var sum=0
            d.withUnsafeBytes{for k in stride(from:0,to:$0.count,by:4) {sum+=Int($0[k])+Int($0[k+1])+Int($0[k+2])}}
            last.append(Double(sum)/Double(d.count*3/4))
            guard last.count>2 else{continue}
            let (a,b,c)=(last[i-2],last[i-1],last[i])
            // Dark for a single moment, with light on both sides.
            guard b>min(a,c)*0.25 || min(a,c)<6 else{throw Problem("\(p.name) flashes black at beat \(beats*Double(i-1)/Double(count)): \(a) \(b) \(c)")}
        }
        print("ok ",p.name,"mean light",(last.reduce(0,+)/Double(count)*10).rounded()/10,"darkest",(last.min()!*10).rounded()/10)
    }
}
