import AppKit
import AVFoundation
func png(_ image:CGImage,_ path:String)throws {
    let data=NSBitmapImageRep(cgImage:image).representation(using:.png,properties:[:])!
    try data.write(to:URL(fileURLWithPath:path))
}
/// The song is private and not in Git, so a fresh clone can't run the checks that need it.
func songURL() throws->URL {
    guard let url=try Project.song().audioURL else {
        throw Problem("This check needs Resources/arealsong_mix.mp3, which is not in the repository. See Checks in README.md for the ones that run without it.")
    }
    return url
}
func tests() throws{
    try paceCheck();try songClockCheck()
    let song=try songURL()
    let p=try Project.song()
    let scene=Scene(p)
    let c=try Clip(song)
    testTempos(c)
    if let i=CommandLine.arguments.firstIndex(of:"--legacy"),i+1<CommandLine.arguments.count {
        let url=URL(fileURLWithPath:CommandLine.arguments[i+1])
        let legacy=try JSONDecoder().decode(Project.self,from:Data(contentsOf:url))
        try legacy.validate();precondition(legacy==p)
        print("Version 1 song verified")
    }
    try JSONEncoder().encode(Project.glassGarden()).write(to:URL(fileURLWithPath:"build/Glass Garden.cabin"))
    let imported=try demoMIDI()
    var layered=Project.beat()
    layered.version=2;layered.tracks+=imported.tracks
    layered.tracks[3].instrument=0;layered.tracks[4].instrument=2;layered.tracks[5].instrument=5
    try layered.validate()
    let mix=Scene(layered)
    let image=mix.render(0.23,size:360)
    try png(image,"build/Layered.png")
    precondition(mix.notes.count==Scene(.beat()).notes.count)
    var muted=layered
    for i in 3..<6 {muted.tracks[i].mute=true}
    func bytes(_ scene:Scene)->Data {scene.render(0.23,size:360).dataProvider!.data! as Data}
    precondition(bytes(mix) != bytes(Scene(muted)) && bytes(Scene(.beat()))==bytes(Scene(muted)))
    try Movie().write(mix,nil,to:URL(fileURLWithPath:"build/Layered.mp4")){_ in}
    print("Song",c.duration,scene.notes.count)
    try p.validate()
    try JSONEncoder().encode(p).write(to:URL(fileURLWithPath:"build/Confluence Rush.cabin"))
    let testClip=c.mapAttacks(120,64)
    print("Audio attack analysis",testClip.map{$0.count})
    precondition(testClip.allSatisfy{!$0.isEmpty})
    let midi: [UInt8]=[77,84,104,100,0,0,0,6,0,0,0,1,0,96,77,84,114,107,0,0,0,20,0,153,36,112,24,137,36,0,72,153,38,99,24,137,38,0,0,255,47,0]
    let mid=URL(fileURLWithPath:"build/Pattern.mid")
    try Data(midi).write(to:mid)
    let parsed=try readMIDI(mid)
    precondition(parsed.tracks[0].midi!.notes.count==2)
    print("MIDI import passed")
    let saved=try JSONDecoder().decode(Project.self,from:JSONEncoder().encode(p))
    precondition(saved==p)
    for frame in [0,953,960,964,3852,15780] {
        try png(scene.render(Double(frame)/30,size:1080),"build/shot\(frame).png")
    }
    let start=Date()
    for frame in 0..<120 {_ = scene.render(Double(frame)/30+32)}
    print("Render fps",120/Date().timeIntervalSince(start))
    for i in instruments.indices {
        var q=Project.beat()
        for r in 0..<3 {q.tracks[r].instrument=i}
        try png(Scene(q).render(0.27,size:360),"build/inst\(i).png")
    }
    try Movie().write(Scene(.beat()),nil,to:URL(fileURLWithPath:"build/Test.mp4")){_ in}
    var short=p
    short.score=false;short.bars=2
    try Movie().write(Scene(short),c,to:URL(fileURLWithPath:"build/Excerpt.mp4")){_ in}
    let nova=Project.supernova()
    try nova.validate()
    try JSONEncoder().encode(nova).write(to:URL(fileURLWithPath:"build/Supernova.cabin"))
    print("Exporting full 16-bar Metal instrument demo")
    try Movie().write(Scene(nova),nil,to:URL(fileURLWithPath:"build/Supernova.mp4")){_ in}
    print("Test movies ready")
}

func screens(_ e:Editor)throws {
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
    if CommandLine.arguments.contains("--stage-ui") {try stageUI(e,capture);return}
    if CommandLine.arguments.contains("--clips-ui") {try clipsUI(e,capture);return}
    Mouse.held=false
    if CommandLine.arguments.contains("--menu-ui") {try menuUI(e,capture);return}
    if CommandLine.arguments.contains("--record-ui") {try recordUI(e,capture);return}
    if CommandLine.arguments.contains("--quantize-ui") {try quantizeUI(e,capture);return}
    if CommandLine.arguments.contains("--rack-ui") {try rackUI(e,capture);return}
    if CommandLine.arguments.contains("--clones-ui") {try clonesUI(e,capture);return}
    if CommandLine.arguments.contains("--divider-ui") {try dividerTests(e,capture);return}
    if CommandLine.arguments.contains("--typing-ui") {try typingTests(e);return}
    if CommandLine.arguments.contains("--loop-ui") {try loopUI(e,capture);return}
    if CommandLine.arguments.contains("--tempo-ui") {try audioTempoTests(e);return}
    if CommandLine.arguments.contains("--hits-ui") {try noteHitTests(e,capture);return}
    if CommandLine.arguments.contains("--grid-ui") {try gridTests(e,capture);return}
    if CommandLine.arguments.contains("--masque-ui") {try masqueUI(e,capture);return}
    if CommandLine.arguments.contains("--rift-ui") {try riftUI(e,capture);return}
    if CommandLine.arguments.contains("--home-ui") {try homeUI(e);return}
    if CommandLine.arguments.contains("--solids-ui") {try solidsUI(e,capture);return}
    if CommandLine.arguments.contains("--model-ui") {try modelUI(e,capture);return}
    if CommandLine.arguments.contains("--passage-ui") {try passageUI(e,capture);return}
    if CommandLine.arguments.contains("--murmur-ui") {try murmurUI(e,capture);return}
    if CommandLine.arguments.contains("--loom-ui") {try loomUI(e,capture);return}
    if CommandLine.arguments.contains("--rosette-ui") {try rosetteUI(e,capture);return}
    if CommandLine.arguments.contains("--helix-ui") {try helixUI(e,capture);return}
    if CommandLine.arguments.contains("--direct-ui") {try directUI(e,capture);return}
    precondition(e.docked && e.selected==0)
    let beat=e.p
    e.showDetail(0)
    try capture("First")
    let cell=e.zones.first{$0.help.contains("paint steps")}!
    cell.action(P(x:cell.rect.minX+cell.rect.width/10,y:cell.rect.midY),true)
    precondition(e.p.tracks[0].midi!.notes.contains{$0.start==0.25})
    e.restore()
    e.copyBar()
    e.addBar(false)
    e.pasteBar()
    precondition(e.p.tracks[0].midi!.notes.contains{$0.start==4})
    e.nudge(1);precondition(e.p.tracks[0].midi!.notes.contains{$0.start==4.25})
    e.deleteBar();precondition(e.p==beat)
    e.until=0
    e.choose(3);precondition(e.scene.project.tracks[2].instrument==3)
    e.restore();precondition(e.p==beat)
    e.addBar(true);precondition(e.p.bars==2 && e.p.tracks[0].midi!.notes.contains{$0.start==4})
    e.restore()

    e.arm()
    Thread.sleep(forTimeInterval:0.32)
    e.tick()
    print("Clock after 320 ms",e.pos)
    precondition(e.pos>0)
    e.trigger(1,0.99);precondition(e.p.tracks[1].midi!.notes.count==3)
    e.stop();e.restore()
    e.seek(0.27)
    try capture("Studio")
    e.replace(try Project.song())
    e.seek(31.77)
    precondition(e.arranging && e.span==e.p.length && e.p.bars==159)
    try capture("Song")
    let songStart=e.p
    let lanes=e.zones.filter{$0.help.contains("Double-click any bar")}
    precondition(lanes.count==3)
    let pt=P(x:e.timelineX+e.timelineWidth*0.77,y:lanes[1].rect.midY)
    e.clicks=1;lanes[1].action(pt,true);e.finishTrackBox()
    precondition(e.selected==1 && e.bar==7)
    e.clicks=2;lanes[1].action(pt,true);e.clicks=1
    let there=(pt.x-e.timelineX)/e.beatScale
    precondition(e.docked && e.bar==7 && e.rollStart<=there && there<e.rollStart+e.rollVisible && e.p==songStart)
    e.seek(there)
    try capture("Detail")
    e.toggleEditor();e.zoomTimeline(8)
    let anchor=e.viewStart
    precondition(e.span==e.p.length/8 && e.viewStart<=e.pos && e.viewStart+e.span>=e.pos)
    e.panBy(-80);precondition(e.viewStart<anchor && !e.follow)
    try capture("Zoom")
    e.showTracks(fit:true);e.expandTracks()
    try capture("All")
    e.expandTracks();e.showDetail(1)
    e.window?.setContentSize(NSSize(width:1024,height:704));e.automate=true
    try capture("Small")
    e.window?.setContentSize(NSSize(width:1400,height:880))
    e.automate=false
    e.replace(.beat())
    let imported=try demoMIDI()
    let original=e.p.tracks
    try e.insert(imported)
    precondition(e.p.tracks.count==6 && Array(e.p.tracks.prefix(3))==original)
    e.incoming(1,78,0.85);precondition(e.held.count==2);e.incoming(1,78,0)
    e.addPart();e.arm()
    e.incoming(4,60,0.9);e.incoming(4,64,0.88)
    Thread.sleep(forTimeInterval:0.19)
    e.incoming(4,60,0);e.incoming(4,64,0)
    e.stop()
    let recorded=e.p.tracks.last!.midi!.notes
    precondition(recorded.count==2 && recorded[0].duration>0.12)
    for _ in 0..<12 {e.addPart()}
    e.choose(5);precondition(e.p.tracks.last!.instrument==5 && e.p.tracks[0].instrument==0)
    e.showTracks(fit:true)
    precondition(e.arranging && e.maximized && e.laneCount==19)
    try capture("Many")
    e.expandTracks();e.showDetail(18)
    try capture("Scroll")
    let roll=e.zones.first{$0.help.contains("⌘-click to add ·")}!
    e.commandHeld=true;roll.action(P(x:roll.rect.minX+5,y:roll.rect.midY),true);e.commandHeld=false
    roll.action(P(x:roll.rect.minX+roll.rect.width*0.2,y:roll.rect.midY),false)
    precondition(e.p.tracks.last!.midi!.notes.first!.duration==1)
    e.copyBar();e.addBar(false);e.pasteBar()
    precondition(e.p.tracks.last!.midi!.notes.count==2)
    e.removePart();e.restore()
    precondition(e.p.tracks.count==19 && e.p.tracks.last!.midi!.notes.count==2)
    let decoded=try JSONDecoder().decode(Project.self,from:JSONEncoder().encode(e.p))
    try decoded.validate()
    precondition(decoded==e.p)
    e.saved=e.p
    e.replace(.beat())
    e.load(try songURL())
    precondition(e.p.tempo==120 && e.p.detected==120 && e.p.bars==159)
    e.addPart();e.p.tracks[3]=photoPart();e.selectLane(3);e.low=58;e.sync()
    e.seek(0.32);e.until=0
    try capture("Piano")
    e.showTracks(fit:true);try capture("Tracks");e.showDetail(3)
    e.roll=true;e.window?.setContentSize(NSSize(width:1024,height:704));try capture("Compact")
    let before=e.p
    try e.insert(imported)
    precondition(e.p.music==before.music && e.p.tempo==before.tempo && e.p.tracks.count==7)
    e.restore();precondition(e.p==before)
    let prior=e.p.tracks
    e.setTempo(93);e.load(try songURL())
    precondition(e.p.tempo==120 && e.p.detected==120 && e.p.tracks==prior)
    e.restore();precondition(e.p.tempo==93 && e.p.manual==true)
    try audioTempoTests(e)
    print("Live routing, piano roll, manual override and 19-track persistence passed")
    e.saved=e.p
    e.replace(.glassGarden())
    e.window?.setContentSize(NSSize(width:1400,height:880))
    e.seek(0.42);e.until=0
    try capture("GardenTracks")
    e.window?.setContentSize(NSSize(width:1024,height:704))
    try capture("GardenSmall")
    e.showDetail(3);try capture("Garden")
    e.replace(.beat())
    let wav=URL(fileURLWithPath:"build/Auto.wav")
    try makeTempoTest(wav)
    e.load(wav)
    precondition(e.arranging && e.span==24)
    try capture("AudioTracks")
    print("All bars, seek, double-click, zoom, scroll and expanded track tests passed")
    print("WAV auto tempo",e.p.tempo,"bars",e.p.bars)
    precondition(e.p.tempo==90 && e.p.bars==6)
    e.saved=e.p
    e.window?.setContentSize(NSSize(width:1400,height:880))
    e.replace(.stackedDemo());e.seek(10.42);e.until=0
    let demo=e.p
    try demo.validate()
    try JSONEncoder().encode(demo).write(to:URL(fileURLWithPath:"build/Afterglow.cabin"))
    precondition(e.docked && e.strips.count==8 && e.laneCount>=6)
    try capture("Stacked")
    let group=demo.groups[0].id
    e.folded.insert(group);e.rebuildStrips()
    precondition(e.strips.count==5 && e.scene.notes.count==Scene(demo).notes.count)
    try capture("Collapsed")
    e.folded=[];e.rebuildStrips()
    e.edit{$0.stacks?[0].mute=true}
    precondition(e.scene.notes.isEmpty && !e.p.enabled(1) && e.p.enabled(3))
    e.restore()
    e.edit{$0.stacks?[0].solo=true}
    precondition(e.p.enabled(1) && !e.p.enabled(3))
    e.restore()
    let target=demo.groups[1].id
    e.edit{$0.place(.stack(group),in:target)}
    precondition(e.p.lineage(.lane(0))==[group,target])
    e.edit{$0.place(.stack(target),in:group)}
    try e.p.validate()
    e.edit{$0.dissolve(target)}
    precondition(e.p.groups.count==1 && e.p.tracks[3].parent==nil)
    e.marked=[3,4];e.selectLane(3);e.newStack()
    precondition(e.p.groups.count==2 && e.p.tracks[3].parent==e.p.tracks[4].parent)
    e.edit{$0.tracks[3].setPoint("Weight",2,1.5)}
    e.expandTracks();try capture("StackedFull")
    let automation=e.zones.first{$0.help.contains("Draw weight automation")}!
    automation.action(P(x:e.timelineX+32*e.beatScale,y:automation.rect.midY),true)
    precondition(e.p.tracks[3].points("Weight")[128] != nil)
    let reread=try JSONDecoder().decode(Project.self,from:JSONEncoder().encode(e.p))
    try reread.validate()
    precondition(reread==e.p)
    print("Stack nesting, fold, group mute, solo, undo and automation passed")
    e.saved=e.p
    e.replace(.supernova());e.seek(0.89)
    try capture("ParticleStudio")
    e.press(3,64,0.9,"test");e.release("test")
    precondition(e.tails.count==1)
    e.seek(0.89);precondition(e.tails.isEmpty)
    e.window?.setContentSize(NSSize(width:1024,height:704))
    e.showTracks(fit:true)
    precondition(e.laneCount==6 && !e.maximized)
    try capture("NovaSmall")
    let originalNova=e.p
    let destination=P(x:54,y:e.laneStart+e.arrangementRow*0.5)
    e.finishDrop(.lane(3),at:destination)
    precondition(e.p.tracks[3].parent==e.p.groups.first?.id)
    e.restore();precondition(e.p==originalNova)
    e.showDetail(1);e.choose(6);e.showTracks(fit:true)
    let restored=try JSONDecoder().decode(Project.self,from:JSONEncoder().encode(e.p))
    try restored.validate()
    precondition(restored==originalNova)
    print("Compact Supernova, drop into stack, and project round trip passed")
    e.saved=e.p;e.window?.setContentSize(NSSize(width:1400,height:924))
    e.replace(.eventide());e.seek(27)
    precondition(e.p.name=="Eventide" && e.untouched && e.audio.clip != nil)
    try capture("WaterStudio")
    e.window?.setContentSize(NSSize(width:1024,height:704))
    e.replace(.eventide())
    precondition(e.docked && e.laneCount>=2 && !e.maximized)
    try capture("WaterSmall")
    e.trigger(0,0.7)
    precondition(e.flashes()[0]?.count==1)
    e.press(3,76,0.9,"water");e.release("water")
    precondition(e.tails.count==1)
    e.seek(1);precondition(e.tails.isEmpty && e.padFlashes.isEmpty)
    print("Eventide screen, compact arrangement, pads and MIDI trails passed")
    e.replace(.seismic())
    precondition(e.selected==3 && e.untouched && !e.maximized)
    try capture("BassSmall")
    e.window?.setContentSize(NSSize(width:1440,height:924))
    e.replace(.seismic());e.seek(0.37)
    try capture("BassStudio")
    e.press(3,48,0.85,"bass")
    var audition=e.scene;audition.audition=true
    precondition(abs(audition.bassAt(e.pos,e.liveParts(),[:]).hz-130.81)<0.1)
    e.release("bass")
    precondition(e.tails.count==1)
    e.addSeismic()
    precondition(e.p.tracks.count==6 && e.p.tracks[5].audibleBass)
    e.restore()
    precondition(e.p.tracks.count==5)
    e.saved=e.p
    e.replace(.seismic())
    let seisFile=URL(fileURLWithPath:"build/BassUI.wav")
    try makeTempoTest(seisFile)
    e.load(seisFile)
    precondition(e.p.tracks[3].bassSource==2 && !e.scene.spectrum.isEmpty && e.p.tempo==90)
    e.restore()
    precondition(e.p.tracks[3].audibleBass && e.scene.spectrum.isEmpty)
    print("Seismic compact view, live keys, add bass track, audio follow and undo passed")
    e.window?.setContentSize(NSSize(width:1440,height:950))
    e.replace(.seismic());e.openDock(3)
    e.seek(0.37)
    try capture("FullMidi")
    try testNotes(e)
    try capture("NoteSelected")
    let leftGrip=e.zones.first{$0.help.contains("sidebar")}!
    e.clicks=1
    leftGrip.action(P(x:308,y:231),true)
    precondition(e.side==308)
    e.libraryWidth=nil
    let stageGrip=e.zones.first{$0.help.hasPrefix("Drag to resize ·")}!
    stageGrip.action(P(x:590,y:e.bottom),true)
    stageGrip.action(P(x:590,y:492),false)
    precondition(e.bottom==492)
    e.stageSplit=nil
    e.expandTracks();try capture("RollTall")
    e.window?.setContentSize(NSSize(width:1024,height:704))
    try capture("RollShort")
    e.window?.setContentSize(NSSize(width:1440,height:950))
    try verifyAudioEdits(e)
    try verifyDrumRoll(e,capture)
    try verifyNavigation(e,capture)
    try verifyRegions(e,capture)
    try verifyPanes(e,capture)
    try verifyMarquee(e,capture)
    try helixUI(e,capture)
    try rosetteUI(e,capture)
    try loomUI(e,capture)
    try riftUI(e,capture)
    try murmurUI(e,capture)
    try masqueUI(e,capture)
    try solidsUI(e,capture)
    try modelUI(e,capture)
    try passageUI(e,capture)
    try noteHitTests(e,capture)
    try typingTests(e)
    try dividerTests(e,capture)
    let ctx=bitmap(1024)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current=NSGraphicsContext(cgContext:ctx,flipped:false)
    let r=R(x:100,y:100,width:824,height:824)
    let base=NSBezierPath(roundedRect:r,xRadius:190,yRadius:190)
    let shadow=NSShadow();shadow.shadowBlurRadius=25;shadow.shadowOffset=NSSize(width:0,height:-15);shadow.shadowColor=ink(0,0.36);shadow.set()
    ink(ground).setFill();base.fill()
    NSShadow().set()
    NSGradient(starting:ink(0x283451),ending:ink(0x090b15))!.draw(in:base,angle:-90)
    outline(r,white,190,0.21,6)
    logo(512,512,663)
    NSGraphicsContext.restoreGraphicsState()
    try png(ctx.makeImage()!,"build/Icon.png")
}

