import AppKit

// `--screens --quantize-ui`: settings on regions, tracks and new recordings.
func quantizeUI(_ e:Editor,_ capture:(String)throws->Void)throws {
    func check(_ ok:Bool,_ what:String)throws {if !ok {throw Problem("Quantize: "+what)};print("ok  "+what)}
    func same(_ a:[Double],_ b:[Double])->Bool {a.count==b.count && zip(a,b).allSatisfy{abs($0-$1)<1e-9}}
    // Lines, swing and strength.
    var q=Quantize();q.division=8
    try check(q.line(1.2)==1 && q.line(1.3)==1.5,"straight eighths")
    q.swing=0.66;try check(abs(q.line(1.55)-1.66)<1e-9 && q.line(1.1)==1 && q.line(1.9)==2,"swing moves only the off-beat")
    q.swing=0.5;q.strength=0.5;try check(abs(q.place(1.2)-1.1)<1e-9,"half strength goes half way")
    q=Quantize();q.triplet=true;q.division=8;try check(abs(q.line(0.3)-1.0/3)<1e-9,"triplets")

    let played=[0.06,1.19,2.31,3.93,4.08,5.52,6.7]
    func project()->Project {
        var p=Project.beat();p.bars=4;p.tempo=240
        p.tracks.append(Track(name:"Keys",color:3,instrument:2,midi:Part(notes:played.map{Pitch(pitch:60,start:$0,duration:0.2,velocity:0.8)})))
        return p.forEditing()
    }
    func starts(_ r:Int=3)->[Double] {e.p.tracks[r].midi!.notes.map(\.start)}
    e.saved=e.p;e.replace(project());e.openDock(3)
    let first=e.regionRows[3][0]
    try check(e.regionRows[3].count==1 && first.length==8,"one region of two bars")
    e.splitRegion(3,first,4)
    let split=e.p,left=e.regionRows[3][0]
    e.selectRegion(3,left);e.quantize()
    try check(same(starts(),[0,1.25,2.25,3.93,4.08,5.52,6.7]),"⌘U sets the selected region only and an early downbeat stays, got \(starts())")
    try check(e.regionRows[3].map(\.quantize)==[Quantize(),nil] && e.quantizeLabel=="1/16","the region shows its setting")
    try capture("Quantize")
    e.quantize();try check(same(starts(),played) && e.p.tracks[3].midi!.notes.allSatisfy{$0.feel==nil},"⌘U again restores what was played")
    e.restore();e.restore();try check(e.p==split,"each change is one undo step")

    // The panel, with one undo step for a whole slider drag.
    e.selectRegion(3,e.regionRows[3][1])
    let panel=QuantizePanel(e);_=panel.view
    try check(panel.grid.selectedItem?.title=="Off" && !panel.strength.isEnabled,"the panel opens at Off")
    panel.grid.selectItem(withTag:1);panel.pick()
    try check(same(Array(starts().suffix(3)),[4,5.5,6.5]) && panel.strength.isEnabled,"choosing 1/8, got \(starts())")
    panel.strength.doubleValue=0.5;panel.slide()
    try check(same(Array(starts().suffix(3)),[4.04,5.51,6.6]),"strength works from the played timing")
    panel.strength.doubleValue=1;panel.swing.doubleValue=0.7;panel.slide()
    try check(same(Array(starts().suffix(3)),[4,5.7,6.7]) && e.quantizeLabel=="1/8 · 70%","swing")
    let frame=NSWindow(contentViewController:panel);frame.isReleasedWhenClosed=false;frame.appearance=NSAppearance(named:.darkAqua)
    let image=panel.view.bitmapImageRepForCachingDisplay(in:panel.view.bounds)!,area=panel.view.bounds
    panel.view.cacheDisplay(in:area,to:image)
    let shot=bitmap(608);shot.setFillColor(rgb(panelFill));shot.fill(R(x:0,y:0,width:608,height:608))
    shot.draw(image.cgImage!,in:R(x:0,y:0,width:608,height:608*area.height/area.width));try png(shot.makeImage()!,"build/QuantizePanel.png")

    // Everything that moves a region carries both the setting and the timing.
    let clip=e.regionRows[3][1];e.selectRegion(3,clip);e.copyItems();e.seek(8);e.pasteItems()
    let copy=e.regionRows[3].last!
    try check(copy.start==8 && copy.quantize==clip.quantize,"a copy keeps its setting")
    e.quantize();e.quantize()
    try check(same(Array(starts().suffix(3)),[8.08,9.52,10.7]),"and its own played timing, got \(starts())")
    let file=try JSONDecoder().decode(Project.self,from:JSONEncoder().encode(e.p));try file.validate()
    try check(file==e.p,"it saves and opens")
    var bad=e.p;bad.tracks[3].midi!.regions![0].quantize=Quantize();bad.tracks[3].midi!.regions![0].quantize!.division=7
    try check((try? bad.validate())==nil,"a damaged setting is refused")
    let old=try JSONDecoder().decode(Pitch.self,from:Data("{\"id\":\"\(UUID().uuidString)\",\"pitch\":60,\"start\":1,\"duration\":1,\"velocity\":1}".utf8))
    try check(old.feel==nil,"older projects open")

    // Selected notes move alone and still remember.
    e.saved=e.p;e.replace(project());e.openDock(3);e.noteFocus=true
    e.selection=[e.p.tracks[3].midi!.notes[1].id];e.quantize()
    try check(same(starts(),[0.06,1.25,2.31,3.93,4.08,5.52,6.7]) && e.p.tracks[3].midi!.notes[1].played==1.19,"⌘U on a note moves that note")

    // Nothing selected: the track, and the next recording.
    var p=project();p.tracks[3].midi!.notes=[];e.saved=e.p;e.replace(p);e.openDock(3);e.quantize()
    try check(e.p.tracks[3].midi!.quantize==Quantize(),"with nothing selected the setting is for new recordings")
    e.seek(0.4);e.arm()
    func wait(_ beat:Double)throws {
        let limit=Date(timeIntervalSinceNow:6)
        while e.pos<beat {if Date()>limit {throw Problem("Quantize: transport stalled")};RunLoop.main.run(until:Date(timeIntervalSinceNow:0.003));e.tick()}
    }
    try wait(1.08);let before=positionOf(e.audio.mixer);e.press(3,60,0.8,"a");let after=positionOf(e.audio.mixer)
    try wait(after+0.2);e.release("a")
    let raw=starts()[0]
    try check(raw>=before && raw<=after && e.p.tracks[3].midi!.notes[0].feel==nil,"a note stays as played under the playhead")
    try wait(raw+1.7)
    try check((starts()[0]*4).rounded()==starts()[0]*4 && abs(e.p.tracks[3].midi!.notes[0].played-raw)<1e-9,"and is quantized once it has passed")
    e.press(3,62,0.8,"b");try wait(e.pos+0.1);e.release("b");e.stop()
    try check(starts().count==2 && starts().allSatisfy{($0*4).rounded()==$0*4},"stopping quantizes the rest")
    e.restore();try check(starts().count==1 && (starts()[0]*4).rounded()==starts()[0]*4,"undo removes the last note and leaves the others in time")
    p=project();p.tracks[3].midi!.notes=[];e.saved=e.p;e.replace(p);e.openDock(3);e.quantize()
    let early=Pitch(pitch:60,start:3.93,duration:0.04,velocity:1),late=Pitch(pitch:60,start:15.95,duration:0.04,velocity:1)
    e.p.tracks[3].midi!.notes=[early,late];e.sync();e.pendingTakes=[early.id,late.id];e.settleTakes(true)
    try check(same(starts(),[4,15.95]) && e.regionRows[3].allSatisfy{$0.quantize==Quantize()},"an early downbeat reaches the next bar but not past the song, got \(starts())")
    e.saved=e.p
    print("Quantize passed")
}
