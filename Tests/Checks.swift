import AppKit
import Metal
import QuartzCore

// The checks. They are in the app that `./build.sh --quick` makes and never in
// the finished one. `./check.sh` runs all of them, or those you name.
// Each starts with a switch of its own.
private let checks:[(String,()throws->Void)]=[
    ("--model-look",lookAtModels),
    ("--shot",shoot),
    ("--words-check",wordsCheck),
    ("--words-sheets",wordSheets),
    ("--model-finish",finishModels),
    ("--staged-check",checkStaged),
    ("--fx-check",fxChecks),
    ("--fx-sheets",fxSheets),
    ("--clone-check",cloneChecks),
    ("--mute-check",muteChecks),
    ("--clip-sheets",clipSheets),
    ("--edit-check",editChecks),
    ("--paint-check",paintChecks),
    ("--direct-check",directChecks),
    ("--copy-sheets",copySheets),
    ("--clone-sheets",cloneSheets),
    ("--passage-check",checkPassage),
    ("--masque-check",checkMasque),
    ("--masque-sheets",masqueSheets),
    ("--chroma-check",checkChroma),
    ("--chroma-sheets",chromaSheets),
    ("--rift-check",checkRift),
    ("--solids-sheets",solidsSheets),
    ("--bench",bench),
    ("--test",tests),
]
// These drive the real window: `--screens` and one of them.
private let windowChecks:[(String,(Editor,@escaping (String)throws->Void)throws->Void)]=[
    ("--clips-ui",clipsUI),
    ("--menu-ui",menuUI),
    ("--record-ui",recordUI),
    ("--quantize-ui",quantizeUI),
    ("--rack-ui",rackUI),
    ("--clones-ui",clonesUI),
    ("--home-ui",{e,_ in try homeUI(e)}),
    ("--model-ui",modelUI),
    ("--direct-ui",directUI),
    ("--words-ui",wordsUI),
    ("--window",windowPicture),
]
private func attempt(_ run:()throws->Void)->Bool {
    do {try run();return true}catch{print((error as? LocalizedError)?.errorDescription ?? "\(error)");return false}
}
func runChecks() {
    for (name,run) in checks where CommandLine.arguments.contains(name) {exit(attempt(run) ? 0:1)}
}
// True when a check has taken the window.
func runWindowChecks(_ window:NSWindow,_ e:Editor)->Bool {
    let args=CommandLine.arguments
    if args.contains("--latency") {
        e.audio.wait()
        e.audio.engine.mainMixerNode.outputVolume=0
        window.setContentSize(NSSize(width:1440,height:950))
        window.order(.below,relativeTo:0)
        let kinds:[(String,(Editor)throws->Void)]=[("--full",fullTiming),("--photo",livePhotos),("--live",liveTiming)]
        let run=kinds.first{args.contains($0.0)}?.1 ?? benchmarkNavigation
        if !attempt({try run(e)}) {exit(1)}
        return true
    }
    guard args.contains("--screens"),!tracing else{return false}
    func capture(_ name:String)throws {
        e.printingFrame=true
        let planes=[e.display.image,e.display.metal,e.display.tracks,e.display.piano,e.display.counter,e.display.count,e.display.ghost]
        planes.forEach{$0.isHidden=true}
        defer{e.printingFrame=false;e.display.captureImage=nil;e.layoutDisplay()}
        if !e.tracksOnly {
            var snapshot=e.scene;snapshot.audition = !e.playing;snapshot.placed=e.placements
            e.display.captureImage=snapshot.render(e.pos,size:720,live:e.live.map{(e.now-$0)*e.p.tempo/60},midi:e.liveParts(),pads:e.flashes())
        }
        let rep=e.bitmapImageRepForCachingDisplay(in:e.bounds)!
        e.cacheDisplay(in:e.bounds,to:rep)
        try png(rep.cgImage!,"build/\(name).png")
    }
    e.audio.wait()
    e.audio.engine.mainMixerNode.outputVolume=0
    guard let (name,run)=windowChecks.first(where:{args.contains($0.0)}) else{
        print("Add one of",windowChecks.map(\.0).joined(separator:", "));exit(2)
    }
    if name != "--clips-ui" {Mouse.held=false}
    // A dialog would wait for a click, on the screen of someone who is busy.
    RunLoop.main.add(Timer(timeInterval:0.1,repeats:true){_ in
        if NSApp.modalWindow != nil {print("A dialog opened and nobody is there to answer it");exit(1)}
    },forMode:.modalPanel)
    exit(attempt{try run(e,capture)} ? 0:1)
}

// MARK: What several of them need

