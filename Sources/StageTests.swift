import AppKit
import Metal
import QuartzCore

// The stage pair and the way pads are played without a list of them.
extension Editor {
    // Play a pad with its letter, through real key events. `body` runs while the
    // key is down.
    func strike(_ letter:Character,_ body:(Pitch)throws->Void={_ in})throws {
        guard let i=helixKeys.firstIndex(of:letter) else{throw Problem("No pad on \(letter)")}
        let code=[UInt16]([6,7,8,9,11,45,46,43,47,44,12,13])[i]
        func event(_ kind:NSEvent.EventType)->NSEvent {
            NSEvent.keyEvent(with:kind,location:.zero,modifierFlags:[],timestamp:now,windowNumber:window?.windowNumber ?? 0,context:nil,characters:String(letter),charactersIgnoringModifiers:String(letter),isARepeat:false,keyCode:code)!
        }
        keyDown(with:event(.keyDown))
        guard let h=held.last(where:{$0.key=="k\(code)"}) else{throw Problem("The \(letter) key played nothing")}
        try body(h.event)
        keyUp(with:event(.keyUp))
        guard !held.contains(where:{$0.key=="k\(code)"}) else{throw Problem("The \(letter) key is stuck")}
    }
    // Performance mode without the full screen. macOS changes that in its own time,
    // and it would cover the screen of whoever runs the tests.
    func showPerformance(_ on:Bool) {perform=on;invalidate()}
    // The twelve keys the letters play, in order.
    func struck()throws->[Int] {
        var out=[Int]()
        for c in helixKeys {try strike(c){out.append($0.pitch)}}
        seek(pos)
        return out
    }
}