func demoMIDI() throws -> Import {
    var file:[UInt8]=[77,84,104,100,0,0,0,6,0,1,0,3,0,96]
    func track(_ name:String,_ events:[UInt8]){
        var body:[UInt8]=[0,255,3,UInt8(name.utf8.count)]
        body+=name.utf8;body+=events;body+=[0,255,47,0]
        file+=[77,84,114,107,0,0,0,UInt8(body.count)]
        file+=body
    }
    track("Tempo",[0,255,81,3,7,161,32])
    track("Keys",[0,144,60,100,0,144,64,96,0,145,66,85,36,129,66,0,0,128,60,0,17,144,71,89,43,128,64,0,32,128,71,0])
    track("Glass",[0,144,60,112,96,128,60,0,48,144,65,80,96,128,65,0])
    let url=URL(fileURLWithPath:"build/Layers.mid")
    try Data(file).write(to:url)
    let split=try readMIDI(url)
    print("MIDI parts",split.tracks.map{($0.name,$0.midi!.input,$0.midi!.notes.count)})
    precondition(split.tracks.count==3 && split.tracks.map{$0.midi!.input}==[1,2,1])
    let notes=split.tracks[0].midi!.notes
    precondition(notes.count==3 && notes[0].pitch==60 && notes[0].start==notes[1].start)
    precondition(abs(notes[0].duration-0.375)<0.001 && abs(notes[2].start-53.0/96)<0.001 && abs(notes[1].velocity-96.0/127)<0.001)
    return split
}
func testTempos(_ clip:Clip){
    let measured=clip.estimate()
    print("Supplied song BPM",measured ?? 0)
    precondition(measured==120)
    let rate=16000
    for bpm in [0,72,90,97,108,120,127,133,145,160,175] {
        var pcm=[Float](repeating:0,count:rate*32)
        if bpm>0 {
            for step in 0...200 {
                let sync=bpm>=90 && bpm<=133
                if sync ? ![0,3,6,8,12,14].contains(step%16):step%4 != 0 {continue}
                let t=Int(round(Double(step*rate)*15/Double(bpm)))
                if t+1600>=rate*16 {break}
                for j in 0..<1600 {pcm[(t+j)*2]=Float(exp(-Double(j)/300)*sin(Double(j)*0.09)*(step%4==0 ? 1:0.62))}
            }
        }
        var strength=0.0
        let actual=detectTempo(pcm,Int32(pcm.count/2),Double(rate),&strength)
        print("BPM",bpm,"→",actual)
        precondition(abs(actual-Double(bpm))<0.55)
        if bpm==90 {
            let quiet=pcm.map{$0*0.00001}
            precondition(detectTempo(quiet,Int32(quiet.count/2),Double(rate),&strength)==0)
        }
    }
}
func photoPart()->Track {
    var m=Part()
    for (i,pitch) in [60,64,67,69,67,64,62,65,69,71,67,65].enumerated() {
        let step=[0,0,2,3,5,6,8,8,10,11,13,14][i]
        m.notes.append(Pitch(pitch:pitch,start:Double(step)/4,duration:i%6==0 ? 1.0:i%3==2 ? 0.25:0.5,velocity:0.62+0.17*Double(i%3)))
    }
    return Track(name:"Aurora",color:3,instrument:2,midi:m)
}