func png(_ image:CGImage,_ path:String)throws {
    let data=NSBitmapImageRep(cgImage:image).representation(using:.png,properties:[:])!
    try data.write(to:URL(fileURLWithPath:path))
}
// How far two pictures are from each other, 0 to 255.
func change(_ a:[UInt8],_ b:[UInt8])->Double {
    var sum=0
    for i in 0..<min(a.count,b.count) {sum+=abs(Int(a[i])-Int(b[i]))}
    return Double(sum)/Double(a.count)
}
// Live playback draws into the memory the screen shows. It must match a still.
func liveMatchesExport(_ scene:Scene,_ t:Double)throws {
    let plane=CAMetalLayer(),done=DispatchSemaphore(value:0),n=480,gpu=Gpu.shared!
    plane.device=gpu.device;plane.pixelFormat = .bgra8Unorm
    plane.framebufferOnly=false;plane.drawableSize=CGSize(width:n,height:n)
    var shown=[UInt8](repeating:0,count:n*n*4)
    DispatchQueue.global().async {
        if let d=scene.renderDirect(plane,t,n,[10,10,10],[:],[:]) {
            // Drawables are private to the GPU, so copy one out to compare.
            let b=gpu.device.makeBuffer(length:shown.count,options:.storageModeShared)!
            let cmd=gpu.queue.makeCommandBuffer()!,copy=cmd.makeBlitCommandEncoder()!
            copy.copy(from:d.texture,sourceSlice:0,sourceLevel:0,sourceOrigin:MTLOrigin(),sourceSize:MTLSize(width:n,height:n,depth:1),
                      to:b,destinationOffset:0,destinationBytesPerRow:n*4,destinationBytesPerImage:shown.count)
            copy.endEncoding();cmd.commit();cmd.waitUntilCompleted()
            memcpy(&shown,b.contents(),shown.count)
        }
        done.signal()
    }
    done.wait()
    let still=scene.render(t,size:n).dataProvider!.data! as Data
    guard shown.contains(where:{$0 != 0}),zip(shown,still).allSatisfy({abs(Int($0)-Int($1))<=1}) else{throw Problem("Live playback differs from export")}
}
extension Editor {
    // Performance mode without the full screen. macOS changes that in its own time,
    // and it would cover the screen of whoever runs the tests.
    func showPerformance(_ on:Bool) {perform=on;invalidate()}
}

// MARK: Files and time

// `--test`: how the stage keeps its pace, the clock of a song, and the files.
func tests()throws {
    try paceCheck();try songClockCheck()
    // Two notes on the drum channel, at 96 ticks a beat.
    let midi:[UInt8]=[77,84,104,100,0,0,0,6,0,0,0,1,0,96,77,84,114,107,0,0,0,20,0,153,36,112,24,137,36,0,72,153,38,99,24,137,38,0,0,255,47,0]
    let file=URL(fileURLWithPath:"build/Pattern.mid")
    try Data(midi).write(to:file)
    guard try readMIDI(file).tracks[0].midi?.notes.count==2 else{throw Problem("The MIDI file has two notes")}
    for p in try benchProjects() {
        try p.validate()
        guard try JSONDecoder().decode(Project.self,from:JSONEncoder().encode(p))==p else{throw Problem("\(p.name) changes when it is saved")}
    }
    print("Pace, song clock, MIDI files and every demo as a file passed")
}
// Run inside a real AppKit window with a real audio clock and presentation
// surfaces. Issue a continuous diagonal gesture, switching panes halfway.
func benchmarkNavigation(_ e:Editor)throws {
    let projects=[Project.seismic(),Project.supernova(),try Project.song()]
    var project=0,step=0
    var started=0.0,audio=0.0,first=0,direct=0
    var costs=[Double](),intervals=[Double]()
    var last=0.0
    func begin(){
        let next=projects[project]
        e.replace(next);e.seek(next.score ? 96:5.5)
        e.play()
        step=0;costs=[];intervals=[]
        started=e.now+1
        print("Testing",next.name,"visible",e.window!.isVisible,"GPU",e.display.metal.device?.name ?? "none")
        fflush(stdout)
    }
    begin()
    let activity=ProcessInfo.processInfo.beginActivity(options:[.userInitiated,.latencyCritical],reason:"Benchmark interactive playback")
    let timer=Timer(timeInterval:1/60,repeats:true){ timer in
        if e.now<started {return}
        if step==0 {
            e.zoomTimeline(3);e.zoomTimeline(4,piano:true);e.zoomRows(1.42,e.laneStart+64)
            started=e.now;audio=e.pos;first=e.display.frames;direct=e.display.directFrames
        }
        let start=e.now
        if step>0 {intervals.append((start-last)*1000)}
        last=start
        let x=Double(step)*0.09
        let pt=P(x:e.timelineX+285,y:step<72 ? e.laneStart+60:e.keyArea.midY)
        e.scrollGrid(pt,-4*cos(x),sin(x),[])
        e.displayIfNeeded()
        costs.append(1000*(e.now-start))
        step+=1
        if step<144 {return}
        let elapsed=e.now-started
        let rendered=e.display.frames-first
        let directCount=e.display.directFrames-direct
        func stats(_ values:[Double])->String {
            let sorted=values.sorted()
            return String(format:"mean %.2f, p95 %.2f, max %.2f ms",values.reduce(0,+)/Double(values.count),sorted[sorted.count*95/100],sorted.last!)
        }
        print(e.p.name,"scroll + display",stats(costs),"interval",stats(intervals),"frames",rendered,"direct",directCount,"in",elapsed,"audio beats",e.pos-audio,"size",e.display.lastSize)
        fflush(stdout)
        guard e.playing,e.pos != audio,rendered>0 else{print("Transport or visual stopped");exit(1)}
        if !e.p.score && e.display.metalAvailable && directCount==0 {print("Missing direct Metal frames");exit(1)}
        if e.p.score {
            let rep=e.bitmapImageRepForCachingDisplay(in:e.bounds)!
            e.cacheDisplay(in:e.bounds,to:rep)
            try? png(rep.cgImage!,"build/LiveRush.png")
        }
        e.stop();project+=1
        if project==projects.count {timer.invalidate();ProcessInfo.processInfo.endActivity(activity);exit(0)}
        begin()
    }
    RunLoop.main.add(timer,forMode:.common)
}
