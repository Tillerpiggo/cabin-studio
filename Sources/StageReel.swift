import AppKit
import Metal
import QuartzCore

// The stage in fullscreen. In the editor a frame starts when the one before it
// is done and is shown as soon as it is ready. That is quickest for the hands,
// but one frame that takes a little longer than the screen allows leaves a gap.
// In fullscreen the screen itself sets the pace: every frame starts with a
// refresh and is drawn for a later one, on which it is shown, and the next may
// start before it is done. So frames are evenly spaced as long as the graphics
// processor keeps up on average.
final class StageReel:NSObject {
    // For the comparison in `--latency --full`.
    static var off=false
    // Whether anything on stage moves by itself.
    var moving=false
    fileprivate var link:CADisplayLink?,fired = -1.0,flying=0
    // How many refreshes after its start a frame is shown. One is enough if
    // nobody else needs the graphics processor. More bridge the moments in which
    // another program holds it.
    static let most=5
    fileprivate(set) var lead=1
    // How many frames may be under way: one more than usual, as the first of them
    // is only a little late. When they take longer than a refresh on average, two
    // keep the graphics processor busy, and more would only fall behind the sound.
    fileprivate func room(_ period:Double)->Int {costs.reduce(0,+)>period*Double(costs.count) ? 2:min(StageReel.most,lead+1)}
    private var costs=[Double]()    // of the last second
    private var late=[Double](),calm=0.0,patience=4.0,raised = -100.0
    // Frames are put together one after the other, and so they end.
    fileprivate let ends=DispatchQueue(label:"studio.cabin.stage.ends",qos:.userInteractive,autoreleaseFrequency:.workItem)
    fileprivate var ended=0.0       // known to `ends` only
    private let gate=NSLock()
    private var current=0
    // An edit or a jump in the song makes the frames under way useless.
    var revision:Int {
        get {gate.withLock{current}}
        set {gate.withLock{current=newValue}}
    }
    // It counts as fired, so that it has a moment to begin.
    fileprivate func start(_ l:CADisplayLink,_ clock:Double) {link=l;fired=clock;lead=1;late=[];costs=[];calm=clock;patience=4}
    fileprivate func stop() {link?.invalidate();link=nil}
    // Whether the screen drives the stage now. A window nobody can see has no
    // refreshes, and then the editor's own clock takes over.
    func rolling(_ wanted:Bool,_ clock:Double)->Bool {wanted && link != nil && clock-fired<0.25 || flying>0}
    // Learns how many refreshes frames need, from their start until they are done,
    // and how long each keeps the graphics processor.
    func learn(_ took:Double,_ cost:Double,_ period:Double,_ clock:Double) {
        costs.append(min(0.15,cost));if costs.count>60 {costs.removeFirst()}
        if took>period*(Double(lead)-0.06) {late.append(clock)}
        late.removeAll{clock-$0>1}
        // Frames that would also have made it one refresh earlier.
        if lead==1 || took>period*(Double(lead-1)-0.25) {calm=clock}
        if late.count>1,lead<StageReel.most {
            // Too soon given up: next time it waits longer.
            patience=clock-raised<patience+4 ? min(60,patience*2):4
            lead+=1;late=[];calm=clock;raised=clock
        }else if clock-calm>patience {lead-=1;late=[];calm=clock}
    }

    // For the tests: when frames reached the screen, which beat they show, and when
    // they were due, if they had a refresh of their own.
    struct Shown {let at:Double,beat:Double,due:Double?}
    static var log:[Shown]?
    private static let logGate=NSLock()
    static func take()->[Shown] {logGate.withLock{defer{log=[]};return (log ?? []).sorted{$0.at<$1.at}}}
    func watch(_ d:CAMetalDrawable,_ beat:Double,_ due:Double?=nil) {
        guard StageReel.log != nil else{return}
        d.addPresentedHandler{ d in
            let at=d.presentedTime
            if at>0 {StageReel.logGate.withLock{StageReel.log?.append(Shown(at:at,beat:beat,due:due))}}
        }
    }
}