// Adding audio moves any project to the estimate and keeps its notes.
func audioTempoTests(_ e:Editor)throws {
    let pulse=URL(fileURLWithPath:"build/Pulse.wav"),silence=URL(fileURLWithPath:"build/Silence.wav")
    try makeTempoTest(pulse)
    let f=AVAudioFormat(standardFormatWithSampleRate:24000,channels:1)!
    try autoreleasepool{
        let quiet=AVAudioPCMBuffer(pcmFormat:f,frameCapacity:192000)!
        quiet.frameLength=192000
        try AVAudioFile(forWriting:silence,settings:f.settings).write(from:quiet)
    }
    for q in [Project.latticeDemo(),.glassGarden(),.stackedDemo()] {
        e.saved=e.p;e.replace(q)
        e.setTempo(131)
        let before=e.p
        e.load(silence)
        precondition(e.p.detected==nil && e.p.tempo==131 && e.p.manual==true)
        e.restore();precondition(e.p==before)
        e.load(pulse)
        precondition(e.p.detected==90 && e.p.tempo==90 && e.p.tracks==before.tracks)
        try e.p.validate()
        e.restore();precondition(e.p==before)
    }
    print("Audio import matches the estimated BPM in edited projects")
}
func makeTempoTest(_ url:URL)throws {
    let f=AVAudioFormat(standardFormatWithSampleRate:24000,channels:1)!
    let file=try AVAudioFile(forWriting:url,settings:f.settings)
    let pcm=AVAudioPCMBuffer(pcmFormat:f,frameCapacity:384000)!
    pcm.frameLength=384000
    for j in 0..<384000 {
        let phase=Double(j%16000)
        pcm.floatChannelData![0][j]=Float(exp(-phase/440)*sin(phase*0.08))
    }
    try file.write(from:pcm)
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
func testGPU() throws {
    guard let engine=Nova.engine else{throw Problem("GPU unavailable")}
    print(engine.gpu.name)
    var p=Project()
    p.looping=false
    p.tracks[0].instrument=6;p.tracks[0].hits[0]=Hit(v:1)
    for mode in 0...2 {
        p.tracks[0].burstMode=mode
        p.tracks[0].color=[0,4,1][mode]
        let scene=Scene(p)
        for i in [8,21,37,58] {
            try png(scene.render(Double(i)/40,size:1080),"build/Nova\(mode)-\(i).png")
        }
    }
    var q=Project.beat()
    for i in 0..<3 {q.tracks[i].instrument=6}
    let scene=Scene(q)
    for i in [0,4,9,16,27,32,56,67] {
        try png(scene.render(Double(i)/20,size:720),"build/Beat\(i).png")
    }
    let start=Date()
    for i in 0..<72 {autoreleasepool{_ = scene.render(Double(i)/24,size:720)}}
    print("Metal + CPU 720 fps",72/Date().timeIntervalSince(start))
}

func verifySpectrum()throws {
    let rate=48000,frames=rate*8
    var stereo=[Float](repeating:0,count:frames*2)
    let f=AVAudioFormat(standardFormatWithSampleRate:Double(rate),channels:2)!
    let url=URL(fileURLWithPath:"build/BassSweep.wav")
    do {
        var settings=f.settings
        settings[AVLinearPCMIsNonInterleaved]=false
        let file=try AVAudioFile(forWriting:url,settings:settings)
        let buf=AVAudioPCMBuffer(pcmFormat:f,frameCapacity:AVAudioFrameCount(frames))!
        buf.frameLength=AVAudioFrameCount(frames)
        var phase=0.0
        for i in 0..<frames {
            let t=Double(i)/Double(rate)
            let frequency=25*exp2(t*3/8)
            phase+=tau*frequency/Double(rate)
            let value=Float(0.26*sin(phase)*min(1,t*20,(8-t)*20))
            buf.floatChannelData![0][i]=value;buf.floatChannelData![1][i]=value
            stereo[2*i]=value;stereo[2*i+1] = -value
        }
        try file.write(from:buf)
    }
    var q=Project(name:"Sweep",tempo:120,bars:4)
    q.music=url.path
    q.tracks.append(Track(name:"Audio bass",color:0,instrument:8,volume:0.75,height:1.24,gap:0.4,midi:Part(),bassMode:2))
    let clip=try Clip(url),scene=Scene(q,clip)
    var bins=[Float](repeating:0,count:120*8*9)
    bassSpectrum(stereo,Int32(frames),48000,&bins,960)
    for second in 1...7 {
        let expected=25*exp2(Double(second)*3/8)
        let b=scene.bassAt(Double(second)*2,[:],[:])
        let band=expected<43 ? 0:expected<94 ? 1:2
        let k=second*120*9+3*band
        print("Sweep",expected,"Hz →",b.hz,"Hz, band",band)
        precondition(abs(b.hz-Float(expected))<5 && bins[k]>0.14 && abs(bins[k+1]-Float(expected))<5)
    }
    for hz in [0,440,1170] {
        for i in 0..<frames {
            stereo[2*i]=Float(0.3*sin(tau*Double(hz*i)/Double(rate)))
            stereo[2*i+1]=stereo[2*i]
        }
        bassSpectrum(stereo,Int32(frames),48000,&bins,960)
        for i in 0..<3 {precondition(bins[480*9+i*3]<0.0001)}
    }
    print("Swept stereo, phase cancellation, silence and treble rejection passed")
    if CommandLine.arguments.contains("--film"){
        try Movie().write(scene,clip,to:URL(fileURLWithPath:"build/Seismic-Sweep.mp4")){_ in}
    }
}
func verifySynth() {
    let m=newMixer()!
    defer{freeMixer(m)}
    var q=Project()
    q.tracks.append(Track(name:"Test",color:0,instrument:8,midi:Part(notes:[Pitch(pitch:36,start:0,duration:2,velocity:1)])))
    var left=[Float](repeating:0,count:24000),right=left
    Scene(q).configure(m)
    transport(m,0,true)
    audioBlock(m,&left,&right,24000)
    let crossings=(1..<left.count).filter{left[$0-1]<=0 && left[$0]>0}
    precondition((31...35).contains(crossings.count))
    transport(m,0.5,true)
    audioBlock(m,&left,&right,24000)
    precondition(left.map(abs).max()!>0.1)
    q.tracks[3].bassMode=1
    Scene(q).configure(m)
    transport(m,0,true)
    audioBlock(m,&left,&right,24000)
    precondition(left.allSatisfy{$0==0})
    transport(m,0,false)
    keyBass(m,11,32.7,0.9,60,0)
    audioBlock(m,&left,&right,24000)
    precondition(left.map(abs).max()!>0.1)
    keyBass(m,11,0,0,0,0)
    audioBlock(m,&left,&right,24000)
    precondition(left.suffix(12000).allSatisfy{$0==0})
    print("Synth pitch, seek into sustain, silent mode and note-off passed")
}

func testNotes(_ e:Editor)throws {
    precondition(e.docked && e.span==e.p.length && e.selected==3 && !e.all)
    let first=e.p.tracks[3].midi!.notes[0],grid=e.keyArea
    let cell=e.zones.last{$0.help.contains("⌘-click to add ·")}!
    let x=grid.minX+(first.start+first.duration/2)*e.beatScale
    let y=grid.maxY-(Double(first.pitch-e.low)+0.5)*grid.height/Double(e.rowTotal)
    let pt=P(x:x,y:y)
    e.commandHeld=false;e.option=false;e.shift=false;e.origin=pt
    cell.action(pt,true)
    precondition(e.selection==[first.id] && e.history.isEmpty)
    let event=NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:[],timestamp:0,windowNumber:e.window!.windowNumber,context:nil,characters:"\u{7f}",charactersIgnoringModifiers:"\u{7f}",isARepeat:false,keyCode:51)!
    e.keyDown(with:event)
    precondition(!e.p.tracks[3].midi!.notes.contains(first) && e.dirty)
    e.restore();precondition(e.p.tracks[3].midi!.notes.first==first)
    cell.action(pt,true)
    cell.action(P(x:x+e.beatScale*0.25,y:y-grid.height/Double(e.rowTotal)),false)
    let changed=e.p.tracks[3].midi!.notes[0]
    precondition(changed.start==first.start+0.25 && changed.pitch==first.pitch+1)
    let doc=URL(fileURLWithPath:"build/MIDI Edits.cabin")
    e.file=doc
    precondition(e.save())
    let saved=try JSONDecoder().decode(Project.self,from:Data(contentsOf:doc))
    precondition(saved==e.p)
    let url=URL(fileURLWithPath:"build/MIDI Edits.mid")
    try saved.writeMIDI(url)
    let imported=try readMIDI(url)
    precondition(imported.tracks.contains{$0.midi!.notes.contains{n in n.pitch==changed.pitch && abs(n.start-changed.start)<0.002 && abs(n.duration-changed.duration)<0.002}})
    let size=e.dockHeight
    let pianoGrip=e.zones.last{$0.help.contains("Drag to resize")}!
    pianoGrip.action(P(x:550,y:e.dockY),true)
    pianoGrip.action(P(x:550,y:e.dockY+24),false)
    precondition(e.dockHeight<size)
    e.splitHeight=nil
    let h=e.rowTotal
    e.scrollGrid(grid.origin,0,20,[.command]);precondition(e.rowTotal<h)
    e.scrollGrid(grid.origin,-35,0,[.option]);precondition(e.rollSpan<e.p.length && e.span==e.p.length)
    e.fitPart();precondition(e.rollSpan==e.p.length && e.rowTotal==h)
    e.selection=[changed.id]
    e.until=0
    print("Dock fit, selection, delete, undo, drag, resize, zoom, save and MIDI file passed")
}

func verifyAudioEdits(_ e:Editor)throws {
    var p=Project(name:"Plucked keys",tempo:120,looping:false)
    var m=Part()
    m.notes=[Pitch(pitch:57,start:0,duration:1.4,velocity:0.9),Pitch(pitch:64,start:2,duration:1.25,velocity:0.86)]
    p.tracks.append(Track(name:"Piano",color:2,instrument:7,midi:m))
    func waveform(_ project:Project)->[Float] {
        let mix=newMixer()!
        defer{freeMixer(mix)}
        Scene(project).configure(mix)
        transport(mix,0,true)
        var left=[Float](repeating:0,count:96000),right=left
        audioBlock(mix,&left,&right,96000)
        return left
    }
    let original=waveform(p)
    let crossings=(1..<24000).filter{original[$0-1]<=0 && original[$0]>0}
    precondition(abs(crossings.count-110)<=2)
    e.saved=e.p;e.replace(p);e.openDock(3)
    e.selection=[m.notes[1].id]
    let forward=NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:[],timestamp:0,windowNumber:e.window!.windowNumber,context:nil,characters:"\u{f728}",charactersIgnoringModifiers:"\u{f728}",isARepeat:false,keyCode:117)!
    e.keyDown(with:forward)
    precondition(e.p.tracks[3].midi?.notes.count==1)
    precondition(waveform(e.p).suffix(48000).allSatisfy{$0==0})
    e.edit{q in
        q.tracks[3].midi!.notes[0].pitch=69
        q.tracks[3].midi!.notes[0].start=0.5
        q.tracks[3].midi!.notes[0].duration=1
        q.tracks[3].midi!.notes[0].velocity=0.52
    }
    let url=URL(fileURLWithPath:"build/Audio-edited.cabin")
    e.file=url
    precondition(e.save())
    e.replace(p)
    e.load(url)
    let restored=waveform(e.p)
    precondition(restored.prefix(12000).allSatisfy{$0==0} && restored.suffix(48000).allSatisfy{$0==0})
    precondition(restored.map(abs).max()!<original.map(abs).max()!)
    let cycles=(12001..<36000).filter{restored[$0-1]<=0 && restored[$0]>0}
    precondition(abs(cycles.count-220)<=2)
    try Movie().write(e.scene,e.audio.clip,to:URL(fileURLWithPath:"build/Audio-edited.mp4"),size:480,fps:30){_ in}
    e.chooseSound(-1);precondition(waveform(e.p).allSatisfy{$0==0})
    e.restore()
    precondition(waveform(e.p)==restored)
    e.togglePreview()
    e.previewWindow?.setContentSize(NSSize(width:532,height:341))
    precondition(e.previewWindow?.contentView?.bounds.width==532)
    e.togglePreview()
    print("Forward Delete, project reload, 220→440 Hz, timing, duration, velocity, mute, export and stage resize passed")
}

