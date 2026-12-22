import CoreVideo
import AppKit
import AVFoundation

// `CabinStudio --bench [--export] [--dump DIR]`: repeatable timings for the
// four things people wait on. --dump writes raw reference frames so two builds
// can be compared pixel by pixel.
func benchClock()->Double {ProcessInfo.processInfo.systemUptime}
func measure(_ name:String,_ count:Int,_ body:(Int)->Void){
    var times=[Double]()
    for i in 0..<count {
        let t=benchClock();autoreleasepool{body(i)};times.append(1000*(benchClock()-t))
    }
    times.sort()
    print(String(format:"%-34@ median %8.3f ms   p95 %8.3f   max %8.3f",name as NSString,times[count/2],times[min(count-1,count*95/100)],times[count-1]))
    fflush(stdout)
}
func benchProjects()throws->[Project] {
    [try .song(),.beat(),.stackedDemo(),.glassGarden(),.supernova(),.eventide(),.seismic(),.helixDemo(),.latticeDemo(),.rosetteDemo(),.loomDemo(),.riftDemo(),.masqueDemo()]
}
func bench()throws {
    let args=CommandLine.arguments
    if let i=args.firstIndex(of:"--clip") {
        for f in args[(i+1)...] {
            let c=try Clip(URL(fileURLWithPath:f))
            func sum(_ a:[Float])->UInt64 {a.withUnsafeBytes{$0.reduce(14695981039346656037){($0^UInt64($1)) &* 1099511628211}}}
            print(URL(fileURLWithPath:f).lastPathComponent,c.samples.count,c.rate,sum(c.samples),sum(c.peaks))
        }
        return
    }
    var projects=try benchProjects()
    if let i=args.firstIndex(of:"--project") {projects=projects.filter{args[i+1].contains($0.name)}}
    if args.contains("--cancel") {
        let url=URL(fileURLWithPath:"build/bench-cancel.mp4")
        for p in projects {
            let job=Movie(),s=Scene(p.forEditing())
            DispatchQueue.global().asyncAfter(deadline:.now()+0.4){job.cancel()}
            let t=benchClock()
            do {try job.write(s,nil,to:url){_ in};throw Problem("\(p.name) ignored cancel")}catch{guard job.cancelled else{throw error}}
            let d=benchClock()-t
            guard d<3,!FileManager.default.fileExists(atPath:url.path) else{throw Problem("\(p.name): slow cancel or leftover file")}
            print(p.name,"cancelled after",d)
        }
        return
    }
    // Frames made side by side, as an export does, must equal frames made alone.
    // A frame the GPU drops must be drawn again, or end the export with no file.
    if args.contains("--faults") {
        let p=projects.first{$0.name=="Helix"}!,url=URL(fileURLWithPath:"build/bench-faults.mp4")
        var q=p.forEditing();q.bars=1
        let s=Scene(q),dir=FileManager.default
        func movie(_ fault:((Int,Int)->Bool)?)throws->Data {
            try? dir.removeItem(at:url)
            // The encoder's output varies from run to run, so compare what goes in.
            let job=Movie();job.fault=fault
            var all=Data()
            job.seen={ b in
                CVPixelBufferLockBaseAddress(b,.readOnly);defer{CVPixelBufferUnlockBaseAddress(b,.readOnly)}
                all.append(CVPixelBufferGetBaseAddress(b)!.assumingMemoryBound(to:UInt8.self),count:CVPixelBufferGetBytesPerRow(b)*360)
            }
            try job.write(s,nil,to:url,size:360){_ in}
            return all
        }
        let clean=try movie(nil)
        // Helix can round a few bytes one level differently from run to run. A
        // layer that went missing changes thousands of them, by far more.
        func alike(_ a:Data,_ b:Data)->Bool {
            guard !a.isEmpty,a.count==b.count else{return false}
            return a.withUnsafeBytes{(x:UnsafeRawBufferPointer)->Bool in b.withUnsafeBytes{(y:UnsafeRawBufferPointer)->Bool in
                var off=0
                for k in 0..<x.count where x[k] != y[k] {
                    if abs(Int(x[k])-Int(y[k]))>1 {return false}
                    off+=1
                }
                return off<=x.count/100_000
            }}
        }
        guard alike(clean,try movie(nil)) else{throw Problem("Clean exports differ")}
        guard alike(clean,try movie({i,k in i%9==4 && k<2})) else{throw Problem("Retried frames changed the movie")}
        do {_=try movie({i,_ in i==30});throw Problem("A lost frame was saved")}catch{
            guard "\(error)".contains("graphics processor") || error.localizedDescription.contains("graphics processor") else{throw error}
        }
        guard !dir.fileExists(atPath:url.path) else{throw Problem("A spoiled movie was left behind")}
        // Cancel while one worker is between attempts and others wait their turn.
        for wait in [0.1,0.6,1.8] {
            let job=Movie(),ended=DispatchSemaphore(value:0)
            job.fault={_,_ in true}
            DispatchQueue.global().async{
                try? job.write(s,nil,to:url,size:360){_ in}
                ended.signal()
            }
            Thread.sleep(forTimeInterval:wait);job.cancel()
            guard ended.wait(timeout:.now()+5) == .success else{throw Problem("Cancelling during a retry hangs the export")}
            guard !dir.fileExists(atPath:url.path) else{throw Problem("A cancelled movie was left behind")}
        }
        print("Dropped frames are redrawn, and an export that cannot finish saves nothing")
        return
    }
    if args.contains("--parallel") {
        for combo in [[0,2,5],[2,2,2],[1,3,4],[5,5,5]] {
            var q=Project.beat();q.name="Mix \(combo)"
            for i in 0..<3 {q.tracks[i].instrument=combo[i]}
            projects.append(q)
        }
        let n=60,size=1080
        for p in projects {
            let s=Scene(p.forEditing(),try p.audioURL.map{try Clip($0)}),lock=NSLock()
            func time(_ i:Int)->Double {p.length*(Double(i)+0.37)/Double(n)}
            func frame(_ i:Int,_ pool:CVPixelBufferPool)->Data {
                let b=s.frame(time(i),size,pool)!
                CVPixelBufferLockBaseAddress(b,.readOnly);defer{CVPixelBufferUnlockBaseAddress(b,.readOnly)}
                return Data(bytes:CVPixelBufferGetBaseAddress(b)!,count:CVPixelBufferGetBytesPerRow(b)*size)
            }
            var made:CVPixelBufferPool?
            CVPixelBufferPoolCreate(nil,nil,[kCVPixelBufferPixelFormatTypeKey:kCVPixelFormatType_32BGRA,kCVPixelBufferWidthKey:size,kCVPixelBufferHeightKey:size] as CFDictionary,&made)
            let pool=made!,alone=(0..<n).map{i in autoreleasepool{frame(i,pool)}}
            var bad=0
            for _ in 0..<3 {
                DispatchQueue.concurrentPerform(iterations:n){ i in autoreleasepool {
                    renderSolo(true);defer{renderSolo(false)}
                    if frame(i,pool) != alone[i] {lock.withLock{bad+=1}}
                }}
            }
            print(p.name,bad==0 ? "matches":"\(bad) of \(3*n) DIFFER");fflush(stdout)
            guard bad==0 else{throw Problem("Concurrent frames differ")}
        }
        return
    }
    if args.contains("--loop") {
        let p=projects[0],s=Scene(p.forEditing()),end=benchClock()+8
        var i=0
        while benchClock()<end {autoreleasepool{_=s.render(4+Double(i%600)/30,size:1080)};i+=1}
        return
    }
    if let i=args.firstIndex(of:"--dump") {
        let dir=args[i+1]
        var spinning=Project.glassGarden(),mixed=Project.beat()
        spinning.name="Spin";spinning.spin=0.7
        mixed.name="Shapes";mixed.glow=0.4;mixed.spin=0.3
        for (r,i) in [1,3,5].enumerated() {mixed.tracks[r].instrument=i}
        for p in projects+[spinning,mixed] {
            let s=Scene(p.forEditing(),try p.audioURL.map{try Clip($0)})
            for k in 0..<6 {
                let t=p.score ? 32+Double(k)*41.3:p.length*(Double(k)+0.37)/6
                let data=s.render(t,size:720).dataProvider!.data! as Data
                try data.write(to:URL(fileURLWithPath:"\(dir)/\(p.name)-\(k).raw"))
            }
        }
        return
    }
    let only=args.firstIndex(of:"--only").map{args[$0+1].split(separator:",").map(String.init)}
    func on(_ s:String)->Bool {only?.contains(s) ?? true}
    if on("load") {
        print("— load")
        measure("shaders: Nova",1){_ in _=Nova.engine}
        measure("shaders: Tide",1){_ in _=Tide.engine}
        measure("shaders: Helix+Lattice",1){_ in _=Helix.engine}
        for p in projects where p.audioURL != nil {
            measure("audio decode: "+p.name,3){_ in _=try! Clip(p.audioURL!)}
        }
        for p in projects {measure("Scene(): "+p.name,5){_ in _=Scene(p.forEditing())}}
    }
    if on("render") {
        for n in [720,1080] {
            print("— render \(n)")
            for p in projects {
                let s=Scene(p.forEditing(),try p.audioURL.map{try Clip($0)})
                _=s.render(1,size:n)
                measure(p.name,60){i in _=s.render((p.score ? 96:4)+Double(i)/30,size:n)}
            }
        }
    }
    if on("edit") {
        print("— edit (1440×950 @2x)")
        _=NSApplication.shared
        let w=NSWindow(contentRect:R(x:0,y:0,width:1440,height:950),styleMask:[.titled],backing:.buffered,defer:false)
        w.colorSpace = .sRGB
        for p in (args.contains("--hot") ? Array(repeating:projects[6],count:14):projects) {
            let e=Editor(frame:R(x:0,y:0,width:1440,height:950))
            w.contentView=e;e.wantsLayer=true
            e.setup(false);e.replace(p)
            func paint(){e.updateLayer()}
            paint()
            measure(p.name+": mouse move",40){i in
                e.pointer=P(x:300+Double(i)*9,y:e.laneStart+40)
                let ev=NSEvent.mouseEvent(with:.mouseMoved,location:e.convert(P(x:300+Double(i)*9,y:e.laneStart+40),to:nil),modifierFlags:[],timestamp:0,windowNumber:w.windowNumber,context:nil,eventNumber:0,clickCount:0,pressure:0)!
                e.mouseMoved(with:ev);paint()
            }
            measure(p.name+": sweep window",120){i in
                let u=Double(i)/120,at=P(x:20+1400*u,y:40+860*abs(sin(u*9)))
                let ev=NSEvent.mouseEvent(with:.mouseMoved,location:e.convert(at,to:nil),modifierFlags:[],timestamp:0,windowNumber:w.windowNumber,context:nil,eventNumber:0,clickCount:0,pressure:0)!
                e.needsDisplay=false;e.mouseMoved(with:ev);if e.needsDisplay {paint()}
            }
            if let knob=e.zones.first(where:{$0.help.hasPrefix("Mix the sequenced") || $0.help=="Effect sensitivity" || $0.help.hasPrefix("Scale each arc") || $0.help=="Explosion size" || $0.help=="Impact strength" || $0.help=="Surface displacement"}) {
                measure(p.name+": drag knob",30){i in
                    let ev=NSEvent.mouseEvent(with:.leftMouseDragged,location:e.convert(P(x:knob.rect.minX+20+Double(i)*3,y:knob.rect.midY),to:nil),modifierFlags:[],timestamp:0,windowNumber:w.windowNumber,context:nil,eventNumber:0,clickCount:1,pressure:1)!
                    e.drag=knob;e.mouseDragged(with:ev);paint()
                }
                e.drag=nil;e.redraw();paint()
            }
            measure(p.name+": knob edit",20){i in
                e.edit{$0.tracks[0].height=0.5+Double(i)*0.01};paint()
            }
            measure(p.name+": sync only",20){i in e.sync()}
            measure(p.name+": scroll",40){i in
                e.scrollGrid(P(x:e.timelineX+285,y:e.laneStart+60),-4*cos(Double(i)*0.09),sin(Double(i)*0.09),[]);paint()
            }
            measure(p.name+": undo",5){i in e.restore();paint()}
        }
    }
    if on("export") {
        print("— export 1080p60")
        for p in projects {
            let s=Scene(p.forEditing(),try p.audioURL.map{try Clip($0)})
            var q=s;q.project.looping=true
            if p.score {q.project.score=false;q.project.bars=8} else {q.project.bars=min(8,p.bars*4)}
            let frames=ceil(q.project.length*60/q.project.tempo*60)
            let url=URL(fileURLWithPath:"build/bench-\(p.name).mp4")
            let clip=try p.audioURL.map{try Clip($0)}
            let t=benchClock()
            try Movie().write(q,clip,to:url){_ in}
            let d=benchClock()-t
            print(String(format:"%-34@ %7.2f s for %5.0f frames  %7.1f fps",p.name as NSString,d,frames,frames/d));fflush(stdout)
        }
    }
}