func stageUI(_ e:Editor,_ capture:(String)throws->Void)throws {
    func need(_ ok:Bool,_ what:String)throws {if !ok {throw Problem("Stage: "+what)}}
    func open(_ p:Project,_ beat:Double,_ lane:Int?=nil) {
        e.saved=e.p;e.replace(p);e.until=0
        if let lane {e.selectLane(lane)}
        e.seek(beat)
    }
    let sizes=[("",1400.0,880.0),("Small",1024,704)]
    for (tag,w,h) in sizes {
        e.window?.setContentSize(NSSize(width:w,height:h))
        open(.glassGarden(),5.3,4);try capture("StageParts"+tag)
        open(.helixDemo(),8.72);try capture("StageHelix"+tag)
        let fx=Project.fxDemo(),insert=fx.tracks.lastIndex{$0.isFX}!
        open(fx,9.3,insert);try capture("StageEffect"+tag)
        let stacks=Project.stackedDemo()
        open(stacks,5.2);e.pressRow(.stack(stacks.groups[0].id));try capture("StageStack"+tag)
        let rift=Project.riftDemo()
        open(rift,16.5,rift.tracks.firstIndex{$0.instrument==riftID});try capture("StageRift"+tag)
        let masque=Project.masqueDemo()
        open(masque,14.6,masque.tracks.firstIndex{$0.instrument==masqueID});try capture("StageMasque"+tag)
        open(.seismic(),6.2,3);try capture("StageSeismic"+tag)
        e.toggleSolo();try capture("StageAlone"+tag);e.toggleSolo()
    }
    try subjects(e,open,need)
    try livePair(e,open,need)
    print("Stage pair: subjects, matching pictures, live playing, scrubbing and hands, switch, budget and Metal copy passed")
}
private func pixels(_ i:CGImage)->Data {i.dataProvider!.data! as Data}
private func subjects(_ e:Editor,_ open:(Project,Double,Int?)->Void,_ need:(Bool,String)throws->Void)throws {
    var s:Subject {e.solo.subject}
    open(.glassGarden(),5.3,4)
    try need(s.keep==[4] && !s.same && s.note.isEmpty && s.name==e.p.tracks[4].name,"one track of several")
    let kept=e.solo
    e.seek(3);try need(e.solo===kept,"moving the playhead must not build the scene again")
    e.edit{$0.tracks[4].mute=true}
    try need(e.solo !== kept && s.keep==[4] && s.note=="muted","a muted track still shows")
    e.restore();e.selectLane(3);try need(s.keep==[3],"the selection chooses the track")
    // An effect shows its host through the chain so far. A bypassed one does nothing.
    let fx=Project.fxDemo(),host=fx.tracks.firstIndex{!$0.isFX && !fx.rack(fx.tracks.firstIndex(of:$0)!).isEmpty}!,rack=fx.rack(host)
    open(fx,9.3,rack[1])
    try need(rack.count==3 && s.keep==[host,rack[0],rack[1]] && !s.same,"an effect keeps what comes before it")
    e.selectLane(host);try need(s.keep==Set([host]+rack) && s.same,"the instrument keeps its whole rack")
    e.edit{$0.tracks[rack[0]].mute=true};e.selectLane(rack[1])
    try need(s.keep==[host,rack[1]],"a bypassed effect stays out")
    e.selectLane(rack[0]);try need(s.note=="off","a bypassed effect says so")
    // Stacks.
    let stacks=Project.stackedDemo(),id=stacks.groups[0].id
    open(stacks,5.2,3);e.pressRow(.stack(id))
    try need(s.keep==Set(stacks.members(id)) && s.name==stacks.groups[0].name,"a stack shows its tracks")
    e.selectLane(4);try need(e.soloStack==nil && s.keep==[4],"selecting a track lets go of the stack")
    // Rift and Masque show what they are given.
    let rift=Project.riftDemo(),r=rift.tracks.firstIndex{$0.instrument==riftID}!
    open(rift,16.5,r)
    var still=rift.forEditing();still.tracks[r].mute=true;still.glow=0;still.spin=0
    try need(s.name=="Before Rift" && !s.keep.contains(r) && !s.same && !s.card,"Rift shows the stage before it")
    try need(pixels(e.soloPicture(300))==pixels(Scene(still).render(16.5,size:300)),"the stage before Rift must match a project without it")
    e.edit{q in for i in q.tracks.indices where i != r {q.tracks[i].mute=true}}
    try need(s.card && s.keep==[r],"Rift on its own shows the test card")
    let rest=pixels(e.soloPicture(300))
    try e.strike("z"){_ in e.held[0].started-=0.15;try need(pixels(e.soloPicture(300))==rest,"the card must rest while Rift plays")}
    // A piece of the Exhibit that the song keeps under the floor still stands in its
    // own picture, and in the picture of its effects. In a stack it follows the song.
    let show=Project.exhibitDemo()
    for r in show.tracks.indices where show.tracks[r].instrument==exhibitID {
        let beat=stride(from:0.5,to:show.length,by:1).first{show.tracks[r].level($0)==0}!
        open(show,beat,r)
        func apart(_ a:CGImage,_ b:CGImage)->Double {let x=coarse(a,24,24),y=coarse(b,24,24);return zip(x,y).map{abs($0-$1)}.max()!}
        let name=show.tracks[r].name,own=e.soloPicture(240),song=Scene(show.alone([r])).render(beat,size:240)
        var up=show.alone([r]);up.tracks[r].curves=nil
        let there=Scene(up).render(beat,size:240)
        print("Exhibit",name,String(format:"%.0f from the empty stage, %.0f from a full level",apart(own,song),apart(own,there)))
        try need(apart(own,song)>40 && apart(own,there)<apart(own,song),"\(name) is out of sight in its own picture")
    }
    var low=Project.helixDemo().forEditing();low.tracks[3].volume=0.8;low.tracks[3].curves=["Level":[0:1,16:0.2,32:1.2]]
    let lifted=low.tracks[3].inSight
    try need((0...40).map{Double($0)/4}.allSatisfy{lifted.level($0)>0.499 && lifted.level($0)>low.tracks[3].level($0)-0.001},"a lifted track must stay in sight all the time")
    try need(zip([0.0,4,8],[0.8,0.5,0.96]).allSatisfy{abs(lifted.level($0)-$1)<0.001},"only what is too low is lifted")
    open(low,4,3);try need(!s.same,"a track that is lifted is not the finished picture")
    low.tracks[3].curves=["Level":[0:1,16:0.7]];open(low,4,3);try need(s.same && low.tracks[3].inSight==low.tracks[3],"a track that stays up is")
    // Whenever one picture is shown twice, drawing it alone must give the same pixels.
    var twice=0
    for p in [Project.beat(),.glassGarden(),.fxDemo(),.cloneDemo(),.helixDemo(),.latticeDemo(),.rosetteDemo(),.loomDemo(),.murmurDemo(),.passageDemo(),.solidsDemo(),.popDemo(),.hyperspace(),.masqueDemo(),.riftDemo(),.stackedDemo(),.supernova(),.eventide(),.seismic()] {
        open(p,0,nil)
        for lane in e.p.tracks.indices {
            e.selectLane(lane)
            guard s.same else{continue}
            twice+=1
            for beat in [1.3,9.1] where beat<e.p.length {
                e.pos=beat
                try need(pixels(e.soloPicture(240))==pixels(e.scene.render(beat,size:240)),"\(p.name), \(e.p.tracks[lane].name): shown twice but not the same")
            }
        }
    }
    try need(twice>=8,"single instruments must be drawn once, found \(twice)")
}
private func livePair(_ e:Editor,_ open:(Project,Double,Int?)->Void,_ need:(Bool,String)throws->Void)throws {
    func run(_ seconds:Double) {RunLoop.main.run(until:Date(timeIntervalSinceNow:seconds))}
    func settle(_ what:String)throws {
        let patience=e.now+8
        // A few ticks of the editor's clock, so that it has noticed the change.
        run(0.06)
        repeat {run(0.02)}while (e.display.pending || e.display.busy || e.duo.pending || e.duo.busy) && e.now<patience
        try need(!e.duo.pending && !e.duo.busy,"the left picture never came: "+what)
    }
    func left()throws->CGImage {
        guard let shown=e.duo.photo else{throw Problem("Stage: no left picture")}
        return shown
    }
    open(.glassGarden(),5.3,4);try settle("paused")
    try need(pixels(try left())==pixels(e.soloPicture(try left().width)),"the paused picture must be the track alone")
    let before=pixels(try left());e.seek(6.6);try settle("moving the playhead")
    try need(pixels(try left()) != before,"the left picture must follow the playhead")
    let third=pixels(try left());e.selectLane(3);try settle("another track")
    try need(pixels(try left()) != third,"the left picture must follow the selection")
    let quiet=pixels(try left()),patience=e.now+8;e.press(3,70,1,"hand")
    while pixels(try left())==quiet,e.now<patience {run(0.02)}
    try need(pixels(try left()) != quiet,"the left picture must follow the hands")
    e.release("hand");e.seek(6.6)
    // Playing moves both. The left one never gets ahead of the finished one.
    e.play();run(0.4)
    let a=(e.display.frames,e.duo.frames);run(1)
    let b=(e.display.frames-a.0,e.duo.frames-a.1)
    print("In one second of Glass Garden:",b.0,"finished frames,",b.1,"of the track alone")
    try need(b.0>4 && b.1>0 && b.1<=b.0+2,"both pictures must play")
    e.stop();try settle("stopped")
    // Hidden, it costs nothing. The switch is remembered.
    let store=Duo.store;Duo.store=UserDefaults(suiteName:"studio.cabin.tests")!;defer{Duo.store=store}
    let one=e.stageRect
    e.toggleSolo();e.layoutDisplay()
    try need(e.duo.screen.isHidden && e.duo.metal.isHidden && e.stagePair.solo==nil && Duo.store.object(forKey:"InstrumentView") as? Bool==false,"the switch must hide the view and be remembered")
    let still=e.duo.frames;e.seek(2);run(0.2);try need(e.duo.frames==still,"a hidden view must not be drawn")
    e.toggleSolo();try settle("showing it again")
    try need(e.duo.frames>still && e.stageRect==one && Duo.store.object(forKey:"InstrumentView") as? Bool==true,"the switch must bring it back")
    e.showPerformance(true);e.layoutDisplay();try need(e.duo.screen.isHidden && e.duo.metal.isHidden,"performance shows only the final picture");e.showPerformance(false)
    // Late frames make the left picture smaller, then rarer. It never waits for good.
    let u=Duo()
    try need(u.fit(600,0.006,10)==600,"a new track starts at full size")
    for (n,ms) in [(600,9.0),(480,7),(360,4)] {u.learn(n,ms/1000)}
    try need(u.fit(600,0.006,10)==360 && u.fit(600,0.008,10)==480,"the largest size that fits")
    u.learn(240,0.003);u.last=10
    try need(u.fit(600,-0.01,10.02)==nil && u.fit(600,-0.01,10.05)==240,"over budget it takes a small share of the time")
    for _ in 0..<300 {u.learn(360,0.004)}
    try need(u.fit(600,0.006,10)==600,"larger sizes must be tried again")
    // The copy for the second Metal layer is exact.
    let scene=Scene(.helixDemo().forEditing()),planes=[CAMetalLayer(),CAMetalLayer()],done=DispatchSemaphore(value:0)
    for l in planes {l.device=e.display.metal.device;l.pixelFormat = .bgra8Unorm;l.framebufferOnly=false;l.drawableSize=CGSize(width:480,height:480)}
    var shown=[Data]()
    DispatchQueue.global().async {
        var copy:CAMetalDrawable?
        if let d=scene.renderDirect(planes[0],8.7,480,[10,10,10],[:],[:],then:{copy=planes[1].twin(of:$1,$0)}),let copy {shown=[d.texture,copy.texture].map{pixels($0.photo!)}}
        done.signal()
    }
    done.wait()
    try need(shown.count==2 && shown[0]==shown[1] && Set(shown[0]).count>50,"the second Metal layer must show the same picture")
}