func verifyDrumRoll(_ e:Editor,_ capture:(String)throws->Void)throws {
    let old=try Project.song()
    let migrated=old.forEditing()
    try migrated.validate()
    let a=Scene(old),b=Scene(migrated)
    for frame in [0,953,960,964,3852,15780,18981] {
        let t=Double(frame)/30
        precondition(a.render(t,size:1080).dataProvider!.data! as Data == b.render(t,size:1080).dataProvider!.data! as Data)
    }
    print("Rush timing and pixels match at seven frames including the tail")
    e.saved=e.p
    for q in [Project(name:"Untitled"),.beat(),.supernova(),.eventide(),.glassGarden(),.stackedDemo(),.seismic()] {
        e.replace(q)
        precondition(e.docked && e.span==q.length && !e.dirty)
        try e.p.validate()
        for r in q.tracks.indices {
            e.selectLane(r)
            precondition(e.docked && e.p.tracks[r].midi != nil && e.span==q.length)
            if r<3 {precondition(e.p.tracks[r].midi!.notes.count==q.tracks[r].hits.count)}
        }
    }
    e.replace(.seismic())
    e.seek(0.41)
    try capture("Default25")
    let before=e.p
    e.selectLane(0)
    e.edit{$0.tracks[0].midi?.pitchedInput=true}
    e.incoming(12,41,0.67)
    precondition(e.held.count==1 && e.held[0].event.pitch==41 && e.selected==0)
    e.incoming(12,41,0);e.restore()
    for r in 0..<3 {
        e.trigger(r,1)
        e.seek(0.41)
        try capture("DrumRoll\(r)")
        let zone=e.zones.first{$0.help.contains("Double-click any bar") && $0.help.contains(e.p.tracks[r].name)}!
        e.clicks=2
        zone.action(P(x:zone.rect.midX,y:zone.rect.midY),true)
        e.clicks=1
        precondition(e.docked && e.selected==r && e.span==e.p.length)
        let grid=e.keyArea
        let dy=grid.height/Double(e.rowTotal)
        let n=e.p.tracks[r].midi!.notes[0]
        let x=grid.minX+(n.start+0.08)*e.beatScale
        let y=grid.maxY-(Double(n.pitch-e.low)+0.5)*dy
        let cell=e.zones.last{$0.help.contains("⌘-click to add ·")}!
        e.origin=P(x:x,y:y)
        cell.action(e.origin,true)
        precondition(e.selection==[n.id])
        cell.action(P(x:x+e.beatScale*0.25,y:y-dy),false)
        let edited=e.p.tracks[r].midi!.notes[0]
        precondition(edited.start==n.start+0.25 && edited.pitch==n.pitch+1)
        precondition(e.scene.notes.contains{$0.row==r && $0.t==edited.start && $0.tune==1})
        e.deleteNotes()
        precondition(!e.p.tracks[r].midi!.notes.contains(edited) && e.docked)
        e.restore();precondition(e.p.tracks[r].midi!.notes.contains(edited))
        e.restore(true);precondition(!e.p.tracks[r].midi!.notes.contains(edited))
        e.restore();e.restore()
        precondition(e.p==before)
        e.toggleDock();precondition(!e.docked && e.arranging)
        e.toggleDock();precondition(e.docked && e.selected==r)
    }
    e.window?.setContentSize(NSSize(width:1024,height:704))
    e.replace(.eventide())
    try capture("SmallDrum")
    precondition(e.laneCount>=4 && e.docked)
    e.replace(.seismic())
    precondition(e.laneCount==5 && e.docked)
    if let i=CommandLine.arguments.firstIndex(of:"--projects"){
        for path in CommandLine.arguments.dropFirst(i+1) {
            let doc=URL(fileURLWithPath:path)
            let source=try JSONDecoder().decode(Project.self,from:Data(contentsOf:doc))
            try source.validate()
            e.load(doc)
            precondition(e.file==doc && !e.dirty && e.docked)
            try e.p.validate()
            for r in 0..<3 {precondition(e.p.tracks[r].midi!.notes.count+e.p.tracks[r].hits.count==source.tracks[r].hits.count)}
            print("Opened legacy file",doc.lastPathComponent)
        }
    }
    e.window?.setContentSize(NSSize(width:1440,height:950))
    e.replace(.beat())
    e.selectAllNotes();e.deleteNotes()
    e.edit{$0.tracks[0].solo=true}
    func samples()->[Float]{
        let mix=newMixer()!
        defer{freeMixer(mix)}
        e.scene.configure(mix);transport(mix,0,true)
        var left=[Float](repeating:0,count:48000),right=left
        audioBlock(mix,&left,&right,48000)
        return left
    }
    precondition(samples().allSatisfy{$0==0})
    try capture("EmptyRoll")
    let grid=e.keyArea,dy=grid.height/Double(e.rowTotal)
    let cell=e.zones.last{$0.help.contains("⌘-click to add ·")}!
    let start=P(x:grid.minX+e.beatScale*0.5+1,y:grid.maxY-(Double(36-e.low)+0.5)*dy)
    e.origin=start
    e.commandHeld=true;cell.action(start,true);e.commandHeld=false
    cell.action(P(x:start.x+e.beatScale*0.25,y:start.y),false)
    let n=e.p.tracks[0].midi!.notes.first!
    precondition(n.pitch==36 && n.start==0.5 && n.duration==0.5)
    let original=samples()
    e.edit{$0.tracks[0].midi!.notes[0].pitch+=12}
    let tuned=samples()
    precondition(original != tuned && tuned.prefix(12000).allSatisfy{$0==0})
    precondition(tuned[12000..<24000].contains{abs($0)>0.3})
    e.edit{$0.tracks[0].midi!.notes[0].duration=0.06}
    precondition(samples() != tuned)
    e.restore()
    let doc=URL(fileURLWithPath:"build/DrumRoll.cabin")
    e.file=doc
    precondition(e.save())
    e.load(doc)
    precondition(e.docked && samples()==tuned && !e.dirty)
    let mid=URL(fileURLWithPath:"build/DrumRoll.mid")
    try e.p.writeMIDI(mid)
    let roundTrip=try readMIDI(mid)
    precondition(roundTrip.tracks.count==3 && roundTrip.tracks.allSatisfy{$0.midi!.sourceChannel==10})
    precondition(roundTrip.tracks[0].midi!.notes.contains{$0.pitch==48 && $0.start==0.5 && $0.duration==0.5})
    try Movie().write(e.scene,nil,to:URL(fileURLWithPath:"build/DrumRoll.mp4"),size:480,fps:30){_ in}
    print("All-track piano roll, pads, pitch, timing, decay, Delete, undo, redo, persistence, MIDI and movie export passed")
}

func verifyNavigation(_ e:Editor,_ capture:(String)throws->Void)throws {
    e.saved=e.p;e.replace(.seismic())
    e.seek(0.43);e.until=0
    try capture("Timeline26")
    let previous=e.display.frames
    e.play()
    let context=bitmap(1600)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current=NSGraphicsContext(cgContext:context,flipped:true)
    e.draw(e.bounds)
    let startTime=e.now
    let area=R(x:0,y:e.bottom,width:e.width,height:e.height-e.bottom)
    for i in 0..<45 {
        autoreleasepool {
            e.scrollGrid(P(x:610,y:e.dockY+74),-1.45,0.45,[])
            if i%4==0 {e.tick();e.draw(e.bounds)}else{e.draw(area)}
        }
    }
    let elapsed=e.now-startTime
    NSGraphicsContext.restoreGraphicsState()
    let deadline=e.now+3
    while e.display.frames==previous && e.now<deadline {RunLoop.current.run(until:Date().addingTimeInterval(0.008))}
    precondition(e.display.frames>previous && e.playing && e.pos>0.43)
    print("Playback and navigation, mean draw time",1000*elapsed/45,"ms")
    e.stop();e.fitSong();e.seek(0.43)
    try capture("Timeline26")
    let original=e.p
    let handle=e.zones.last{$0.help.hasPrefix("Drag End")}!
    let point=P(x:handle.rect.midX,y:handle.rect.midY)
    e.clicks=1;e.origin=point
    handle.action(point,true)
    e.panBy(8*e.beatScale)
    handle.action(point,false)
    precondition(e.endPreview==10 && !e.dirty && e.p==original)
    try capture("DragEnd26")
    e.finishEndDrag()
    precondition(e.p.bars==10 && e.scene.project.length==40 && e.p.tracks==original.tracks)
    e.restore();precondition(e.p==original)
    e.restore(true);precondition(e.p.bars==10)
    e.changeLength(1);precondition(e.p==original)
    e.saved=e.p;e.replace(.beat())
    try capture("Bar26")
    let add=e.zones.last{$0.help.contains("Add a bar here")}!
    add.action(add.rect.origin,true)
    precondition(e.p.bars==2 && e.pos==0)
    e.restore();e.fitSong()
    e.panBy(0.55*e.timelineWidth,piano:true)
    let g=e.keyArea
    let at=P(x:g.minX+(4.52-e.rollStart)*e.rollScale,y:g.midY)
    precondition(g.contains(at) && !e.dirty)
    try capture("Beyond26")
    let draw=e.zones.last{$0.help.contains("⌘-click to add ·")}!
    e.origin=at
    e.commandHeld=true;draw.action(at,true);e.commandHeld=false
    precondition(e.p.bars==2 && e.p.tracks[0].midi!.notes.last?.start==4.5)
    draw.action(P(x:at.x+4*e.rollScale,y:at.y),false)
    precondition(e.p.bars==3 && e.p.tracks[0].midi!.notes.last?.end==8.75)
    let expanded=try JSONDecoder().decode(Project.self,from:JSONEncoder().encode(e.p))
    try expanded.validate()
    precondition(expanded==e.p && expanded.bars==3)
    e.noteDrag=nil;e.restore()
    precondition(e.p.bars==1 && !e.dirty)
    e.fitSong()
    try capture("Fitted26")
    let endZone=e.zones.last{$0.help.hasPrefix("Drag End")}!
    e.origin=P(x:endZone.rect.midX,y:endZone.rect.midY)
    e.pointer=P(x:e.width-3,y:e.origin.y);e.drag=endZone;e.dragStart=e.now-1
    endZone.action(e.origin,true);endZone.action(e.pointer,false)
    for _ in 0..<60 {e.glide(1.0/60)}
    precondition(e.viewStart>0 && (e.endPreview ?? 0)>1 && !e.dirty)
    e.finishEndDrag();e.drag=nil;e.pointer = .zero
    precondition(e.p.bars>1 && e.viewStart==0)
    e.restore();precondition(!e.dirty)
    e.edit{$0.looping=false}
    e.seek(3.80);e.arm();e.tick()
    precondition(e.p.bars==2 && e.playing)
    e.stop();e.restore();e.restore()
    precondition(e.p.bars==1 && e.p.looping)
    e.changeLength(32);e.fitSong()
    let focus=g.midX
    e.zoomTimeline(5,anchor:focus,piano:true)
    let beat=e.rollStart+(focus-g.minX)/e.rollScale
    e.scrollGrid(P(x:focus,y:g.midY),-5,0,[.option])
    precondition(abs(e.rollStart+(focus-g.minX)/e.rollScale-beat)<0.0001)
    let key=e.keyOffset+e.pitchExtent/2
    e.scrollGrid(P(x:focus,y:g.midY),0,0.7,[.command])
    precondition(abs(e.keyOffset+e.pitchExtent/2-key)<0.0001)
    let offset=e.keyOffset,start=e.rollStart
    e.scrollGrid(P(x:focus,y:g.midY),-6,1,[])
    precondition(e.rollStart>start && e.keyOffset>offset && e.keyOffset<offset+1)
    for _ in 0..<18 {e.addPart()}
    e.positionTracks(0)
    let pt=P(x:600,y:e.laneStart+8)
    e.scrollGrid(pt,0,-4,[])
    precondition(e.trackTop==0 && e.trackFraction>0 && e.trackFraction<1)
    e.wheelDelta=P(x:0,y:-34);e.wheelAnchor=pt
    for _ in 0..<14 {e.glide(1.0/60)}
    precondition(e.wheelDelta == .zero && e.trackTop>0)
    try capture("Scroll26")
    precondition(e.rowAt(pt)==Int(Double(e.trackTop)+e.trackFraction+8/e.arrangementRow))
    e.saved=e.p;e.replace(.beat())
    e.changeLength(512);e.panBy(8000);try capture("Limit26")
    precondition(e.p.bars==512 && e.viewStart==0)
    e.saved=e.p;e.replace(try Project.song())
    e.changeLength(200);e.extendThrough(900)
    precondition(e.p.score && e.p.bars==159 && !e.dirty)
    print("Continuous scroll, wheel glide, anchored zoom, end drag, append, automatic extension, undo, trim protection and Rush lock passed")
}

