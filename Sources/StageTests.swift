import AppKit
import Metal
import QuartzCore

// The stage and the way pads are played without a list of them.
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
    }
    // One picture, in the middle and as large as the stage allows, whatever is selected.
    e.window?.setContentSize(NSSize(width:1400,height:880));open(.glassGarden(),5.3,4)
    let square=e.stageSquare,room=e.stage
    try need(abs(square.midX-room.midX)<1 && room.contains(square) && square.width>=floor(min(room.width-24,room.height-34)),"the picture must fill the stage: \(square) in \(room)")
    try need(e.stageRect==square && e.layer!.sublayers!.contains{$0 === e.display.metal},"the live picture sits there")
    func run(_ seconds:Double) {RunLoop.main.run(until:Date(timeIntervalSinceNow:seconds))}
    func settle(_ what:String)throws {
        let patience=e.now+8
        run(0.06)
        repeat {run(0.02)}while (e.display.pending || e.display.busy) && e.now<patience
        try need(!e.display.pending && !e.display.busy,"the picture never came: "+what)
    }
    try settle("paused");let paused=e.display.frames
    e.seek(6.6);try settle("moving the playhead");try need(e.display.frames>paused && e.display.lastFrame==6.6,"the picture must follow the playhead")
    e.play();run(0.4);let from=e.display.frames;run(1);let drawn=e.display.frames-from
    print("In one second of Glass Garden:",drawn,"frames");try need(drawn>4,"the picture must play")
    e.stop();try settle("stopped")
    e.showPerformance(true);try need(e.stageRect.height>square.height,"performance fills the window");e.showPerformance(false)
    print("Stage: one picture in its place, scrubbing, live playing and performance passed")
}
