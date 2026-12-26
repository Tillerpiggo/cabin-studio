import AppKit

// `--words-sheets`: what the twelve styles look like, for judging by eye.
func wordSheets()throws {
    let args=CommandLine.arguments
    func option(_ name:String)->String? {args.first{$0.hasPrefix(name+"=")}.map{String($0.dropFirst(name.count+1))}}
    let size=Int(option("size") ?? "") ?? 360,ages=(option("at") ?? "0.08,0.3,0.9,1.6,2.1").split(separator:",").compactMap{Double($0)}
    let pads=(option("pads") ?? "0,1,2,3,4,5,6,7,8,9,10,11").split(separator:",").compactMap{Int($0)}
    let words=option("words")?.replacingOccurrences(of:"+",with:" ") ?? "moonlight",beats=Double(option("beats") ?? "") ?? 2
    var images=[CGImage]()
    for j in pads {
        var p=Project.beat(0).forEditing()
        for r in 0..<3 {p.tracks[r].mute=true}
        var t=Track.visual(textID)
        let n=wordUnits(words).reduce(0){$0+max(1,$1.parts.count)}
        t.midi?.notes=(0..<n).map{Pitch(pitch:60+j,start:Double($0)*beats,duration:beats,velocity:0.9)}
        var c=MIDIRegion(start:0,cycle:max(4,Double(n)*beats),length:max(4,Double(n)*beats));c.words=words;t.midi?.regions=[c]
        if let l=option("layout").flatMap({Int($0)}) {t.styles=[j:WordStyle(layout:WordLayout(rawValue:l))]}
        p.tracks.append(t);p.bars=max(4,Int(ceil(c.end/4))+1)
        let scene=Scene(p)
        for a in ages {images.append(scene.render(a,size:size))}
    }
    try contact(images,ages.count*max(1,Int(option("across") ?? "") ?? 1),option("out") ?? "build/words.png")
}

private func check(_ ok:Bool,_ what:String)throws {if !ok {throw Problem("Text: "+what)};print("ok  "+what)}
// `--words-check`: words stay with their notes, whatever happens to blocks.
func wordsCheck()throws {
    func block(_ words:String,_ start:Double,_ length:Double,_ cycle:Double?=nil)->MIDIRegion {
        var c=MIDIRegion(start:start,cycle:cycle ?? length,length:length);c.words=words;return c
    }
    func note(_ t:Double,_ pad:Int=0)->Pitch {Pitch(pitch:60+pad,start:t,duration:0.5,velocity:0.9)}
    // What is said on each beat, as the stage has it.
    func said(_ m:Part)->[Double:String] {
        var p=Project.beat(0).forEditing(),t=Track.visual(textID)
        t.midi=m;p.bars=16;p.tracks.append(t)
        let s=Scene(p),lines=WordLines.of(s.cast.playing(textID)[0],nil)
        return Dictionary(uniqueKeysWithValues:lines.blocks.flatMap(\.spoken).map{($0.start,String(Array($0.text)[$0.part]))})
    }
    var m=Part(notes:[0,1,2,3, 8,9,10,11].map{note($0)})
    m.regions=[block("we stay up beau|ti|ful",0,4),block("and sing until dawn",8,4)]
    let was=said(m)
    try check(was==[0:"we",1:"stay",2:"up",3:"beau",8:"and",9:"sing",10:"until",11:"dawn"],"each note says its word, a syllable at a time")

    var moved=m
    moved.notes[0].start=3.5;moved.notes.remove(at:2);moved.notes.append(note(0.5))
    let after=said(moved)
    try check([8.0,9,10,11].allSatisfy{after[$0]==was[$0]},"notes that move in one block never change the words of another")

    // The words of the notes on each side, whichever way a block is cut.
    let c=m.regions![0],left=c.piece(0,2,m.notes),right=c.piece(2,4,m.notes)
    try check(left.words=="we stay" && right.words=="up beau|ti|ful","a split gives each side the words of its notes, and what is left over to the last")
    var parts=m;parts.regions=[left,right,m.regions![1]]
    try check(said(parts)==was,"nothing changes on stage")
    _=parts.join(parts.regions!)
    try check(said(parts)==was && parts.regions?.count==1,"joining brings the phrase back")

    var loop=Part(notes:[note(0),note(1)]);loop.regions=[block("ping pong",0,8,2)]
    let round=said(loop)
    loop.unlink(loop.regions![0])
    try check(round.count==8 && said(loop)==round && !loop.regions![0].repeats,"a loop says its words every time, also once it is written out")
    var cleared=m;cleared.clear(1,3)
    try check(said(cleared)==was.filter{!(1..<3).contains($0.key)},"clearing beats leaves every other word on its note")

    // Half speed, and backwards.
    var p=Project.beat(0).forEditing(),t=Track.visual(textID);t.midi=m;p.bars=16;p.tracks.append(t)
    _=p.stretch([3],slower:true)
    try check(said(p.tracks[3].midi!)==Dictionary(uniqueKeysWithValues:was.map{($0*2,$1)}),"half speed takes the words along")
    var back=t;back.warp(Warp(kind:.reversed,a:0,b:12,length:64))
    try check(said(back.midi!).sorted{$0.key<$1.key}.map(\.value)==["dawn","until","sing","and","beau","up","stay","we"],"a copy that runs backwards says them backwards")

    // Saving, with everything in a phrase that a file could trip over.
    var odd=t;odd.midi?.regions=[block("so [far] \"so\" \\ {good} 👩‍🚀 日本語 !oh yes!",0,4)];odd.styles=[3:WordStyle(font:"Didot",color:0xff0000,size:1.2,layout:.stack)]
    p.tracks[3]=odd
    // Large songs are written and read in a quicker way.
    let read=try JSONDecoder().decode(Project.self,from:JSONEncoder().encode(p)),quick=p.quickText().flatMap{Project.quickly($0)}
    try check(read.tracks[3]==odd && quick?.tracks[3]==odd,"words and styles survive saving")

    // The same moment is always the same picture, and a loop closes.
    let demo=Scene(.textDemo())
    func pixels(_ t:Double)->[UInt8] {Array(demo.render(t,size:200).dataProvider!.data! as Data)}
    let a=pixels(22.9),b=pixels(3)
    try check(a==pixels(22.9) && change(a,b)>5,"a moment looks the same however it is reached")
}