func verifyRegions(_ e:Editor,_ capture:(String)throws->Void)throws {
    var p=Project.beat();p.bars=8
    let chord=[Pitch(pitch:60,start:0,duration:1,velocity:0.6),Pitch(pitch:65,start:0,duration:0.8,velocity:0.7),
               Pitch(pitch:69,start:1.5,duration:1.5,velocity:0.85)]
    p.tracks.append(Track(name:"Glass",color:4,instrument:2,midi:Part(notes:chord,sound:2)))
    p.tracks.append(Track(name:"Echo",color:3,instrument:1,midi:Part()))
    e.replace(p);e.until=0
    let original=e.p
    func point(_ r:Int,_ beat:Double)->P{
        let index=e.strips.firstIndex{$0.track==r}!
        return P(x:e.timelineX+(beat-e.viewStart)*e.beatScale,y:e.laneStart+(Double(index-e.trackTop)+0.5-e.trackFraction)*e.arrangementRow)
    }
    func drag(_ a:P,_ b:P,_ copy:Bool=false,_ loop:Bool=false)throws{
        func event(_ kind:NSEvent.EventType,_ at:P)->NSEvent{
            NSEvent.mouseEvent(with:kind,location:e.convert(at,to:nil),modifierFlags:copy ? [.option]:[],timestamp:e.now,windowNumber:e.window!.windowNumber,context:nil,eventNumber:1,clickCount:1,pressure:1)!
        }
        e.mouseDown(with:event(.leftMouseDown,a))
        precondition(e.regionDrag?.loop==loop)
        e.mouseDragged(with:event(.leftMouseDragged,b))
        precondition(e.regionDrag?.moved==true && e.regionDrag?.valid==true)
        e.mouseUp(with:event(.leftMouseUp,b))
        precondition(e.regionDrag==nil && e.docked)
        try e.p.validate()
    }
    func loop(_ r:Int,_ from:Double,_ to:Double)throws {
        let pt=point(r,from)
        let a=P(x:pt.x-6,y:pt.y-e.arrangementRow/2+5)
        try drag(a,P(x:a.x+(to-from)*e.beatScale,y:a.y),false,true)
    }
    try capture("RegionsBase")
    try drag(point(3,1),point(3,5))
    precondition(e.p.tracks[3].midi!.notes.map(\.start)==[4,4,5.5])
    e.restore();precondition(e.p==original);e.restore(true)
    try capture("RegionsMoved")
    try drag(point(3,5),point(3,13),true)
    let notes=e.p.tracks[3].midi!.notes
    precondition(notes.count==6 && Set(notes.map(\.id)).count==6 && notes.last!.start==13.5)
    try capture("RegionsCopied")
    try drag(point(3,13),point(4,13))
    precondition(e.p.tracks[4].midi!.notes.count==3 && e.p.tracks[3].midi!.notes.count==3)
    try capture("RegionsAcross")
    try loop(3,8,18)
    precondition(e.activeRegion?.length==14 && e.p.tracks[3].midi!.notes.count==3)
    let sounding=e.scene.project.tracks[3].midi!.notes
    precondition(sounding.count==12 && sounding.last!.start==17.5)
    e.until=0
    try capture("RegionsLoop")
    let grid=e.keyArea
    let keyY=grid.maxY-(60-e.keyOffset+0.5)*grid.height/e.pitchExtent
    let hit=P(x:grid.minX+8.25*e.beatScale,y:keyY)
    e.origin=hit;e.option=false
    let canvas=e.zones.last{$0.help.contains("⌘-click to add ·")}!
    canvas.action(hit,true)
    canvas.action(P(x:hit.x,y:hit.y-grid.height/e.pitchExtent),false)
    e.noteDrag=nil
    precondition(e.scene.project.tracks[3].midi!.notes.filter{$0.pitch==61}.count==4)
    precondition(e.p.tracks[4].midi!.notes.first!.pitch==60)
    let file=URL(fileURLWithPath:"build/Regions.cabin")
    e.file=file;precondition(e.save())
    let saved=e.p
    e.replace(.beat());e.load(file)
    precondition(e.p==saved && e.scene.project.tracks[3].midi!.notes.count==12)
    let midi=URL(fileURLWithPath:"build/Regions.mid")
    try e.p.writeMIDI(midi)
    let parsed=try readMIDI(midi)
    precondition(parsed.tracks.contains{$0.midi!.notes.count==12})
    try capture("RegionsRestored")
    try loop(3,18,12)
    precondition(e.scene.project.tracks[3].midi!.notes.count==6)
    e.separateRepeats(3,e.activeRegion!)
    precondition(e.regionRows[3].count==2 && e.p.tracks[3].midi!.notes.count==6)
    e.splitRegion(3,e.regionRows[3][0],6)
    precondition(e.regionRows[3].count==3)
    e.deleteNotes();precondition(e.regionRows[3].count==2)
    e.restore();precondition(e.regionRows[3].count==3)
    e.saved=e.p;e.replace(.beat())
    try capture("RegionsBeat")
    try loop(0,4,8)
    precondition(e.p.bars==2 && e.scene.notes.filter{$0.row==0}.count==6)
    try Movie().write(e.scene,nil,to:URL(fileURLWithPath:"build/Regions.mp4"),size:360,fps:30){_ in}
    e.restore();precondition(e.p.bars==1 && e.scene.notes.filter{$0.row==0}.count==3)
    print("Region move, Option-copy, track transfer, live linked repeats, editing a replica, shorten, split, undo, save, MIDI and MP4 passed")
    e.replace(.seismic())
    e.seek(0.43)
    try capture("SeismicRegions")
    try loop(4,8,12)
    e.until=0;e.pointer=P(x:-1,y:-1)
    try capture("Regions27")
}

func verifyPanes(_ e:Editor,_ capture:(String)throws->Void)throws {
    e.saved=e.p;e.replace(.seismic());e.until=0
    e.seek(0.43)
    try capture("Studio28")
    let original=e.p,g=e.keyArea
    let t=P(x:g.midX,y:e.laneStart+e.arrangementHeight/2)
    let pt=P(x:g.midX,y:g.midY)
    let height=e.arrangementRow,extent=e.pitchExtent
    precondition(abs(g.maxX-e.pianoEndX-g.width*0.2)<0.001 && e.endX==e.pianoEndX)
    let center=(t.x-e.timelineX)/e.beatScale
    e.scrollGrid(t,-93,48,[.option])
    precondition(e.span<e.p.length && e.arrangementRow>height && e.rollSpan==e.p.length && e.pitchExtent==extent)
    precondition(abs(e.viewStart+(t.x-e.timelineX)/e.beatScale-center)<0.0001)
    let x=e.viewStart,y=Double(e.trackTop)+e.trackFraction
    e.scrollGrid(pt,-116,36,[.option])
    precondition(e.pitchExtent<extent && e.rollSpan<e.span && e.viewStart==x && e.rollStart != x)
    precondition(abs(e.rollStart+(pt.x-g.minX)/e.rollScale-center)<0.0001)
    e.scrollGrid(pt,-37,3,[])
    precondition(e.viewStart==x && Double(e.trackTop)+e.trackFraction==y)
    let roll=e.rollStart
    e.scrollGrid(t,51,-15,[])
    precondition(e.viewStart<x && e.rollStart==roll && e.p==original)
    try capture("Independent28")
    e.fitSong()
    precondition(e.rollStart==roll && e.viewStart==0 && e.span==e.p.length && e.manualRow==nil)
    e.fitPart()
    e.rollLength=0;e.rollStart=0
    try capture("Grid28")
    let handle=e.zones.last{$0.help.hasPrefix("Drag piano end")}!
    let a=P(x:handle.rect.midX,y:handle.rect.midY)
    e.clicks=1;handle.action(a,true)
    handle.action(P(x:a.x+4*e.rollScale,y:a.y),false)
    precondition(e.endPreview==original.bars+1 && e.p==original)
    e.finishEndDrag()
    precondition(e.p.bars==original.bars+1)
    e.restore();precondition(e.p==original)
    e.until=0
    try capture("Margin28")
    let empty=e.zones.last{$0.help.hasPrefix("Double-click a MIDI lane here")}!
    let at=P(x:e.endX+e.beatScale*2,y:e.laneStart+e.arrangementRow*1.5)
    e.clicks=2;empty.action(at,true);e.clicks=1
    precondition(e.p.bars==original.bars+1 && e.activeRegion?.start==original.length)
    e.restore();precondition(e.p==original)
    e.dismissByScroll(-18);precondition(e.docked)
    e.dismissByScroll(-32);precondition(!e.docked)
    e.toggleDock();precondition(e.docked && e.p==original)
    e.saved=e.p;e.replace(.glassGarden());e.expandTracks();e.until=0
    try capture("Piano28")
    let surface=e.zones.last{$0.help.hasPrefix("Pan the piano roll")}!
    surface.action(P(x:surface.rect.maxX-10,y:surface.rect.midY),true)
    precondition(e.rollStart>0 && e.viewStart==0)
    let rollStart=e.rollStart
    let tracks=e.zones.last{$0.help.hasPrefix("Pan the arrangement")}!
    tracks.action(P(x:tracks.rect.maxX-12,y:tracks.rect.midY),true)
    precondition(e.viewStart>0 && e.rollStart==rollStart)
    let song=e.p
    e.fitSong();e.fitPart()
    e.window?.setContentSize(NSSize(width:1024,height:704))
    e.maximized=false
    try capture("Compact28")
    precondition(e.p==song && e.docked)
    e.window?.setContentSize(NSSize(width:1440,height:950))
    print("Independent 2D pointer zoom, separate scrolling, end markers, writable margins, dismissal and reopen passed")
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

func verifyMarquee(_ e:Editor,_ capture:(String)throws->Void)throws {
    var p=Project.glassGarden();p.bars=14
    e.saved=e.p;e.replace(p);e.expandTracks();e.until=0
    let original=e.p
    precondition(e.selectTool)
    func track(_ lane:Int,_ beat:Double)->P{
        let index=e.strips.firstIndex{$0.track==lane}!
        return P(x:e.timelineX+(beat-e.viewStart)*e.beatScale,y:e.laneStart+(Double(index)+0.5-e.stripOffset)*e.arrangementRow)
    }
    func mouse(_ kind:NSEvent.EventType,_ pt:P,_ flags:NSEvent.ModifierFlags=[]){
        let event=NSEvent.mouseEvent(with:kind,location:e.convert(pt,to:nil),modifierFlags:flags,timestamp:e.now,windowNumber:e.window!.windowNumber,context:nil,eventNumber:1,clickCount:1,pressure:1)!
        switch kind {
        case .leftMouseDown:e.mouseDown(with:event)
        case .leftMouseDragged:e.mouseDragged(with:event)
        default:e.mouseUp(with:event)
        }
    }
    func drag(_ a:P,_ b:P,_ flags:NSEvent.ModifierFlags=[]){
        mouse(.leftMouseDown,a,flags);mouse(.leftMouseDragged,b,flags);mouse(.leftMouseUp,b,flags)
    }
    func click(_ a:P,_ flags:NSEvent.ModifierFlags=[]){
        mouse(.leftMouseDown,a,flags);mouse(.leftMouseUp,a,flags)
    }
    try capture("MultiStart")
    mouse(.leftMouseDown,track(2,20));mouse(.leftMouseDragged,track(0,2))
    precondition(e.regionKeys.count==3 && e.trackBox?.moved==true && !e.dirty)
    mouse(.leftMouseUp,track(0,2))
    try capture("MultiPicked")
    drag(track(0,1),track(0,21),.option)
    let copied=e.p
    try copied.validate()
    precondition(e.regionKeys.count==3 && e.regionKeys.allSatisfy{$0.clip.start==20})
    for r in 0..<3 {
        let notes=copied.tracks[r].midi!.notes
        precondition(notes.count==2*original.tracks[r].midi!.notes.count && Set(notes.map(\.id)).count==notes.count)
    }
    e.until=0
    try capture("MultiCopy")
    drag(track(0,21),track(0,37))
    let moved=e.p
    try moved.validate()
    precondition(e.regionKeys.count==3 && e.regionKeys.allSatisfy{$0.clip.start==36})
    e.deleteNotes()
    for r in 0..<3 {precondition(e.p.tracks[r].midi!.notes==original.tracks[r].midi!.notes)}
    e.restore();precondition(e.p==moved)
    e.restore();precondition(e.p==copied)
    e.until=0
    precondition(e.regionKeys.count==3 && e.regionKeys.allSatisfy{$0.clip.start==20})
    click(track(0,45))
    try capture("MultiBack")
    click(track(0,1),.shift);precondition(e.regionKeys.count==1)
    click(track(0,1),.shift);precondition(e.regionKeys.isEmpty)
    drag(track(0,1),track(2,14),.shift)
    precondition(e.regionKeys.count==3 && e.p==copied)
    mouse(.leftMouseDown,track(3,38));mouse(.leftMouseDragged,track(0,23))
    precondition(e.regionKeys.count==3 && e.regionKeys.allSatisfy{$0.clip.start==20})
    try capture("Marquee")
    mouse(.leftMouseUp,track(0,23))
    drag(track(0,21),track(1,21))
    precondition(e.regionKeys.map{$0.lane}.sorted()==[1,2,3] && e.regionAt(0,21)==nil)
    try e.p.validate()
    e.restore();precondition(e.p==copied)
    try capture("MultiAcross")
    click(track(3,42),.command)
    precondition(e.activeRegion?.start==40 && e.selected==3)
    e.restore();precondition(e.p==copied)
    e.saved=e.p;e.replace(.glassGarden());e.openDock(3);e.expandTracks();e.until=0
    try capture("NoteStart")
    let baseline=e.p,grid=e.keyArea
    func note(_ t:Double,_ pitch:Int)->P {
        P(x:grid.minX+(t-e.rollStart)*e.rollScale,y:grid.maxY-(Double(pitch)+0.5-e.keyOffset)*grid.height/e.pitchExtent)
    }
    let a=note(7.92,72),b=note(0.02,58)
    precondition(grid.contains(a) && grid.contains(b))
    click(a);precondition(e.p==baseline && e.selection.isEmpty)
    mouse(.leftMouseDown,a);mouse(.leftMouseDragged,b)
    let chosen=Set(baseline.tracks[3].midi!.notes.filter{$0.start<8 && $0.pitch>=58}.map(\.id))
    precondition(e.selection==chosen && !chosen.isEmpty && e.p==baseline)
    try capture("NoteBox")
    mouse(.leftMouseUp,b)
    e.deleteNotes();precondition(e.p.tracks[3].midi!.notes.count==32-chosen.count)
    e.restore();precondition(e.p==baseline)
    try capture("NoteRestored")
    click(a,.command)
    precondition(e.p.tracks[3].midi!.notes.contains{$0.start==7.75 && $0.pitch==72 && $0.duration==0.25})
    e.restore();precondition(e.p==baseline)
    try capture("Pencil")
    drag(a,note(8.85,72),.command)
    precondition(e.p.tracks[3].midi!.notes.contains{$0.start==7.75 && $0.duration==1.25})
    e.restore();precondition(e.p==baseline)
    e.rollLength=4;e.rollStart=0
    try capture("BoxEdge")
    let edge=P(x:grid.maxX+20,y:grid.maxY+20)
    mouse(.leftMouseDown,note(0.5,72));mouse(.leftMouseDragged,edge)
    let previous=e.selection,low=e.keyOffset
    e.dragStart=e.now-1
    for _ in 0..<15 {e.glide(0.05)}
    precondition(e.rollStart>0 && e.viewStart==0 && e.keyOffset<low && !previous.isEmpty)
    precondition(e.selection.isStrictSuperset(of:previous) && e.p==baseline)
    mouse(.leftMouseUp,edge)
    print("Native mouse tests passed for multi-lane marquee, Shift, group copy/move/delete, undo, note selection and Command pencil")

    var song=Project.beat()
    song.bars=6
    let chord=[Pitch(pitch:60,start:0.5,duration:0.75,velocity:0.85),
               Pitch(pitch:64,start:0.5,duration:1,velocity:0.65),
               Pitch(pitch:67,start:2.5,duration:0.5,velocity:1)]
    song.tracks.append(Track(name:"Cascade",color:4,instrument:2,midi:Part(notes:chord)))
    e.saved=e.p;e.replace(song);e.expandTracks();e.openDock(3);e.rollLength=12;e.until=0
    let base=e.p
    func key(_ t:Double,_ pitch:Int)->P {
        P(x:e.keyArea.minX+(t-e.rollStart)*e.rollScale,
          y:e.keyArea.maxY-(Double(pitch)+0.5-e.keyOffset)*e.keyArea.height/e.pitchExtent)
    }
    func strip(_ t:Double)->P {
        P(x:key(t,60).x,y:e.keyArea.minY-e.stripHeight/2)
    }
    func deleteKey(){
        e.keyDown(with:NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:[],timestamp:0,windowNumber:e.window!.windowNumber,context:nil,characters:"\u{7f}",charactersIgnoringModifiers:"\u{7f}",isARepeat:false,keyCode:51)!)
    }
    try capture("TrimStart")
    var corner=track(3,4)
    corner.x-=6;corner.y+=e.arrangementRow*0.25
    drag(corner,P(x:corner.x+2*e.beatScale,y:corner.y))
    precondition(e.activeRegion?.cycle==6 && e.activeRegion?.length==6 && e.scene.project.tracks[3].midi!.notes==chord)
    try capture("TrimAbove")
    var handle=strip(6);handle.x-=6
    drag(handle,P(x:handle.x+2*e.rollScale,y:handle.y))
    precondition(e.activeRegion?.cycle==8 && e.activeRegion?.length==8 && e.p.tracks[3].midi!.notes==chord)
    try capture("TrimBelow")
    let enlarged=e.p
    drag(key(8,63),key(9,63))
    precondition(e.activeRegion?.length==9 && e.p.tracks[3].midi!.notes==chord)
    e.restore();precondition(e.p==enlarged && e.activeRegion?.length==8)
    try capture("TrimRestored")
    drag(key(0.1,65),key(1.65,59))
    let pair=Set(chord.prefix(2).map(\.id))
    precondition(e.activeRegion?.length==8 && e.selection==pair)
    click(key(0.65,60),.option)
    precondition(e.p==enlarged && e.selection==pair)
    mouse(.leftMouseDown,key(0.65,60),.option)
    mouse(.leftMouseDragged,key(2.65,61),.option)
    mouse(.leftMouseDragged,key(4.65,62),.option)
    mouse(.leftMouseUp,key(4.65,62),.option)
    let clones=e.selection,copy=e.p
    precondition(clones.count==2 && clones.isDisjoint(with:pair))
    precondition(copy.tracks[3].midi!.notes.count==5 && Array(copy.tracks[3].midi!.notes.prefix(3))==chord)
    precondition(copy.tracks[3].midi!.notes.suffix(2).map(\.pitch)==[62,66])
    precondition(copy.tracks[3].midi!.notes.suffix(2).allSatisfy{$0.start==4.5 && clones.contains($0.id)})
    e.until=0
    try capture("OptionNotes")
    drag(key(5.25,62),key(5.75,62))
    let stretched=e.p
    precondition(stretched.tracks[3].midi!.notes.suffix(2).map(\.duration)==[1.25,1.5])
    precondition(e.activeRegion?.length==8 && e.selection==clones)
    try capture("ResizeNotes")
    var end=strip(8);end.x-=2
    drag(end,P(x:end.x+e.rollScale,y:end.y))
    precondition(e.selection==clones && e.activeRegion?.length==9)
    e.restore();precondition(e.p==stretched && e.selection==clones)
    try capture("KeepNotes")
    drag(key(4.75,62),key(5.75,63))
    let edited=e.p
    precondition(edited.tracks[3].midi!.notes.suffix(2).allSatisfy{$0.start==5.5})
    precondition(e.selection==clones && e.activeRegion?.length==8)
    try edited.validate()
    let saved=try JSONDecoder().decode(Project.self,from:JSONEncoder().encode(edited))
    precondition(saved==edited)
    deleteKey();precondition(e.p==enlarged)
    deleteKey();precondition(e.p==enlarged && e.activeRegion?.length==8)
    e.restore();precondition(e.p==edited && e.selection==clones)
    e.restore();precondition(e.p==stretched && e.selection==clones)
    e.restore();precondition(e.p==copy && e.selection==clones)
    e.restore();precondition(e.p==enlarged && e.selection==pair)
    e.restore(true);precondition(e.p==copy && e.selection==clones)
    e.until=0
    try capture("ReSelect")
    drag(strip(1),strip(9),.option)
    precondition(e.activeRegion?.start==8 && e.p.tracks[3].midi!.notes.count==10)
    let duplicated=e.p
    try duplicated.validate()
    e.until=0
    try capture("PianoCopy")
    click(strip(1),.shift);precondition(e.regionKeys.count==2)
    click(strip(1),.shift);precondition(e.regionKeys.count==1)
    click(strip(9));deleteKey()
    precondition(e.p==copy)
    e.restore();precondition(e.p==duplicated && e.activeRegion?.start==8)
    e.saved=e.p;e.replace(base);e.expandTracks()
    try capture("TrimGroup")
    drag(track(2,6),track(0,1))
    var grip=track(1,4);grip.x-=5;grip.y+=e.arrangementRow*0.25
    drag(grip,P(x:grip.x+4*e.beatScale,y:grip.y))
    precondition(e.regionKeys.count==3 && e.regionKeys.allSatisfy{$0.clip.length==8 && !$0.clip.repeats})
    try e.p.validate()
    e.restore();precondition(e.p==base && e.regionKeys.count==3)
    print("Note copy, grouped resize, selected note move, upper and lower region trim, Piano copy, Delete, selection undo/redo and project round trip passed")
}

