import AppKit
import simd

// `--staged-check [NAME…] [speed]`: what every instrument made of models has to
// do. It is silent, plays the same live as from the page, answers each of its
// twelve pads with a picture of its own, never jumps on its own, and joins its
// loop. A new instrument passes without a line of its own here.
func checkStaged()throws {
    setvbuf(stdout,nil,_IOLBF,0)
    let args=Array(CommandLine.arguments[(CommandLine.arguments.firstIndex(of:"--staged-check")!+1)...])
    let names=args.filter{!$0.hasPrefix("-") && $0 != "speed"}.map{$0.lowercased()}
    let list=stagings.filter{names.isEmpty || names.contains($0.name.lowercased())}
    guard !list.isEmpty else{throw Problem("There is no model instrument with that name")}
    guard Backlot.engine != nil else{throw Problem("The model shaders do not compile")}
    func pixels(_ s:Scene,_ t:Double,_ midi:[UUID:[Pitch]]=[:],size:Int=240)->[UInt8] {Array(s.render(t,size:size,midi:midi).dataProvider!.data! as Data)}
    func change(_ a:[UInt8],_ b:[UInt8])->Double {Double(zip(a,b).reduce(0){$0+abs(Int($1.0)-Int($1.1))})/Double(a.count)}
    for s in list {
        func check(_ ok:Bool,_ what:String)throws {if !ok {throw Problem(s.name+": "+what)};print("ok  "+s.name+" "+what)}
        let whole=s.demo().forEditing();try whole.validate()
        guard let r=whole.tracks.firstIndex(where:{$0.instrument==s.id}) else{throw Problem(s.name+" is not in its own demo")}
        let id=whole.tracks[r].midi!.id
        // Most of this looks at one track, at full level.
        var demo=whole;demo.tracks.removeAll{$0.instrument==s.id && $0.midi?.id != id};demo.tracks[r].curves=nil
        try check(s.pads.count==13 && Set(s.pads).count==13 && s.dials.count==4 && s.hints.count==5 && s.looks.count==s.lookHints.count && (2...5).contains(s.looks.count),"names its pads, looks and dials")
        // A preset the dials cannot reach would look like someone's own setting.
        try check(s.presets.allSatisfy{zip($0.dials,knobLimits).allSatisfy{$0>=0 && $0<=$1} && s.looks.indices.contains($0.look)},"has presets that its dials can reach")
        try check(Scene(demo).visualOnly && Scene(demo).notes.isEmpty && Scene(demo).synthNotes([]).isEmpty,"is silent")
        try check(try JSONDecoder().decode(Project.self,from:JSONEncoder().encode(demo))==demo,"saves and loads")
        var empty=demo;empty.tracks[r].midi?.regions=nil;empty.tracks[r].midi?.notes=[]
        var all=empty;all.tracks[r].midi?.notes=(0..<12).map{Pitch(pitch:60+$0,start:2,duration:2,velocity:1)}
        let rest=Scene(empty),calm=pixels(rest,2.6)
        if !args.contains("speed") {
            // Every pad has a picture of its own, the same written or played.
            var seen=[(String,[UInt8])]()
            for j in 0..<12 {
                let n=Pitch(pitch:60+j,start:2,duration:2,velocity:0.9)
                var one=empty;one.tracks[r].midi?.notes=[n]
                let a=pixels(Scene(one),2.6),b=pixels(rest,2.6,[id:[n]])
                // Things that announce themselves are only seen from the page.
                guard change(a,b)<(s.ahead>0 ? 6:0.02) else{throw Problem("\(s.name) \(s.pads[j]) depends on how it is played: \(change(a,b))")}
                guard a==pixels(Scene(one),2.6) else{throw Problem("\(s.name) \(s.pads[j]) is not repeatable")}
                guard change(a,calm)>0.5 else{throw Problem("\(s.name) \(s.pads[j]) hardly shows: \(change(a,calm))")}
                // At once, not after a while.
                let at=change(pixels(rest,2.02,[id:[n]]),pixels(rest,2.02))
                guard at>0.12 else{throw Problem("\(s.name) \(s.pads[j]) comes late: \(at)")}
                if let twin=seen.first(where:{change($0.1,a)<0.35}) {throw Problem("\(s.name) \(s.pads[j]) looks like \(twin.0)")}
                seen.append((s.pads[j],a))
            }
            print("ok  \(s.name) has twelve different answers, at once, the same live as written")
            // The best moment of the demo, after its first notes, and with
            // everything on at once.
            let moments=[s.still]+demo.tracks[r].midi!.notes.prefix(5).map{$0.start+0.3}
            func most(_ how:(inout Track)->Void)->Double {
                var best=0.0
                for (p,times) in [(demo,moments),(all,[2.5,3.5])] {
                    var other=p;how(&other.tracks[r])
                    let a=Scene(p),b=Scene(other)
                    for t in times {best=max(best,change(pixels(a,t),pixels(b,t)))}
                }
                return best
            }
            for j in 1..<s.looks.count {try check(most{$0.helixMode=j}>2,"looks different in "+s.looks[j])}
            for (k,path) in knobPaths.enumerated() {
                try check(most{$0[keyPath:path]=0.3}>0.3,"follows \(k<4 ? s.dials[k]:"Level")")
            }
            var muted=demo;muted.tracks[r].mute=true;try check(Scene(muted).cast.playing(s.id).isEmpty,"mutes")
            // With another instrument: both are seen.
            var pair=Project.helixDemo().forEditing();let alone=pixels(Scene(pair),17)
            var lay=demo.tracks[r];lay.parent=nil;lay.midi?.regions=nil;lay.midi?.notes=[Pitch(pitch:60,start:16,duration:3,velocity:1)]
            pair.version=5;pair.tracks.append(lay)
            let both=pixels(Scene(pair),17)
            var single=empty;single.tracks[r].midi?.notes=lay.midi!.notes
            try check(change(both,alone)>1 && change(both,pixels(Scene(single),17))>1,"shares the stage with Helix")
            // No jumps by itself: neither at rest, nor at the end of a loop.
            var loop=empty;loop.looping=true
            for bars in [2,8] {
                loop.bars=bars
                let q=Scene(loop),end=q.project.length,step=1/60.0*2
                let seam=change(pixels(q,end-step/2,size:160),pixels(q,step/2,size:160))
                let usual=(1...6).map{i in change(pixels(q,end*Double(i)/7,size:160),pixels(q,end*Double(i)/7+step,size:160))}.max()!
                try check(seam<usual*1.6+0.25,String(format:"joins a loop of %d bars: %.2f there, %.2f elsewhere",bars,seam,usual))
            }
            let p=Scene(whole),hits=whole.tracks.filter{$0.instrument==s.id}.flatMap{$0.midi!.notes.map(\.start)}
            var before=pixels(p,0,size:96),last=0.0,worst=0.0,where_=0.0
            for i in 1...720 {
                let t=Double(i)/30*min(1,demo.length/24),now=pixels(p,t,size:96),d=change(before,now)
                if !hits.contains(where:{t-$0>=0 && t-$0<0.25}),last>0,d/(last+0.8)>worst {worst=d/(last+0.8);where_=t}
                last=d;before=now
            }
            try check(worst<2.6,String(format:"moves smoothly away from hits: worst %.2f at beat %.2f",worst,where_))
        }
        // One pixel that is not a number becomes a black hole once it is blurred.
        let count=Gpu.shared!.device.makeBuffer(length:4,options:.storageModeShared)!
        Backlot.faults=count;defer{Backlot.faults=nil}
        var bad=[String]()
        for j in 0..<s.looks.count {
            for (what,project,beats) in [("demo",whole,whole.length),("all twelve",all,8.0)] {
                var p=project;for i in p.tracks.indices where p.tracks[i].instrument==s.id {p.tracks[i].helixMode=j}
                let q=Scene(p)
                for i in 0..<(j==0 ? 150:50) {
                    let t=(Double(i)+0.37)*beats/(j==0 ? 150:50)
                    count.contents().storeBytes(of:0,as:UInt32.self)
                    autoreleasepool{_=q.render(t,size:700)}
                    let n=count.contents().load(as:UInt32.self)
                    if n>0 {bad.append(String(format:"%d in %@ of %@ at %.2f",n,what,s.looks[j],t))}
                }
            }
        }
        Backlot.faults=nil
        try check(bad.isEmpty,"draws numbers in every pixel"+(bad.isEmpty ? "":", but \(bad.count) pictures have others: "+bad.prefix(6).joined(separator:"; ")))
        // How long a frame takes, at rest, in the demo, and with everything on.
        for (what,q,from) in [("at rest",rest,2.0),("in its demo",Scene(whole),0.0),("all twelve",Scene(all),2.0)] {
            _=q.render(from,size:1080)
            var times=[Double]()
            for i in 0..<40 {
                let t=from+Double(i)*(what=="in its demo" ? demo.length/40:0.05),start=ProcessInfo.processInfo.systemUptime
                autoreleasepool{_=q.render(t,size:1080)}
                times.append((ProcessInfo.processInfo.systemUptime-start)*1000)
            }
            times.sort()
            print(String(format:"    %@ %@ at 1080: median %.1f ms, slowest %.1f ms",s.name,what,times[20],times[39]))
        }
    }
    print("Model instrument checks passed")
}