extension Editor {
    // Starts and stops with every new layout.
    func rollStage() {
        let r=display.reel,wanted=perform && !StageReel.off && display.metalAvailable && window != nil && previewWindow?.isVisible != true
        guard wanted != (r.link != nil) else{return}
        guard wanted else{r.stop();display.pending=true;return}
        let link=displayLink(target:self,selector:#selector(refreshed(_:)))
        link.preferredFrameRateRange=CAFrameRateRange(minimum:48,maximum:75,preferred:60)
        link.add(to:.main,forMode:.common)
        r.start(link,now)
    }
    @objc func refreshed(_ link:CADisplayLink) {
        let d=display,r=d.reel,clock=now
        r.fired=clock
        let period=clamp(link.targetTimestamp-link.timestamp,1.0/240,1.0/20),begin=link.timestamp
        guard perform,r.moving || d.pending,!d.busy,r.flying<r.room(period) else{return}
        let size=r.moving ? d.pace.fit(1080,clock,ahead:true){Gpu.Kernel.drawable()}:1080,way=r.moving ? d.pace.way:d.pace.draws
        if playing {pos=lead>0 ? positionOf(audio.mixer):songClock.read(positionOf(audio.mixer),clock,rate:beatRate,turn:p.turn,end:p.length)}
        // A frame with more time shows a later moment, so that the stage is never
        // behind the sound. Each shows the beat of its refresh, not of the moment
        // this got its turn.
        let wait=Double(r.lead-1)*period,rolls=playing && lead<=0 && songClock.running
        let time=rolls ? SongClock.ahead(pos,(begin-clock+wait)*beatRate,p.turn,p.length):pos
        let ahead=(begin-clock+wait)*beatRate
        let snapshot=liveScene(scene),revision=previewRevision,bursts=flashes(),ages=live.map{(clock-$0)*beatRate+ahead},moving=r.moving
        // A pad that was only just struck is on stage at once.
        let parts=liveParts(ahead:max(0,ahead)).mapValues{$0.map{n in var n=n;n.start=min(n.start,time);return n}}
        let target=link.targetTimestamp+wait,layer=d.metal
        // The whole screen, with as many pixels as the picture has.
        let least=max(1,min(width,height)),area=CGSize(width:2*(Double(size)*width/least/2).rounded(),height:2*(Double(size)*height/least/2).rounded())
        d.pending=false;d.lastSubmit=clock;d.lastSize=size;r.flying+=1
        d.renderer.async { [weak self] in
            let take=Gpu.shared.map{Take($0,draws:way)},own=take?.picture(size)
            if let take,let own {
                snapshot.picture(take,time,snapshot.playing(ages,parts,bursts),own)
                take.depart()
            }
            r.ends.async {
                // macOS has only three places for pictures on their way to the
                // screen, and is late to free one when it is busy itself. Only a
                // picture that is well under way asks for its place.
                var sheet:CAMetalDrawable?
                if let take,let own,revision==r.revision {
                    if layer.drawableSize != area {layer.drawableSize=area}
                    if let next=layer.nextDrawable(),next.texture.width==Int(area.width) {take.show(own,next.texture);sheet=next}
                }
                let good=take?.finish()==true,done=CACurrentMediaTime(),shown=good && sheet != nil && revision==r.revision
                if let sheet,shown {r.watch(sheet,time,target);sheet.present(at:target-0.002)}
                // How long it kept the graphics processor from the next one.
                let span=take?.span ?? (from:0.0,to:0.0),cost=max(0,span.to-max(span.from,r.ended))
                r.ended=span.to
                DispatchQueue.main.async {
                    r.flying-=1
                    guard let self else{return}
                    guard shown,revision==self.previewRevision else{d.pending=true;return}
                    d.average=d.average==0 ? cost:d.average*0.85+cost*0.15
                    if moving {d.pace.learn(size,way,cost);r.learn(done-begin,cost,period,self.now)}
                    d.frames+=1;d.directFrames+=1;d.lastFrame=time
                    if !d.showMetal {d.showMetal=true;self.layoutDisplay()}
                }
            }
        }
    }
}

// `--latency --full`: how evenly the stage moves in fullscreen, as the screen
// tells it. Only a sliver of the window can be seen, at the edge of the screen, so
// that whoever runs this can go on working. The same few seconds play the old way
// and the new way in turns, because other programs disturb both alike.
func fullTiming(_ e:Editor)throws {
    let args=CommandLine.arguments
    var projects=[Project.latticeDemo(),.carapaceDemo(),.gladeDemo()]
    if let i=args.firstIndex(of:"--file") {projects=try args[(i+1)...].prefix{!$0.hasPrefix("-") && !$0.hasPrefix("at=")}.map{try JSONDecoder().decode(Project.self,from:Data(contentsOf:URL(fileURLWithPath:$0)))}}
    // With `--whole-screen` it takes the screen, and tells of every turn by itself,
    // so that a load can be started in between. `--now` leaves the old way out.
    let from=args.first{$0.hasPrefix("at=")}.flatMap{Double($0.dropFirst(3))},whole=args.contains("--whole-screen"),only=args.contains("--now")
    let rounds=args.firstIndex(of:"--rounds").flatMap{Int(args[$0+1])} ?? (whole ? 4:6),slice=3.0
    guard let window=e.window,let screen=NSScreen.main?.visibleFrame else{throw Problem("No screen")}
    if whole {
        NSApp.activate(ignoringOtherApps:true);window.makeKeyAndOrderFront(nil);window.toggleFullScreen(nil)
    }else{
        // Also over another program that fills the screen. As a square it is all
        // stage, up to its edge.
        NSApp.setActivationPolicy(.accessory);window.collectionBehavior=[.canJoinAllSpaces,.fullScreenAuxiliary,.stationary]
        window.setContentSize(NSSize(width:1024,height:1024))
        window.setFrameOrigin(P(x:screen.maxX-12,y:screen.minY+40));window.level = .floating;window.orderFrontRegardless()
    }
    StageReel.log=[]
    struct Tally {
        var gaps=[Double](),jolts=[Double](),late=[Double](),time=0.0,sizes=[Int:Int](),costs=[Double](),leads=[Double](),drawn=0
        func tell(_ name:String) {
            let g=gaps.sorted(),j=jolts.sorted(),l=late.sorted(),n=g.count
            guard n>9 else{print("  \(name) the screen showed \(n) frames");return}
            func at(_ x:[Double],_ share:Double)->Double {x.isEmpty ? 0:x[min(x.count-1,Int(Double(x.count)*share))]}
            func mean(_ x:[Double])->Double {x.reduce(0,+)/Double(max(1,x.count))}
            let shares=sizes.sorted{$0.key>$1.key}.map{"\($0.key): \($0.value*100/sizes.values.reduce(0,+))%"}.joined(separator:" ")+(drawn>0 ? "  drawn \(drawn*100/sizes.values.reduce(0,+))%":"")
            print(String(format:"  %@  %5.1f fps  gap median %5.1f  p95 %5.1f  max %5.1f ms   motion off by median %4.1f  p95 %4.1f ms   after its refresh %5.1f  p95 %5.1f ms   frame %5.2f ms  lead %.1f  ",
                         name,Double(n)/time,at(g,0.5),at(g,0.95),g[n-1],at(j,0.5),at(j,0.95),at(l,0.5),at(l,0.95),mean(costs),mean(leads))+shares)
        }
    }
    var project = -1,round=0,began=0.0,tallies=[Tally(),Tally()]
    func way(_ old:Bool) {
        e.perform=false;e.layoutDisplay();StageReel.off=old;e.display.pace=Pace()
        e.perform=true;e.invalidate();e.layoutDisplay()
        e.seek(from ?? e.p.length*0.3);if !e.playing {e.play()}
        began=e.now+(whole && round==0 ? 3:1.2)
    }
    func next() {
        project+=1;round=0;tallies=[Tally(),Tally()]
        guard project<projects.count else{e.stop();exit(0)}
        e.stop();e.saved=e.p;e.replace(projects[project]);e.until=0
        print(e.p.name)
        way(!only)
    }
    next()
    let timer=Timer(timeInterval:0.01,repeats:true){ _ in
        let t=e.now,k=only ? 1:round%2,name=k==0 ? "before":"now   "
        guard t>=began else{_=StageReel.take();return}
        tallies[k].sizes[e.display.lastSize,default:0]+=1;tallies[k].drawn+=e.display.pace.draws ? 1:0
        guard t-began>=slice else{return}
        let seen=StageReel.take(),rate=e.beatRate
        for (a,b) in zip(seen,seen.dropFirst()) {
            let gap=b.at-a.at;tallies[k].gaps.append(gap*1000)
            // How far the picture moved, compared with the time it was looked at.
            if b.beat>a.beat {tallies[k].jolts.append(abs((b.beat-a.beat)/rate-gap)*1000)}
        }
        tallies[k].late+=seen.compactMap{s in s.due.map{(s.at-$0)*1000}}
        tallies[k].time+=t-began;tallies[k].costs.append(e.display.average*1000);tallies[k].leads.append(Double(e.display.reel.lead))
        round+=1
        if whole {tallies[k].tell(name);fflush(stdout);tallies[k]=Tally()}
        guard round==rounds else{way(!only && round%2==0);return}
        if !whole {for (t,name) in zip(tallies,["before","now   "]) where !t.gaps.isEmpty {t.tell(name)}}
        fflush(stdout);next()
    }
    RunLoop.main.add(timer,forMode:.common)
}