func helixUI(_ e:Editor,_ capture:(String)throws->Void)throws {
    e.saved=e.p;e.replace(.helixDemo());e.until=0
    let demo=e.p
    precondition(e.selected==3 && e.low==60 && e.pitchExtent==12 && e.scene.visualOnly)
    e.window?.setContentSize(NSSize(width:1440,height:950))
    e.seek(8.72)
    try capture("HelixStudio")
    precondition(e.zones.filter{$0.help.contains("to an effect")}.count==12)
    try e.strike("c"){precondition($0.pitch==62 && e.held.count==1 && e.liveParts().count==1)}
    // The piano key plays the same pad.
    let pad=e.zones.first{$0.help.hasPrefix("Play "+pitchName(62)+" ·")}!
    pad.action(P(x:pad.rect.maxX-20,y:pad.rect.midY),true)
    precondition(e.held.count==1 && e.held[0].event.pitch==62);e.release()
    e.seek(16.72)
    e.window?.setContentSize(NSSize(width:1024,height:704))
    try capture("HelixSmall")
    e.window?.setContentSize(NSSize(width:1440,height:950))
    e.setEffect(60,2);e.setEffect(90,12)
    precondition(e.p.tracks[3].effect(60)==2 && e.p.tracks[3].effect(72)==0 && e.p.tracks[3].effect(90)==12)
    let loaded=try JSONDecoder().decode(Project.self,from:JSONEncoder().encode(e.p))
    precondition(loaded==e.p && loaded.tracks[3].effect(60)==2)
    e.restore();e.restore();precondition(e.p==demo)
    e.saved=e.p;e.replace(.beat())
    let drums=e.scene.notes.count
    e.addHelix()
    precondition(e.scene.notes.count==drums && e.scene.synthNotes([]).isEmpty)
    e.arm()
    e.incoming(1,63,0.82);e.incoming(1,68,1.0)
    Thread.sleep(forTimeInterval:0.10)
    e.incoming(1,68,0);e.incoming(1,63,0);e.stop()
    precondition(e.p.tracks[3].midi!.notes.count==2 && e.scene.synthNotes([]).isEmpty)
    try e.p.validate()
    e.all=true;e.choose(helixID)
    precondition(e.scene.notes.isEmpty && e.scene.synthNotes([]).isEmpty)
    e.saved=e.p;e.replace(demo);e.seek(0)
    try capture("HelixStart")
    e.saved=e.p;e.replace(.latticeDemo())
    precondition(e.selected==3 && e.scene.visualOnly && e.p.tracks[3].effectNames[2]=="Globes")
    e.seek(0.73)
    try capture("LatticeStudio")
    e.seek(5.32)
    try capture("LatticeGlobes")
    e.window?.setContentSize(NSSize(width:1024,height:704))
    try capture("LatticeSmall")
    precondition(e.keyArea.height/e.pitchExtent>=9)
    e.window?.setContentSize(NSSize(width:1440,height:950))
    let unmapped=e.p
    e.setEffect(60,4)
    precondition(e.p.tracks[3].effect(60)==4)
    e.restore();precondition(e.p==unmapped)
    e.addHelix()
    precondition(e.scene.visualOnly && e.scene.project.tracks[4].instrument==helixID)
    try capture("FXLayer")
    let layer=e.scene.render(1.75,size:420).dataProvider!.data! as Data
    let single=Scene(unmapped).render(1.75,size:420).dataProvider!.data! as Data
    precondition(layer != single)
    e.restore();precondition(e.p==unmapped)
    print("Lattice demo, effect assignment, Helix compositing, undo and compact layout passed")
    print("Helix UI, pad routing, live chords, recording, per-key mapping, undo, saved mappings and silence passed")
}

