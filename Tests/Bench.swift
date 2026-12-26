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
    [try .song(),.beat(),.stackedDemo(),.glassGarden(),.supernova(),.eventide(),.seismic(),.helixDemo(),.latticeDemo(),.rosetteDemo(),.loomDemo(),.riftDemo(),.murmurDemo(),.masqueDemo(),.chromaDemo(),.solidsDemo(),.popDemo(),.hyperspace(),.passageDemo(),.textDemo()]+stagings.map{$0.demo()}
}
// What the export timings write, and what their movies are compared with.
func benchMovie(_ p:Project)throws->Scene {
    var s=Scene(p.forEditing(),try p.audioURL.map{try Clip($0)})
    s.project.looping=true
    if p.score {s.project.score=false;s.project.bars=8} else {s.project.bars=min(8,p.bars*4)}
    return s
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
    if args.contains("--giant") {projects=[.giant(kinds:args.contains("--models") ? instruments.count:exhibitID)]}
    if args.contains("--huge") {projects=[.giant(tracks:128,notes:1563,kinds:exhibitID)]}
    if args.contains("--dense") {projects=[.giant(tracks:4,notes:50000,effects:2,kinds:exhibitID)]}
    // Saved projects stress things the demos never do. Pass any number of files.
    if let i=args.firstIndex(of:"--file") {
        projects=try args[(i+1)...].prefix{!$0.hasPrefix("-")}.map{path in
            var p=try JSONDecoder().decode(Project.self,from:Data(contentsOf:URL(fileURLWithPath:path)))
            if let url=p.audioURL,!FileManager.default.fileExists(atPath:url.path) {p.music=""}
            return p
        }
    }
    // Kernels as part of drawing passes, which the stage may choose, instead of as
    // computations of their own. Both must look the same.
    if args.contains("--draws") {Take.draws=true}
    if args.contains("--cancel") {
        let url=URL(fileURLWithPath:"build/bench-cancel.mp4")
        for p in projects {
            // Long enough that no exporter is done before the cancel arrives.
            var long=p.forEditing()
            if !p.score {long.looping=true;long.bars=64}
            let job=Movie(),s=Scene(long)
            print(p.name,"\(Int(p.length*60/p.tempo*60)) frames, or \(Int(long.length*60/long.tempo*60)) here",terminator:", ")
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
            var all=[Int:Data]();let gate=NSLock()
            job.seen={ i,b in
                CVPixelBufferLockBaseAddress(b,.readOnly);defer{CVPixelBufferUnlockBaseAddress(b,.readOnly)}
                let bytes=Data(bytes:CVPixelBufferGetBaseAddress(b)!,count:CVPixelBufferGetBytesPerRow(b)*360)
                gate.withLock{all[i]=bytes}
            }
            try job.write(s,nil,to:url,size:360){_ in}
            return all.sorted{$0.key<$1.key}.reduce(into:Data()){$0.append($1.value)}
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
        // Masks over a swarm: one engine reads what the other just drew.
        var dressed=Project.murmurDemo();dressed.name="Masque over Murmur"
        dressed.tracks+=Project.masqueDemo().tracks.filter{$0.instrument==masqueID}
        projects.append(dressed)
        let n=60,size=1080
        for p in projects {
            let s=Scene(p.forEditing(),try p.audioURL.map{try Clip($0)}),lock=NSLock()
            func time(_ i:Int)->Double {p.length*(Double(i)+0.37)/Double(n)}
            func frame(_ i:Int,_ pool:CVPixelBufferPool)->Data {
                let b=s.frame(time(i),size,pool)!
                CVPixelBufferLockBaseAddress(b,.readOnly);defer{CVPixelBufferUnlockBaseAddress(b,.readOnly)}
                return Data(bytes:CVPixelBufferGetBaseAddress(b)!,count:CVPixelBufferGetBytesPerRow(b)*size)
            }
            let pool=framePool(size)!,alone=(0..<n).map{i in autoreleasepool{frame(i,pool)}}
            var bad=0
            for _ in 0..<3 {
                DispatchQueue.concurrentPerform(iterations:n){ i in autoreleasepool {
                    if frame(i,pool) != alone[i] {lock.withLock{bad+=1}}
                }}
            }
            print(p.name,bad==0 ? "matches":"\(bad) of \(3*n) DIFFER");fflush(stdout)
            guard bad==0 else{throw Problem("Concurrent frames differ")}
        }
        return
    }
    // How close saved movies are to the frames they were made from.
    if let k=args.firstIndex(of:"--fidelity") {
        for p in projects {
            let url=URL(fileURLWithPath:"\(args[k+1])/bench-\(p.name).mp4"),asset=AVURLAsset(url:url)
            guard let track=asset.tracks(withMediaType:.video).first else{print(p.name,"has no movie");continue}
            let s=try benchMovie(p),q=s.project,size=1080
            let reader=try AVAssetReader(asset:asset),out=AVAssetReaderTrackOutput(track:track,outputSettings:[kCVPixelBufferPixelFormatTypeKey as String:kCVPixelFormatType_32BGRA])
            reader.add(out);reader.startReading()
            let pool=framePool(size)!
            var i=0,seen=0,total=0.0,worst=0.0,at=0
            while let sample=out.copyNextSampleBuffer() {
                defer{i+=1}
                guard i%11==0,let b=CMSampleBufferGetImageBuffer(sample) else{continue}
                autoreleasepool {
                    let a=s.frame(Double(i)/60*q.tempo/60,size,pool)!
                    CVPixelBufferLockBaseAddress(a,.readOnly);CVPixelBufferLockBaseAddress(b,.readOnly)
                    defer{CVPixelBufferUnlockBaseAddress(a,.readOnly);CVPixelBufferUnlockBaseAddress(b,.readOnly)}
                    let x=CVPixelBufferGetBaseAddress(a)!.assumingMemoryBound(to:UInt8.self),y=CVPixelBufferGetBaseAddress(b)!.assumingMemoryBound(to:UInt8.self)
                    let across=CVPixelBufferGetBytesPerRow(a),down=CVPixelBufferGetBytesPerRow(b)
                    var sum=0
                    for r in 0..<size {for c in 0..<size {for z in 0..<3 {let d=Int(x[r*across+c*4+z])-Int(y[r*down+c*4+z]);sum+=d*d}}}
                    let e=Double(sum)/Double(size*size*3)
                    total+=e;seen+=1;if e>worst {worst=e;at=i}
                }
            }
            func db(_ e:Double)->Double {10*log10(65025/max(1e-9,e))}
            print(String(format:"%-18@ %5d frames   %.2f dB   worst %.2f at %d",p.name as NSString,i,db(total/Double(max(1,seen))),db(worst),at));fflush(stdout)
        }
        return
    }
    // Every frame has to show a moment of its own. One like the frame before it,
    // while the picture moves on both sides, would look as if frames were skipped.
    if args.contains("--even") {
        let size=240,n=args.firstIndex(of:"--frames").flatMap{Int(args[$0+1])} ?? 132,pool=framePool(size)!
        func bytes(_ b:CVPixelBuffer)->[UInt8] {
            CVPixelBufferLockBaseAddress(b,.readOnly);defer{CVPixelBufferUnlockBaseAddress(b,.readOnly)}
            let from=CVPixelBufferGetBaseAddress(b)!,row=CVPixelBufferGetBytesPerRow(b),w=CVPixelBufferGetWidth(b)*4
            return (0..<CVPixelBufferGetHeight(b)).flatMap{Array(UnsafeRawBufferPointer(start:from+$0*row,count:w))}
        }
        func apart(_ a:[UInt8],_ b:[UInt8])->Double {
            var sum=0
            a.withUnsafeBufferPointer{x in b.withUnsafeBufferPointer{y in for i in 0..<x.count {sum+=abs(Int(x[i])-Int(y[i]))}}}
            return Double(sum)/Double(a.count)
        }
        var bad=0
        for p in projects {
            let s=try benchMovie(p),q=s.project
            for fps in Movie.rates {
                var shots=[[UInt8]](repeating:[],count:n);let gate=NSLock()
                DispatchQueue.concurrentPerform(iterations:n){ i in autoreleasepool {
                    let shot=bytes(s.frame(min(4,q.length/4)+Double(i)/Double(fps)*q.tempo/60,size,pool)!)
                    gate.withLock{shots[i]=shot}
                }}
                let steps=(1..<n).map{apart(shots[$0-1],shots[$0])}
                let same=(1..<steps.count-1).filter{let least=min(steps[$0-1],steps[$0+1]);return least>0.02 && steps[$0]<0.1*least}
                bad+=same.count
                print(String(format:"%-18@ %3d fps   a frame changes by %6.3f of 255   repeats %d %@",p.name as NSString,fps,steps.sorted()[steps.count/2],same.count,same.prefix(8).map{"\($0+1)"}.joined(separator:" ") as NSString));fflush(stdout)
            }
        }
        // What arrives in the file is the right picture at the right time.
        var short=Project.riftDemo().forEditing();short.bars=2
        let s=Scene(short),url=URL(fileURLWithPath:"build/bench-even.mp4")
        for fps in Movie.rates {
            var made=[Int:[UInt8]]();let gate=NSLock(),job=Movie()
            job.seen={i,b in let x=bytes(b);gate.withLock{made[i]=x}}
            let frames=try job.write(s,nil,to:url,size:size,fps:fps){_ in}
            let asset=AVURLAsset(url:url),track=asset.tracks(withMediaType:.video)[0]
            let reader=try AVAssetReader(asset:asset),out=AVAssetReaderTrackOutput(track:track,outputSettings:[kCVPixelBufferPixelFormatTypeKey as String:kCVPixelFormatType_32BGRA])
            reader.add(out);reader.startReading()
            var i=0,off=0
            while let sample=out.copyNextSampleBuffer() {
                guard let b=CMSampleBufferGetImageBuffer(sample) else{continue}
                autoreleasepool {
                    let shot=bytes(b),own=apart(shot,made[i]!)
                    for k in [i-1,i+1] {if let other=made[k],apart(shot,other)<own {off+=1}}
                    if CMSampleBufferGetPresentationTimeStamp(sample) != CMTime(value:Int64(i),timescale:Int32(fps)) {off+=1}
                }
                i+=1
            }
            let long=Double(frames)/Double(fps),ends=asset.tracks.map{$0.timeRange.end.seconds}
            print("Movie at",fps,"fps:",frames,"frames drawn,",i,"in the file,",off,"out of place, tracks end at",ends.map{String(format:"%.3f",$0)}.joined(separator:" and "),"of",String(format:"%.3f",long),"s")
            guard made.count==frames,i==frames,off==0,ends.count==2,ends.allSatisfy({abs($0-long)<0.03}) else{throw Problem("The movie at \(fps) fps is not even")}
            let marks=AVMetadataItem.metadataItems(from:asset.metadata(forFormat:.quickTimeMetadata),filteredByIdentifier:AVMetadataIdentifier("mdta/"+Movie.fullSpeed)).map{$0.numberValue?.intValue ?? 0}
            guard marks==(fps>60 ? [1]:[]) else{throw Problem("QuickTime Player would take the movie at \(fps) fps for slow motion")}
            // A movie that lost a frame, or says so, must not pass.
            for wrong in [(frames+1,fps),(frames,fps/2)] {
                do {try Movie.count(url,wrong.0,wrong.1)}catch{continue}
                throw Problem("A movie with a missing frame was let through")
            }
        }
        // Speed must not matter. The same movie again, while frames are held up for
        // up to half a second, overtake each other and now and then fail.
        func movie(_ held:((Int,Int)->Bool)?)throws->(pictures:[Int:[UInt8]],seconds:Double) {
            var made=[Int:[UInt8]]();let gate=NSLock(),job=Movie(),t=benchClock()
            job.fault=held;job.seen={i,b in let x=bytes(b);gate.withLock{made[i]=x}}
            try job.write(s,nil,to:url,size:size,fps:120){_ in}
            return (made,benchClock()-t)
        }
        let quick=try movie(nil),slow=try movie{ i,k in
            Thread.sleep(forTimeInterval:i%50==7 ? 0.5:Double(i*7919%41)/1000)
            return i%60==11 && k==0
        }
        var unlike=0
        for (i,a) in quick.pictures {
            // Some instruments round a few bytes one level differently from run to run.
            guard let b=slow.pictures[i],zip(a,b).allSatisfy({abs(Int($0)-Int($1))<2}),zip(a,b).lazy.filter({$0 != $1}).count<=a.count/1000 else{unlike+=1;continue}
        }
        print("The same movie made in",String(format:"%.1f and in %.1f s:",quick.seconds,slow.seconds),quick.pictures.count,"and",slow.pictures.count,"frames,",unlike,"of them unlike")
        guard unlike==0,quick.pictures.count==slow.pictures.count,slow.seconds>quick.seconds else{throw Problem("A slow export must give the same movie")}
        guard bad==0 else{throw Problem("\(bad) frames repeat the one before them")}
        print("Every frame shows its own moment, at 60 and at 120 fps")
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
    // Every gesture in the editor, one by one.
    if only?.contains("studio")==true {try benchStudio(projects)}
    // Frames spread over the whole song, with the slowest beats named.
    if only?.contains("song")==true {
        for n in [720,1080] {
            print("— whole song \(n)")
            for p in projects {
                let s=Scene(p.forEditing(),try p.audioURL.map{try Clip($0)}),count=160
                for beat in [1,p.length/2] {_=s.render(beat,size:n)}
                // Another program on the graphics processor makes any one
                // frame look slow, so each beat counts its best of three.
                var cost=[(cpu:Double,gpu:Double,all:Double,beat:Double)]()
                let end=benchClock()+20
                for i in 0..<count where benchClock()<end {
                    let beat=p.length*(Double((i*61)%count)+0.5)/Double(count)
                    var best=(cpu:1e9,gpu:1e9,all:1e9,beat:beat)
                    for _ in 0..<3 {
                        let t=benchClock();_=Gpu.shared?.spent();_=s.render(beat,size:n)
                        best.all=min(best.all,1000*(benchClock()-t))
                        guard let now=Gpu.shared?.spent() else{continue}
                        best.cpu=min(best.cpu,now.cpu*1000);best.gpu=min(best.gpu,now.gpu*1000)
                    }
                    cost.append(best)
                }
                func line(_ name:String,_ of:[Double])->String {
                    let v=of.sorted()
                    return String(format:"%@ median %6.2f  p95 %6.2f  max %6.2f",name,v[v.count/2],v[v.count*95/100],v.last!)
                }
                print(p.name,"\(cost.count) beats:",line("prepare",cost.map(\.cpu))," |",line("draw",cost.map(\.gpu)),"|",line("in all",cost.map(\.all)),"ms")
                print("    slowest:",cost.sorted{$0.cpu+$0.gpu>$1.cpu+$1.gpu}.prefix(5).map{String(format:"%.1f+%.1f at beat %.1f",$0.cpu,$0.gpu,$0.beat)}.joined(separator:", "));fflush(stdout)
            }
        }
    }
    // Frames in a row from a few places in the song, as playback and export ask
    // for them. Each is drawn twice, once with every echo drawn anew, so what
    // other programs do meanwhile slows both down alike.
    if only?.contains("play")==true {
        for n in [720,1080] {
            print("— frames in a row \(n), and with every echo drawn anew")
            for p in projects {
                let s=Scene(p.forEditing(),try p.audioURL.map{try Clip($0)}),gpu=Gpu.shared!,places=5,run=40
                autoreleasepool{_=s.render(1,size:n)}
                Archive.shared.empty();_=Archive.shared.tally()
                var cost=[[Double]](repeating:[0,0,0],count:2),first=0.0,count=0.0,most=0,drawn=[0,0]
                let end=benchClock()+(args.contains("--long") ? 40:14)
                for k in 0..<places where benchClock()<end {
                    let from=p.length*(Double(k)+0.41)/Double(places)
                    for i in 0..<run where benchClock()<end-Double(places-1-k)*2 {
                        for j in 0..<2 {
                            let anew=(i+j)%2
                            Archive.closed=anew==1
                            let t=benchClock(),busy=Gpu.busy()
                            _=gpu.spent()
                            autoreleasepool {
                                let take=Take(gpu),out=take.picture(n)
                                s.picture(take,from+(Double(i)+0.3)*p.tempo/3600,s.playing(),out);take.finish()
                            }
                            let now=[Gpu.busy()-busy,gpu.spent().cpu,benchClock()-t],tally=Archive.shared.tally()
                            most=max(most,tally.megabytes)
                            if i==0 {first=max(first,anew==0 ? now[2]:0);continue}
                            for q in 0..<3 {cost[anew][q]+=1000*now[q]}
                            drawn[anew]+=tally.drawn
                        }
                        if i>0 {count+=1}
                    }
                }
                Archive.closed=false
                func each(_ m:Int)->String {String(format:"graphics %7.2f  prepare %5.2f  wall %7.1f  past pictures drawn %4.1f",cost[m][0]/count,cost[m][1]/count,cost[m][2]/count,Double(drawn[m])/count)}
                print(String(format:"%-18@ %3.0f frames  ",p.name as NSString,count)+each(0)+String(format:"  | first %.0f ms, %d MB",1000*first,most))
                print(String(format:"%-18@   drawn anew  ","" as NSString)+each(1));fflush(stdout)
            }
        }
    }
    // Everything a frame needs from the processor, without drawing it.
    if only?.contains("prepare")==true {
        for p in projects {
            let s=Scene(p.forEditing(),try p.audioURL.map{try Clip($0)}),gpu=Gpu.shared!,seconds=args.contains("--long") ? 12.0:2.5
            var times=[Double](),i=0
            let end=benchClock()+seconds
            while benchClock()<end {
                autoreleasepool {
                    let take=Take(gpu,dry:true),out=take.picture(1080),t=benchClock()
                    s.picture(take,p.length*(Double((i*61)%160)+0.5)/160,s.playing(),out)
                    times.append(1000*(benchClock()-t));take.drop();i+=1
                }
            }
            times.sort()
            print(String(format:"%-18@ prepare median %6.2f  p95 %6.2f  max %6.2f ms",p.name as NSString,times[times.count/2],times[times.count*95/100],times.last!));fflush(stdout)
        }
    }
    // What one picture of each instrument costs at the sizes effects ask for.
    // Means over many tries, because the system's count of time is coarse.
    if only?.contains("sizes")==true {
        let gpu=Gpu.shared!,sizes=[1080,540,268,64]
        let rows=projects.map{p->(String,Scene,Double) in
            var q=p.forEditing();q.tracks.removeAll{$0.isFX}
            return (p.name,Scene(q),q.length)
        }
        var sum=[[Double]](repeating:[Double](repeating:0,count:sizes.count),count:rows.count),count=sum
        let end=benchClock()+(args.contains("--long") ? 100:42)
        var round=0
        while benchClock()<end {
            for (i,row) in rows.enumerated() {
                for (k,n) in sizes.enumerated() where benchClock()<end {
                    autoreleasepool {
                        let take=Take(gpu),many=n>=540 ? 4:12,before=Gpu.busy()
                        for j in 0..<many {
                            let out=take.picture(n)
                            row.1.ensemble(take,row.2*Double((round*many+j)*13%64)/64,row.1.playing(),out);take.done(out)
                        }
                        if take.finish() {sum[i][k]+=1000*(Gpu.busy()-before);count[i][k]+=Double(many)}
                    }
                }
            }
            round+=1
        }
        print("— one picture, ms, mean of \(round) rounds:",sizes.map(String.init).joined(separator:"  "))
        for (i,row) in rows.enumerated() {print(String(format:"  %-18@ ",row.0 as NSString)+zip(sum[i],count[i]).map{String(format:"%7.3f",$0/max(1,$1))}.joined(separator:" "))}
        fflush(stdout)
    }
    // Which instruments and effects the drawing time goes to.
    if only?.contains("parts")==true {
        let n=Int(ProcessInfo.processInfo.environment["SIZE"] ?? "") ?? 1080
        for p in projects {
            // Another program on the graphics processor makes a part look slow, never
            // fast. More tries (TRIES=12) and fewer places (BEATS=8, up to the end of
            // the notes) come closer to what it really takes.
            let env=ProcessInfo.processInfo.environment,tries=Int(env["TRIES"] ?? "") ?? (args.contains("--giant") ? 1:2)
            let s=Scene(p.forEditing(),try p.audioURL.map{try Clip($0)}),beats=Int(env["BEATS"] ?? "") ?? (args.contains("--giant") ? 6:24)
            let written=min(p.length,p.tracks.compactMap{$0.midi?.notes.map(\.end).max()}.max() ?? p.length)
            _=s.render(1,size:n)
            var best=[String:(Double,Int)]()
            for i in 0..<beats {
                let beat=(env["BEATS"]==nil ? p.length:written)*(Double((i*7)%beats)+0.5)/Double(beats)
                var least=[String:(Double,Int)]()
                for _ in 0..<tries {
                    Take.ledger=[:];_=s.render(beat,size:n)
                    for (k,v) in Take.ledger! {least[k]=(min(least[k]?.0 ?? 9e9,v.seconds),v.passes)}
                }
                for (k,v) in least {best[k,default:(0,0)].0+=v.0;best[k]!.1+=v.1}
            }
            Take.ledger=nil
            print("—",p.name,"parts of a \(n) frame, mean of \(beats) beats: ms, passes")
            for (k,v) in best.sorted(by:{$0.value.0>$1.value.0}).prefix(24) {print(String(format:"  %-22@ %7.2f  %6.1f",k as NSString,1000*v.0/Double(beats),Double(v.1)/Double(beats)))}
            print(String(format:"  %-22@ %7.2f","all" as NSString,1000*best.values.reduce(0){$0+$1.0}/Double(beats)))
            fflush(stdout)
        }
    }
    // Every pass of one picture in its order, from the quickest and the slowest of
    // TRIES attempts at beat AT.
    if only?.contains("passes")==true {
        let env=ProcessInfo.processInfo.environment,n=Int(env["SIZE"] ?? "") ?? 1080
        for p in projects {
            let s=Scene(p.forEditing(),try p.audioURL.map{try Clip($0)}),beat=Double(env["AT"] ?? "") ?? p.length*0.3
            _=s.render(beat,size:n)
            var runs=[[(name:String,vertex:(Double,Double)?,from:Double,to:Double)]]()
            for _ in 0..<(Int(env["TRIES"] ?? "") ?? 40) {
                Take.log=PassLog(Gpu.shared!);_=s.render(beat,size:n)
                runs.append(Take.log!.read());Thread.sleep(forTimeInterval:0.008)
            }
            Take.log=nil
            func long(_ r:[(name:String,vertex:(Double,Double)?,from:Double,to:Double)])->Double {r.map(\.to).max() ?? 0}
            // What each adds to the picture, on average over all tries.
            print("—",p.name,"\(n) at beat \(beat), mean of \(runs.count) tries:",String(format:"%.2f ms",runs.map(long).reduce(0,+)/Double(runs.count)))
            for i in runs[0].indices {
                let adds=runs.map{r in max(0,r[i].to-(r[..<i].map(\.to).max() ?? 0))}
                print(String(format:"  %6.2f  ",adds.reduce(0,+)/Double(runs.count))+runs[0][i].name)
            }
            runs.sort{long($0)<long($1)}
            for (word,r) in [("quickest",runs[0]),("middle",runs[runs.count/2]),("slowest",runs.last!)] {
                print("—",p.name,"\(n) at beat \(beat), \(word):",String(format:"%.2f ms",long(r)))
                if word=="middle" {continue}
                var last=0.0
                for x in r {
                    let v=x.vertex.map{String(format:"%7.2f %7.2f",$0.0,$0.1)} ?? "               "
                    print(String(format:"  %@   %7.2f %7.2f   takes %6.2f  after %6.2f  ",v,x.from,x.to,x.to-x.from,x.from-last)+x.name);last=x.to
                }
            }
            fflush(stdout)
        }
    }
    // What an export would reach if encoding were free, for telling the two apart.
    if only?.contains("frames")==true {
        print("— frames 1080, side by side, not encoded")
        for p in projects {
            let s=Scene(p.forEditing(),try p.audioURL.map{try Clip($0)}),n=240
            let pool=framePool(1080)!
            _=s.frame(1,1080,pool)
            for width in [1,3,5,8] {
                let permits=DispatchSemaphore(value:width),group=DispatchGroup(),t=benchClock()
                for i in 0..<n {
                    permits.wait()
                    DispatchQueue.global(qos:.userInitiated).async(group:group){autoreleasepool{
                        defer{permits.signal()}
                        _=s.frame((p.score ? 96:0)+p.tempo/3600*Double(i*4),1080,pool)
                    }}
                }
                group.wait()
                print(String(format:"%-18@ %d at once %7.1f fps",p.name as NSString,width,Double(n)/(benchClock()-t)));fflush(stdout)
            }
        }
    }
    if on("export") {
        print("— export 1080 × 1080")
        for p in projects {for fps in Movie.rates {
            let q=try benchMovie(p)
            let url=URL(fileURLWithPath:"build/bench-\(p.name)\(fps==60 ? "":"-\(fps)").mp4")
            let clip=try p.audioURL.map{try Clip($0)}
            let t=benchClock()
            let frames=Double(try Movie().write(q,clip,to:url,fps:fps){_ in}),d=benchClock()-t
            print(String(format:"%-22@ at %3d fps %7.2f s for %5.0f frames  %7.1f fps",p.name as NSString,fps,d,frames,frames/d));fflush(stdout)
        }}
    }
}