// `--screens --words-ui`: typing in the window.
func wordsUI(_ e:Editor,_ capture:(String)throws->Void)throws {
    func settle() {for _ in 0..<2 {e.redraw();e.displayIfNeeded();RunLoop.main.run(until:Date(timeIntervalSinceNow:0.03))}}
    func type(_ s:String) {(e.wordField?.field.currentEditor() as? NSTextView)?.insertText(s,replacementRange:NSRange(location:NSNotFound,length:0))}
    func key(_ s:Selector) {if let v=e.wordField?.field.currentEditor() as? NSTextView {v.doCommand(by:s)}}
    e.window?.setContentSize(NSSize(width:1500,height:940));e.shelf=0
    var empty=Project.beat(0).forEditing();empty.name="Untitled"
    e.saved=e.p;e.replace(empty);settle()
    e.addHelix(textID);settle()
    let r=e.p.tracks.count-1
    func words()->[String?] {(e.p.tracks[r].midi?.regions ?? []).map(\.words)}
    func notes()->Int {e.p.tracks[r].midi?.notes.count ?? 0}
    try check(e.wordField != nil && notes()==4,"a new Text track has words, and its field is open")
    type("we are the night and the neon");settle()
    try capture("words-typing")
    key(#selector(NSResponder.insertNewline(_:)));settle()
    try check(e.wordField==nil && words()==["we are the night and the neon"] && notes()==7,"typing over it makes a note for every word")
    e.restore();settle()
    try check(words()==["your words go here"] && notes()==4,"one undo takes it back")
    e.restore(true);settle()
    guard let c=e.regionRows[r].first else{throw Problem("No block")}
    e.clicks=2;e.startRegion(r,c,P(x:e.timelineX+(c.start+1-e.viewStart)*e.beatScale,y:e.laneStart+4),false);settle()
    type("never mind");key(#selector(NSResponder.cancelOperation(_:)));settle()
    try check(e.wordField==nil && words()==["we are the night and the neon"],"a double-click opens the words, Esc leaves them as they were")
    _=e.editWords(r,c);type(" ");settle()
    try check(e.wordField==nil && e.playing && words()==["we are the night and the neon"],"Space alone plays, and the words stay")
    e.play();settle()
    _=e.editWords(r,c);type("one two three\nfour five\nsix seven eight nine");key(#selector(NSResponder.insertNewline(_:)));settle()
    try check(words()==["one two three","four five","six seven eight nine"] && notes()==9,"a verse fills one block for each line")
    try check((e.p.tracks[r].midi?.notes ?? []).allSatisfy{e.word(r,$0) != "–"},"every note shows its word")
    // Blocks take their words along, by hand and by key.
    func send(_ type:NSEvent.EventType,_ at:P,_ flags:NSEvent.ModifierFlags) {
        let event=NSEvent.mouseEvent(with:type,location:e.convert(at,to:nil),modifierFlags:flags,timestamp:e.now,windowNumber:e.window!.windowNumber,context:nil,eventNumber:0,clickCount:1,pressure:1)!
        switch type {case .leftMouseDown:e.mouseDown(with:event);case .leftMouseDragged:e.mouseDragged(with:event);default:e.mouseUp(with:event)}
        settle()
    }
    func block(_ beat:Double)->P {
        P(x:e.timelineX+(beat-e.viewStart)*e.beatScale,y:e.rowTop(e.strips.firstIndex{$0.track==r && $0.parameter==nil}!)+(e.arrangementRow-4)*0.7)
    }
    func drag(_ a:Double,_ b:Double,_ flags:NSEvent.ModifierFlags=[]) {
        send(.leftMouseDown,block(a),flags)
        for k in 1...3 {send(.leftMouseDragged,block(a+(b-a)*Double(k)/3),flags)}
        send(.leftMouseUp,block(b),flags)
    }
    func said()->[String] {(e.p.tracks[r].midi?.notes ?? []).sorted{$0.start<$1.start}.map{e.word(r,$0) ?? ""}}
    let verse=["one","two","three","four","five","six","seven","eight","nine"]
    func once(_ what:String,_ spoken:[String])throws {
        let before=e.saved
        try check(said()==spoken,what+": "+said().joined(separator:" "));try e.p.validate()
        e.restore();settle();try check(said()==verse && e.saved==before,"  and one undo takes it back")
    }
    e.edit{$0.bars=8};e.fitSong();settle();e.saved=e.p
    drag(1,17);try once("a dragged block takes its words along",["four","five","six","seven","eight","nine","one","two","three"])
    drag(1,17,.option);try once("an Option-drag copies them",verse+["one","two","three"])
    drag(5,5);e.duplicateItems();settle();try once("so does a repeat, behind what is there",verse+["four","five"])
    drag(5,5);e.copyItems();e.seek(20);e.pasteItems();settle();try once("and a paste",verse+["four","five"])
    drag(5,5);e.deleteNotes();settle();try once("a deleted block takes its words with it",["one","two","three","six","seven","eight","nine"])
    e.regionKeys=Set(e.regionRows[r].prefix(2).map{RegionKey(r,$0)});e.joinRegions();settle()
    try check(words()==["one two three four five","six seven eight nine"],"two blocks join their words");try once("  for the same notes",verse)
    _=e.editWords(r,e.regionRows[r][0]);type("uno dos tres");key(#selector(NSResponder.insertTab(_:)));settle()
    try check(words().first=="uno dos tres" && e.wordField?.field.stringValue=="four five","Tab keeps the words and opens the next block")
    key(#selector(NSResponder.cancelOperation(_:)));e.restore();settle()
    // Hands on the pads say the next word each time.
    e.seek(4);settle()
    e.press(r,60,1,"a");e.press(r,61,1,"b")
    let live=e.held.compactMap{h in WordLines.of(e.scene.cast.playing(textID)[0],e.scene.lap).live([h.event],e.pos,[:],e.p.tracks[r],true).last?.said.text}
    e.release("a");e.release("b")
    try check(live==["four","five"],"pads type the words of the block at the playhead")
    e.saved=e.p;e.replace(.textDemo());e.openDock(3);e.viewLength=32;e.rollLength=32;e.follow=false;e.rollFollow=false
    e.seek(22.9);settle()
    try capture("words-window")

    // The device window changes one style, and presets change them all.
    e.openPlugin(3)
    guard let view=e.plugins[e.p.tracks[3].midi!.id]?.view else{throw Problem("No device window")}
    func paint()->NSBitmapImageRep {let rep=view.bitmapImageRepForCachingDisplay(in:view.bounds)!;view.cacheDisplay(in:view.bounds,to:rep);return rep}
    func open(_ help:String)throws {
        _=paint()
        guard let z=view.zones.last(where:{$0.help.hasPrefix(help)}) else{throw Problem("No control: "+help)}
        z.action(z.rect.origin,true)
    }
    try open("The style to change");try check(e.pick(textNames[7]),"a style can be chosen")
    try open("The typeface");try check(e.pick("Didot") && e.p.tracks[3].styles?[7]?.font=="Didot","and given another typeface")
    try open("The color");try check(e.pick("Yellow") && e.p.tracks[3].styles?[7]?.color==0xffc928,"another color")
    try open("One word at a time");try check(e.pick(WordLayout.line.title) && e.p.tracks[3].styles?[7]?.layout == .line,"and another layout")
    view.printing=true
    try png(paint().cgImage!,"build/words-device.png")
    for d in e.p.tracks[3].textPresets {
        e.p.tracks[3].device=d.state
        try e.p.validate()
        try png(Scene(e.p).render(22.9,size:360),"build/words-preset-\(d.name).png")
    }
    e.saved=e.p
}