func typingTests(_ e:Editor)throws {
    func event(_ code:UInt16,_ name:String,_ type:NSEvent.EventType = .keyDown,_ flags:NSEvent.ModifierFlags=[])->NSEvent {
        NSEvent.keyEvent(with:type,location:.zero,modifierFlags:flags,timestamp:e.now,windowNumber:e.window!.windowNumber,context:nil,characters:name,charactersIgnoringModifiers:name,isARepeat:false,keyCode:code)!
    }
    func toggle(){
        let ok=NSApp.mainMenu!.performKeyEquivalent(with:event(40,"k",.keyDown,.command))
        precondition(ok)
    }
    func key(_ code:UInt16,_ name:String){e.keyDown(with:event(code,name))}
    func up(_ code:UInt16,_ name:String){e.keyUp(with:event(code,name,.keyUp))}
    e.saved=e.p;e.replace(.latticeDemo())
    let original=e.p
    toggle()
    let view=e.typing!
    func shot(_ name:String)throws {
        let rep=view.bitmapImageRepForCachingDisplay(in:view.bounds)!
        view.cacheDisplay(in:view.bounds,to:rep)
        try png(rep.cgImage!,"build/"+name+".png")
    }
    precondition(view.base==60 && view.label(for:61)=="W")
    key(0,"a");key(1,"s");key(14,"e")
    precondition(e.held.map{$0.event.pitch}==[60,62,63])
    precondition(e.held.allSatisfy{$0.lane==e.p.tracks[3].midi!.id} && e.scene.synthNotes([]).isEmpty)
    try shot("MusicalTyping")
    key(48,"\t");up(0,"a");up(1,"s");up(14,"e")
    precondition(e.held.count==3 && e.docked)
    key(48,"\t");precondition(e.held.isEmpty && !view.sustain)
    key(7,"x");key(8,"c");key(13,"w")
    precondition(e.held.first?.event.pitch==73 && e.held.first?.event.velocity==88.0/127)
    toggle();precondition(e.typing==nil && e.held.isEmpty && e.p==original)
    key(7,"x");precondition(e.held.first?.event.pitch==61);up(7,"x")
    e.replace(.beat());toggle()
    precondition(view.base==36)
    key(0,"a");precondition(e.held.first?.event.pitch==36)
    e.selectLane(1);precondition(e.held.isEmpty)
    key(1,"s");precondition(e.held.first?.event.pitch==38 && e.held.first?.lane==e.p.tracks[1].midi?.id);up(1,"s")
    e.addPart()
    precondition(e.p.tracks[e.selected].patch>=0 && view.base==60)
    e.typingPanel!.setContentSize(NSSize(width:650,height:226))
    try shot("TypingSmall")
    func mouse(_ kind:NSEvent.EventType,_ offset:Int){
        let rect=view.keyRect(offset)
        let pt=P(x:rect.midX,y:rect.maxY-8)
        let m=NSEvent.mouseEvent(with:kind,location:view.convert(pt,to:nil),modifierFlags:[],timestamp:e.now,windowNumber:view.window!.windowNumber,context:nil,eventNumber:1,clickCount:1,pressure:1)!
        switch kind {case .leftMouseDown:view.mouseDown(with:m);case .leftMouseDragged:view.mouseDragged(with:m);default:view.mouseUp(with:m)}
    }
    mouse(.leftMouseDown,1);precondition(e.held.first?.event.pitch==61)
    mouse(.leftMouseDragged,4);precondition(e.held.count==1 && e.held.first?.event.pitch==64)
    mouse(.leftMouseUp,4);precondition(e.held.isEmpty)
    e.typingPanel!.setContentSize(NSSize(width:816,height:248))
    key(15,"r");key(0,"a");key(2,"d");key(5,"g")
    // The beat stands still until the sound device asks for samples, which
    // takes a moment while the Mac is busy.
    let began=positionOf(e.audio.mixer)
    for _ in 0..<100 where positionOf(e.audio.mixer)<began+0.2 {Thread.sleep(forTimeInterval:0.03)}
    up(0,"a");up(2,"d");up(5,"g");e.stop()
    let notes=e.p.tracks[3].midi!.notes
    precondition(notes.map{$0.pitch}.sorted()==[60,64,67] && notes.allSatisfy{$0.duration>0.04})
    try e.p.validate()
    let frequencies=e.scene.synthNotes([]).map{Double($0.frequency)}.sorted()
    precondition(frequencies.count==3 && abs(frequencies[0]-hertz(60))<0.01 && abs(frequencies[2]-hertz(67))<0.01)
    e.incoming(1,74,0.9);key(40,"k")
    e.typingPanel!.performClose(nil)
    precondition(e.typing==nil && e.held.count==1 && e.held[0].event.pitch==74)
    e.incoming(1,74,0);precondition(e.held.isEmpty)
    print("Musical Typing passed menu toggle, visual chords, sustain, octave, velocity, track changes, drums, mouse glissando, recording, close and independent MIDI release")
}

func dividerTests(_ e:Editor,_ capture:(String)throws->Void)throws {
    func mouse(_ kind:NSEvent.EventType,_ y:Double,_ x:Double=600,_ flags:NSEvent.ModifierFlags=[]){
        let event=NSEvent.mouseEvent(with:kind,location:e.convert(P(x:x,y:y),to:nil),modifierFlags:flags,timestamp:e.now,windowNumber:e.window!.windowNumber,context:nil,eventNumber:1,clickCount:1,pressure:1)!
        switch kind {
        case .leftMouseDown:e.mouseDown(with:event)
        case .leftMouseDragged:e.mouseDragged(with:event)
        default:e.mouseUp(with:event)
        }
    }
    func same(_ a:Double,_ b:Double,_ line:Int = #line) {
        precondition(abs(a-b)<0.00001,"Divider \(line): \(a) vs \(b)")
    }
    e.window?.setContentSize(NSSize(width:1440,height:950))
    e.saved=e.p;e.replace(.latticeDemo());e.seek(5.32);e.until=0
    let song=e.p
    let note=song.tracks[3].midi!.notes.first{$0.pitch==70}!
    let gridStart=e.dockHeight
    e.selection=[note.id];e.noteFocus=true
    e.rollLength=18;e.rollStart=1.75;e.viewLength=24;e.viewStart=0.25
    func check(_ top:Double,_ step:Double,_ lane:Double,_ offset:Double) {
        same(e.keyArea.height/e.pitchExtent,step);same(e.keyOffset+e.pitchExtent,top)
        same(e.arrangementRow,lane);same(e.stripOffset,offset)
        same(e.rollStart,1.75);same(e.viewStart,0.25)
        precondition(e.selection==[note.id] && e.p==song)
        let key=e.zones.first{$0.help.hasPrefix("Play "+pitchName(note.pitch)+" ·")}!.rect
        let y=e.keyArea.minY+(top-Double(note.pitch)-0.5)*step
        same(key.height,step-0.45);same(key.minY,y-step/2)
        let cell=e.zones.last{$0.help.contains("⌘-click to add ·")}!
        let right=e.timelineX+(note.end-e.rollStart)*e.rollScale-1.5
        let half=(step-0.85)/2
        for sign in [-1.0,1.0] {
            precondition(cell.resizeAt!(P(x:right,y:y+sign*(half-0.01))))
            precondition(!cell.resizeAt!(P(x:right,y:y+sign*(half+0.01))))
        }
    }
    for (i,factor) in [1.0,0.65,1.32].enumerated() {
        e.fitPitches();e.pitchZoom(factor)
        let top=72.17
        e.positionPitches(top-e.pitchExtent)
        if i==1 {e.zoomRows(1.8,e.laneStart);e.positionTracks(0.49)}
        let step=e.keyArea.height/e.pitchExtent,lane=e.arrangementRow,offset=e.stripOffset
        try capture("DividerStart\(i)")
        check(top,step,lane,offset)
        mouse(.leftMouseDown,e.dockY+2)
        same(e.dockHeight,gridStart)
        for h in [250.0,181,179,166,300,376,gridStart] {
            let edge=e.height-26-h
            mouse(.leftMouseDragged,edge+2)
            try capture("Divider\(i)-\(Int(h))")
            same(e.dockHeight,h);same(e.keyArea.minY,edge+78)
            check(top,step,lane,offset)
        }
        mouse(.leftMouseUp,e.dockY+2)
        let x=e.timelineX+(note.start+0.3-e.rollStart)*e.rollScale
        let y=e.keyArea.minY+(top-Double(note.pitch)-0.5)*step
        mouse(.leftMouseDown,y,x);precondition(e.noteDrag?.id==note.id)
        mouse(.leftMouseUp,y,x)
        print("Divider zoom",factor,"pitch step",step,"note height",step-0.85,"track height",lane)
    }
    // Keep the bottom pitch pinned in space when more room opens below MIDI 0.
    e.splitHeight=300;e.fixedPitches=nil;e.fitPitches();e.positionPitches(0);try capture("DividerLow")
    let top=e.pitchExtent,step=e.keyArea.height/top
    mouse(.leftMouseDown,e.dockY);mouse(.leftMouseDragged,e.height-26-376);mouse(.leftMouseUp,e.dockY)
    try capture("DividerZero")
    same(e.keyOffset+e.pitchExtent,top);same(e.keyArea.height/e.pitchExtent,step)
    precondition(e.keyOffset<0 && e.low==0)
    let blank=e.keyArea.maxY-10
    mouse(.leftMouseDown,blank,580,[.command]);mouse(.leftMouseUp,blank,580)
    precondition(e.noteDrag==nil && e.p==song)
    e.positionPitches(128)
    mouse(.leftMouseDown,e.dockY);mouse(.leftMouseDragged,e.height-26-220);mouse(.leftMouseUp,e.dockY)
    try capture("Divider127")
    same(e.keyOffset+e.pitchExtent,128);same(e.keyArea.height/e.pitchExtent,step)
    precondition(e.zones.contains{$0.help.hasPrefix("Play "+pitchName(127)+" ·")})
    mouse(.leftMouseDown,e.dockY);mouse(.leftMouseDragged,e.height-35);mouse(.leftMouseUp,e.height-35)
    precondition(!e.docked);e.toggleDock()
    try capture("DividerReopened")
    same(e.keyOffset+e.pitchExtent,128);same(e.keyArea.height/e.pitchExtent,step)
    precondition(e.selection==[note.id])
    e.fitPart();same(e.pitchExtent,12);same(e.keyOffset,60)
    e.splitHeight=nil;e.fitPitches();try capture("DividerStageStart")
    let dy=e.keyArea.height/e.pitchExtent,row=e.arrangementRow
    mouse(.leftMouseDown,e.bottom)
    for y in [500.0,305,380] {
        mouse(.leftMouseDragged,y);same(e.bottom,y)
        same(e.keyOffset+e.pitchExtent,72);same(e.keyArea.height/e.pitchExtent,dy);same(e.arrangementRow,row)
    }
    mouse(.leftMouseUp,e.bottom)
    precondition(e.p==song)
    // All the way up hides the stage and floats it. Down again brings it back.
    func floats()->Bool {e.floater?.isVisible==true && e.previewWindow===e.floater}
    mouse(.leftMouseDown,380);mouse(.leftMouseDragged,240);same(e.bottom,296);precondition(!e.tracksOnly && !floats())
    mouse(.leftMouseDragged,120);precondition(e.tracksOnly && floats());same(e.bottom,e.top);same(e.arrangementRow,row)
    try capture("DividerHidden")
    mouse(.leftMouseDragged,320);precondition(!e.tracksOnly && !floats());same(e.bottom,320)
    mouse(.leftMouseDragged,70);mouse(.leftMouseUp,70);precondition(e.tracksOnly && floats())
    e.display.pending=true;e.requestPreview()
    let glass=e.floater!.contentView!.layer!,limit=e.now+20
    while glass.sublayers?.first?.contents==nil && e.now<limit {RunLoop.main.run(until:Date(timeIntervalSinceNow:0.05))}
    let shown=glass.sublayers!.first!.contents as! CGImage
    try NSBitmapImageRep(cgImage:shown).representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:"build/DividerFloating.png"))
    let small=e.floater!.frame;precondition(small.width<500 && e.floater!.contentView is StageView)
    e.perform=true;e.coverStage();precondition(!floats());e.perform=false;e.coverStage();precondition(floats())
    e.togglePreview();precondition(!floats());e.togglePreview();precondition(floats())
    mouse(.leftMouseDown,e.top);mouse(.leftMouseUp,e.top);precondition(e.tracksOnly && floats())
    mouse(.leftMouseDown,e.top);mouse(.leftMouseDragged,400);mouse(.leftMouseUp,400);precondition(!e.tracksOnly && !floats());same(e.bottom,400)
    try capture("DividerBack")
    mouse(.leftMouseDown,400);mouse(.leftMouseDragged,70);mouse(.leftMouseUp,70);precondition(floats() && e.floater!.frame==small)
    e.expandTracks();precondition(!e.tracksOnly && !floats());same(e.bottom,400)
    e.expandTracks();precondition(e.tracksOnly && e.previewWindow?.isVisible != true);e.expandTracks()
    precondition(e.p==song)
    print("Divider tests passed bidirectional drags, lane and key heights, note hits, both MIDI limits, selection, hide, reopen, fit and stage divider")
}

// Clicking or moving a written note while stopped must play it on the stage.
func noteHitTests(_ e:Editor,_ capture:(String)throws->Void)throws {
    func mouse(_ type:NSEvent.EventType,_ at:P,_ mods:NSEvent.ModifierFlags=[]){
        let event=NSEvent.mouseEvent(with:type,location:e.convert(at,to:nil),modifierFlags:mods,timestamp:e.now,windowNumber:e.window!.windowNumber,context:nil,eventNumber:0,clickCount:1,pressure:1)!
        switch type {
        case .leftMouseDown:e.mouseDown(with:event)
        case .leftMouseDragged:e.mouseDragged(with:event)
        default:e.mouseUp(with:event)
        }
    }
    func refresh(){e.displayIfNeeded();let rep=e.bitmapImageRepForCachingDisplay(in:e.bounds)!;e.cacheDisplay(in:e.bounds,to:rep)}
    func stage()->[UInt8] {
        var s=e.scene;s.audition=true;s.placed=e.placements
        return Array(s.render(e.pos,size:240,live:e.live.map{(e.now-$0)*e.p.tempo/60},midi:e.liveParts(),pads:e.flashes()).dataProvider!.data! as Data)
    }
    func change(_ a:[UInt8],_ b:[UInt8])->Double {Double(zip(a,b).reduce(0){$0+abs(Int($1.0)-Int($1.1))})/Double(a.count)}
    func spot(_ n:Pitch)->P {
        P(x:e.timelineX+(n.start+min(0.05,n.duration*0.3)-e.rollStart)*e.rollScale,y:e.keyArea.maxY-(Double(n.pitch)+0.5-e.keyOffset)*e.pitchStep)
    }
    e.window?.setContentSize(NSSize(width:1440,height:950))
    e.saved=e.p
    for lane in [0,3] {
        for i in instruments.indices {
            var p=Project(name:"Hits").forEditing();p.bars=2;p.looping=false
            let written=Pitch(pitch:lane==0 ? 36:62,start:4,duration:0.5,velocity:1)
            if lane==0 {p.tracks[0].midi?.notes=[written]}
            else{p.tracks.append(Track(name:"Keys",color:1,midi:Part(notes:[written])))}
            p.tracks[lane].instrument=i
            e.saved=e.p;e.replace(p);e.openDock(lane);e.seek(1);e.until=0;refresh()
            let before=e.p,quiet=stage(),at=spot(e.p.tracks[lane].midi!.notes[0])
            mouse(.leftMouseDown,at)
            guard e.noteDrag != nil else{throw Problem("Missed the \(instruments[i]) note at \(at) on lane \(lane)")}
            Thread.sleep(forTimeInterval:0.08)
            let click=change(quiet,stage())
            mouse(.leftMouseUp,at)
            guard e.p==before else{throw Problem("Clicking edited the \(instruments[i]) note on lane \(lane)")}
            print(String(format:"%-16@ %@ click %.2f",instruments[i] as NSString,lane==0 ? "drum lane":"MIDI lane",click))
            guard click>0.02 else{throw Problem("\(instruments[i]) did not show a clicked note on lane \(lane)")}
            // Expired previews must leave the stage exactly as it was.
            e.tails=[];e.live=[-10,-10,-10];e.helixLiveStart=nil
            guard e.liveParts().isEmpty,e.flashes().isEmpty,e.placements.isEmpty,e.pos==1 else{throw Problem("\(instruments[i]) kept a finished preview on lane \(lane)")}
            // Helix can round one byte by one level between identical frames.
            // The faintest hit here changes the picture 600 times this limit.
            let after=change(quiet,stage())
            guard after<0.001 else{throw Problem("\(instruments[i]) left the stage changed by \(after) on lane \(lane)")}
        }
    }

    e.saved=e.p;e.replace(.rosetteDemo());e.seek(9.4);refresh()
    let demo=e.p,kick=demo.tracks[3].midi!.notes.first{$0.pitch==36 && $0.start==5.5} ?? demo.tracks[3].midi!.notes.first{$0.pitch==36}!
    let at=spot(kick)
    mouse(.leftMouseDown,at)
    precondition(e.tails.count==1 && e.tails[0].source==kick.id && e.placements[e.tails[0].event.id]==kick.start)
    Thread.sleep(forTimeInterval:0.12);try capture("NoteHit");e.redraw();refresh()
    // One hit per step crossed. Never a pile of them.
    var seen=e.tails[0].event.id
    for k in 1...3 {
        mouse(.leftMouseDragged,P(x:at.x+Double(k)*0.25*e.rollScale,y:at.y))
        precondition(e.tails.count==1 && e.tails[0].event.id != seen && abs(e.tails[0].beat-kick.start-Double(k)*0.25)<1e-9)
        seen=e.tails[0].event.id
        mouse(.leftMouseDragged,P(x:at.x+Double(k)*0.25*e.rollScale+1,y:at.y))
        precondition(e.tails[0].event.id==seen,"holding still must not strike again")
    }
    mouse(.leftMouseDragged,P(x:at.x+0.75*e.rollScale,y:at.y-2*e.pitchStep))
    precondition(e.tails.count==1 && e.tails[0].event.pitch==kick.pitch+2)
    mouse(.leftMouseUp,at)
    e.restore();precondition(e.p==demo)
    // Option-drag strikes the copy.
    e.seek(9.4);refresh()
    mouse(.leftMouseDown,at,[.option]);mouse(.leftMouseDragged,P(x:at.x+0.5*e.rollScale,y:at.y),[.option])
    precondition(e.p.tracks[3].midi!.notes.count==demo.tracks[3].midi!.notes.count+1 && e.tails.last?.beat==kick.start+0.5)
    mouse(.leftMouseUp,at);e.restore();precondition(e.p==demo)
    // Resizing strikes once for the press, not again for every length.
    e.seek(9.4);refresh()
    let edge=P(x:e.timelineX+(kick.end-e.rollStart)*e.rollScale-1,y:at.y)
    mouse(.leftMouseDown,edge);precondition(e.resizeNote && e.tails.count==1)
    let struck=e.tails[0].event.id
    mouse(.leftMouseDragged,P(x:edge.x+0.5*e.rollScale,y:edge.y))
    precondition(e.p.tracks[3].midi!.notes.first{$0.id==kick.id}!.duration>kick.duration)
    precondition(e.tails.count==1 && e.tails[0].event.id==struck)
    mouse(.leftMouseUp,edge);e.restore();precondition(e.p==demo)
    // Quiet when it should be: a muted lane, and during playback.
    e.seek(9.4);e.edit{$0.tracks[3].mute=true};refresh()
    mouse(.leftMouseDown,at);mouse(.leftMouseUp,at);precondition(e.tails.isEmpty)
    e.restore();e.playing=true
    e.show(kick);precondition(e.tails.isEmpty);e.playing=false
    e.saved=e.p
    // A step painted on a drum lane goes through the same strike.
    var steps=Project(name:"Steps").forEditing();steps.tracks[0].instrument=rosetteID
    e.replace(steps);e.arranging=false;e.seek(1);refresh()
    guard let cells=e.zones.first(where:{$0.help.hasPrefix("Click or drag to paint steps")})?.rect else{throw Problem("no step grid")}
    let cell=P(x:cells.minX+6,y:cells.midY)
    mouse(.leftMouseDown,cell);mouse(.leftMouseUp,cell)
    precondition(e.p.tracks[0].midi!.notes.count==1 && e.tails.count==1)
    e.saved=e.p
    print("Note clicks, moves, transposes and copies play on the stage for every instrument")
}

// The snap grid must reach the controls, the shortcuts and every edit.
func gridTests(_ e:Editor,_ capture:(String)throws->Void)throws {
    func mouse(_ type:NSEvent.EventType,_ at:P,_ mods:NSEvent.ModifierFlags=[]){
        let event=NSEvent.mouseEvent(with:type,location:e.convert(at,to:nil),modifierFlags:mods,timestamp:e.now,windowNumber:e.window!.windowNumber,context:nil,eventNumber:0,clickCount:1,pressure:1)!
        switch type {
        case .leftMouseDown:e.mouseDown(with:event)
        case .leftMouseDragged:e.mouseDragged(with:event)
        default:e.mouseUp(with:event)
        }
    }
    func refresh(){let rep=e.bitmapImageRepForCachingDisplay(in:e.bounds)!;e.cacheDisplay(in:e.bounds,to:rep)}
    func drag(_ a:P,_ b:P,_ mods:NSEvent.ModifierFlags=[]){
        mouse(.leftMouseDown,a,mods);mouse(.leftMouseDragged,b,mods);mouse(.leftMouseUp,b,mods);refresh()
    }
    func press(_ help:String){
        let r=e.zones.last{$0.help.hasPrefix(help)}!.rect,pt=P(x:r.midX,y:r.midY)
        mouse(.leftMouseDown,pt);mouse(.leftMouseUp,pt);refresh()
    }
    func command(_ key:String){
        let event=NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:.command,timestamp:0,windowNumber:e.window!.windowNumber,context:nil,characters:key,charactersIgnoringModifiers:key,isARepeat:false,keyCode:0)!
        precondition(NSApp.mainMenu!.performKeyEquivalent(with:event));refresh()
    }
    func at(_ t:Double,_ pitch:Int=64)->P {
        P(x:e.keyArea.minX+(t-e.rollStart)*e.rollScale,y:e.keyArea.maxY-(Double(pitch)+0.5-e.keyOffset)*e.pitchStep)
    }
    for grid in NoteGrid.choices {
        // Lines stay on the grid at any zoom and never repeat a beat line.
        for scale in [2.0,9,20,41,83,170,700] {
            let lines=grid.lines(3.1,9,scale)
            precondition(lines.allSatisfy{grid.below($0+1e-9)==$0 && $0.rounded() != $0 && $0>=3.1 && $0<=12.1})
            precondition(zip(lines,lines.dropFirst()).allSatisfy{($1-$0)*scale>=5-1e-6})
        }
        for bar in 1...512 {precondition(grid.below(Double(bar*4))==Double(bar*4))}
    }
    var p=Project(name:"Grid").forEditing();p.bars=2
    p.tracks.append(Track(name:"Keys",color:1,instrument:2,midi:Part(notes:[])))
    e.window?.setContentSize(NSSize(width:1440,height:950))
    e.saved=e.p;e.replace(p);e.openDock(3);e.expandTracks();e.rollLength=8;e.rollStart=0;e.until=0;refresh()
    precondition(e.noteGrid==NoteGrid() && e.noteGrid.title=="1/16")
    press("Finer MIDI grid");precondition(e.noteGrid.title=="1/32")
    press("Coarser MIDI grid");press("Coarser MIDI grid");precondition(e.noteGrid.title=="1/8")
    command("1");precondition(e.noteGrid.title=="1/16")
    command("2");command("3");precondition(e.noteGrid.title=="1/8T")
    command("3");for _ in 0..<9 {command("2")};precondition(e.noteGrid.title=="1/4")
    for _ in 0..<9 {command("1")};precondition(e.noteGrid.title=="1/64")
    precondition(!e.dirty && e.history.isEmpty)
    press("MIDI grid · Notes snap")
    let items=e.activeMenu!.items.filter{!$0.isLine}
    precondition(items.count==10 && items.filter(\.on).map(\.title)==["1/64"])
    precondition(e.pick("1/8 Triplet") && e.activeMenu==nil && e.noteGrid.title=="1/8T")
    let empty=e.p
    for grid in NoteGrid.choices {
        e.setGrid(grid);refresh()
        // The last cell of bar one and of the song end exactly on the bar.
        for bar in [1,2] {
            let end=Double(bar*4),cell=at(end-grid.step/2)
            drag(cell,cell,.command)
            let n=e.p.tracks[3].midi!.notes.last!
            precondition(e.p.tracks[3].midi!.notes.count==1 && n.end==end && abs(n.duration-grid.step)<1e-9)
            precondition(e.p.bars==2 && e.regionRows[3].map(\.end)==[end],"\(grid.title) spilled into another bar")
            // Move back one step and return. The bar line must still be exact.
            let grab=at(n.start+n.duration*0.4)
            mouse(.leftMouseDown,grab)
            mouse(.leftMouseDragged,P(x:grab.x-grid.step*e.rollScale,y:grab.y))
            precondition(abs(e.p.tracks[3].midi!.notes[0].start-(n.start-grid.step))<1e-9)
            mouse(.leftMouseDragged,P(x:grab.x-3*grid.step*e.rollScale,y:grab.y))
            mouse(.leftMouseUp,grab);refresh()
            e.restore();e.restore();precondition(e.p==empty);refresh()
        }
        // Draw across three cells, then lengthen by one more.
        drag(at(4+grid.step*0.5),at(4+grid.step*2.5),.command)
        var n=e.p.tracks[3].midi!.notes[0]
        precondition(n.start==4 && abs(n.duration-3*grid.step)<1e-9)
        let edge=P(x:at(n.end).x-1,y:at(4).y)
        drag(edge,P(x:edge.x+grid.step*e.rollScale,y:edge.y))
        n=e.p.tracks[3].midi!.notes[0]
        precondition(n.start==4 && abs(n.duration-4*grid.step)<1e-9)
        try e.p.validate()
        e.restore();e.restore();precondition(e.p==empty);refresh()
    }
    // A freely recorded note keeps its exact timing.
    var loose=Pitch(pitch:60,start:1.23456,duration:0.34567,velocity:1);let before=loose
    loose.settle();precondition(loose==before)
    for (title,name) in [("1/4","GridQuarter"),("1/16","GridSixteenth"),("1/16T","GridTriplet"),("1/64","GridFine")] {
        e.setGrid(NoteGrid.choices.first{$0.title==title}!);refresh()
        for i in 0..<6 {let pt=at((Double(i)+0.5)*e.noteGrid.step,60+i);drag(pt,pt,.command)}
        e.until=0;try capture(name)
        e.saved=e.p;e.replace(p);e.openDock(3);e.rollLength=8;e.rollStart=0;refresh()
    }
    e.setGrid(NoteGrid(division:32,triplet:true));e.saved=e.p;e.replace(.seismic());e.edit{$0.kit=0}
    e.window?.setContentSize(NSSize(width:1024,height:704));e.openDock(0);e.until=0;refresh();try capture("GridCompact")
    e.showDetail(3);e.until=0;refresh();try capture("GridSingleBar")
    e.setGrid(NoteGrid());e.saved=e.p
    print("Grid steps, shortcuts, menu, triplets, exact bar lines, draw, move, resize and undo passed")
}
