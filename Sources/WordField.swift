import AppKit

// Typing words right where they play. A field opens over the block, Return keeps
// what it says and Esc drops it. A block without notes gets one for each word,
// so words are on stage without drawing a single note.
final class WordField:NSView,NSTextFieldDelegate {
    private unowned let editor:Editor
    let lane:UUID,clip:MIDIRegion
    let field=NSTextField(),note=NSTextField(labelWithString:""),keys=NSTextField(labelWithString:"↩ keep · ⌥↩ next block · esc")
    private var closed=false
    private let top:Double,least:Double
    override var isFlipped:Bool {true}
    init(_ e:Editor,_ lane:UUID,_ clip:MIDIRegion,_ tint:Int,_ spot:R) {
        editor=e;self.lane=lane;self.clip=clip;top=spot.minY;least=spot.height
        super.init(frame:spot)
        wantsLayer=true
        layer?.zPosition=50;layer?.cornerRadius=8;layer?.backgroundColor=rgb(ground);layer?.borderColor=rgb(tint);layer?.borderWidth=1.5
        field.stringValue=clip.words ?? "";field.font = .systemFont(ofSize:14,weight:.semibold)
        field.placeholderAttributedString=NSAttributedString(string:"Type the words of this block",attributes:[.foregroundColor:ink(dim),.font:NSFont.systemFont(ofSize:14,weight:.medium)])
        field.isBordered=false;field.focusRingType = .none;field.drawsBackground=false;field.textColor=ink(white)
        field.usesSingleLineMode=false;field.cell?.wraps=false;field.cell?.isScrollable=true
        field.delegate=self
        for l in [note,keys] {l.font = .systemFont(ofSize:10.5,weight:.medium);l.textColor=ink(dim);l.lineBreakMode = .byTruncatingTail}
        keys.alignment = .right
        for v in [field,note,keys] {addSubview(v)}
        fit()
    }
    required init?(coder:NSCoder) {nil}
    // As high as the lines that were typed. It grows upwards when there is no
    // room below.
    private func fit() {
        let lines=field.stringValue.split(separator:"\n",omittingEmptySubsequences:false).count
        let text=18*Double(clamp(lines,1,12)),wide=Double(frame.width),high:Double=text+least-18
        let y:Double=min(top,Double(editor.bounds.height)-high-8)
        frame=R(x:Double(frame.minX),y:y,width:wide,height:high)
        field.frame=R(x:8,y:5,width:wide-16,height:text+2)
        note.frame=R(x:10,y:high-19,width:wide*0.5-10,height:14)
        keys.frame=R(x:wide*0.5,y:high-19,width:wide*0.5-10,height:14)
        note.stringValue=editor.wordCount(lane,clip,field.stringValue)
    }
    func close(_ keep:Bool,_ next:Bool=false) {
        guard !closed else{return}
        closed=true
        let text=field.stringValue
        field.delegate=nil;removeFromSuperview()
        if editor.wordField===self {editor.wordField=nil}
        editor.window?.makeFirstResponder(editor)
        guard let r=editor.p.place(of:lane) else{editor.redraw();return}
        if keep {editor.keepWords(r,clip,text)}
        editor.redraw()
        if next,let c=editor.regionRows[r].first(where:{$0.start>=clip.end-1e-6}) {_=editor.editWords(r,c)}
    }
    func controlTextDidChange(_ n:Notification) {
        // Nothing but a space is somebody who wants to hear the song.
        if field.stringValue==" " {close(false);editor.play()}else{fit()}
    }
    func controlTextDidEndEditing(_ n:Notification) {close(true)}
    func control(_ c:NSControl,textView:NSTextView,doCommandBy s:Selector)->Bool {
        switch s {
        case #selector(NSResponder.cancelOperation(_:)):close(false)
        case #selector(NSResponder.insertNewline(_:)):close(true)
        case #selector(NSResponder.insertTab(_:)):close(true,true)
        default:return false
        }
        return true
    }
}

extension Editor {
    // The field that is open, found again by its place among the views.
    var wordField:WordField? {
        get {subviews.last{$0 is WordField} as? WordField}
        set {if newValue==nil {subviews.filter{$0 is WordField}.forEach{$0.removeFromSuperview()}}}
    }
    // Opens the words of a block for typing. True when this track has any.
    func editWords(_ r:Int,_ c:MIDIRegion)->Bool {
        guard p.tracks[r].instrument==textID,let id=p.tracks[r].midi?.id else{return false}
        wordField?.close(true)
        let piano=docked && selected==r && pointer.y>=dockY
        var spot:R
        if piano {
            spot=R(x:timelineX+(c.start-rollStart)*rollScale,y:keyArea.minY-stripHeight-3,width:c.length*rollScale,height:42)
        }else{
            if !arranging {showTracks()}
            if c.start<viewStart || c.start>viewStart+visibleBeats*0.92 {follow=false;viewStart=c.start;constrainWindow()}
            ensureRow(r)
            guard let i=strips.firstIndex(where:{$0.track==r && $0.parameter==nil}) else{return true}
            spot=R(x:timelineX+(c.start-viewStart)*beatScale,y:laneStart+(Double(i)-stripOffset)*arrangementRow-2,width:c.length*beatScale,height:42)
        }
        spot.size.width=clamp(spot.width,330,640)
        spot.origin.x=clamp(spot.minX,timelineX,max(timelineX,timelineX+timelineWidth-spot.width))
        let view=WordField(self,id,c,tones[p.tracks[r].color],spot)
        addSubview(view)
        window?.makeFirstResponder(view.field)
        redraw()
        return true
    }
    // How the words that are being typed fit the notes of the block.
    func wordCount(_ lane:UUID,_ c:MIDIRegion,_ text:String)->String {
        guard let r=p.place(of:lane) else{return ""}
        let lines=text.split(whereSeparator:\.isNewline).filter{!$0.allSatisfy(\.isWhitespace)}
        if lines.count>1 {return "\(lines.count) lines, one for each block"}
        let n=Verse(text).count,part=p.tracks[r].midi ?? Part(),have=part.notes.filter{$0.start>=c.start && $0.start<c.sourceEnd}.count
        if n==0 {return have==0 ? "One note for each word":"\(have) "+(have==1 ? "note":"notes")}
        let words="\(n) "+(n==1 ? "word":"words")
        if part.plain(c) {
            let room=Int(c.cycle/0.125)
            return n>room ? "\(n-room) words too many for this block":words+" · notes come along"
        }
        return n>have ? words+" · \(n-have) left":n<have ? words+" · \(have-n) silent "+(have-n==1 ? "note":"notes"):words+", one for each note"
    }
    // Every line goes to a block of its own: this one, those after it, and new
    // ones where there are none.
    func keepWords(_ r:Int,_ c:MIDIRegion,_ text:String) {
        let lines=text.split(whereSeparator:\.isNewline).map{$0.split(whereSeparator:\.isWhitespace).joined(separator:" ")}.filter{!$0.isEmpty}
        guard let i=regionRows[r].firstIndex(where:{$0.start==c.start}) else{return}
        if lines.count<2 && (lines.first ?? "")==(c.words ?? "") {return}
        var rows=regionRows[r],size=max(4,ceil(c.cycle/4-1e-6)*4),part=p.tracks[r].midi ?? Part(),last=i
        if lines.isEmpty {rows[i].words=nil}
        for (k,line) in lines.enumerated() {
            if i+k==rows.count {
                let start=ceil(rows[i+k-1].end/4-1e-6)*4
                size=min(size,editLimit-start)
                guard size>=1 else{break}
                rows.append(MIDIRegion(start:start,cycle:size,length:size))
            }
            last=i+k;rows[last].words=line
            part.sing(rows[last],lastPads[part.id].map{[$0]} ?? part.notes.filter{c.contains($0.start)}.sorted{$0.start<$1.start}.map(\.pitch))
        }
        part.regions=rows
        edit{q in
            if !q.score {q.bars=max(q.bars,min(512,Int(ceil(rows[last].end/4-1e-6))))}
            q.tracks[r].midi=part
        }
        selectRegion(r,rows[i])
        let n=Verse(rows[i].words).count,have=part.notes.filter{$0.start>=c.start && $0.start<c.sourceEnd}.count
        message(lines.isEmpty ? "The words are gone":lines.count>1 ? "\(last-i+1) lines in \(last-i+1) blocks":n>have ? "\(n-have) "+(n-have==1 ? "word":"words")+" left · Draw or play more notes":n<have ? "\(have-n) "+(have-n==1 ? "note has":"notes have")+" no word yet":"A word for every note")
    }
    // The blocks to join are neighbours on one track.
    func joinRegions() {
        let list=regionKeys.sorted{$0.clip.start<$1.clip.start}
        guard let a=list.first,let b=list.last,list.count>1,list.allSatisfy({$0.lane==a.lane}) else{return}
        let r=a.lane,between=regionRows[r].filter{$0.start>=a.clip.start && $0.end<=b.clip.end}
        var part=p.tracks[r].midi ?? Part()
        part.regions=regionRows[r]
        guard let one=part.join(between) else{return}
        edit{$0.tracks[r].midi=part}
        selectRegion(r,one)
        message("Joined \(between.count) regions · ⌘Z to undo")
    }
    // The menu entries for blocks, on top of those every track has.
    func wordItems(_ r:Int,_ c:MIDIRegion)->[MenuItem] {
        var list=[MenuItem]()
        if regionKeys.count<2,p.tracks[r].instrument==textID {list.append(MenuItem("Edit Words…","Double-click",art:.symbol("character.cursor.ibeam")){_=self.editWords(r,c)})}
        if regionKeys.count>1,regionKeys.allSatisfy({$0.lane==r}) {list.append(MenuItem("Join \(regionKeys.count) Regions",art:.symbol("arrow.triangle.merge")){self.joinRegions()})}
        return list
    }

    // What a note says in the piano roll, or nil for the name of its pad.
    func word(_ r:Int,_ note:Pitch)->String? {
        guard p.tracks[r].instrument==textID,let m=p.tracks[r].midi,index.lanes.indices.contains(r) else{return nil}
        if spokenNotes.lane != m.id || spokenNotes.stamp != index.lanes[r].stamp {
            spokenNotes=(m.id,index.lanes[r].stamp,(m.regions ?? []).filter{$0.words != nil},[:])
        }
        // Without any words, every note says what its style is called.
        guard !spokenNotes.blocks.isEmpty else{return nil}
        guard let c=spokenNotes.blocks.first(where:{$0.contains(note.start)}) else{return "–"}
        if spokenNotes.said[c.start]==nil {
            let v=Verse(c.words)
            var said=[UUID:String]()
            for (n,e) in zip(WordLines.sorted(m.notes.filter{$0.start>=c.start && $0.start<c.sourceEnd}),v.entries) where e.part>=0 {said[n.id]=v.units[e.unit].parts[e.part]}
            spokenNotes.said[c.start]=said
        }
        return spokenNotes.said[c.start]?[note.id] ?? "–"
    }

    // Every strike says the next word of the block at the playhead. The count goes
    // on while the playhead rests, and follows the written notes when it moves.
    func wordTurn(_ r:Int,_ pitch:Int)->Int {
        guard let m=p.tracks[r].midi else{return 0}
        lastPads[m.id]=pitch;shownPads[m.id]=min(11,p.tracks[r].effect(pitch))
        let blocks=(m.regions ?? []).filter{$0.words != nil}
        guard let c=blocks.last(where:{$0.start<=pos+1e-6}) ?? blocks.first else{return 0}
        let t=c.contains(pos) ? c.source(pos):c.sourceEnd,past=m.notes.filter{$0.start>=c.start && $0.start<min(t,c.sourceEnd)-0.02}.count
        let same=turns.lane==m.id && turns.block==c.start,moved=playing ? pos<turns.at:pos != turns.at
        let next=same && !moved ? (playing ? max(turns.next,past):turns.next):c.contains(pos) ? past:0
        turns=(m.id,c.start,pos,next+1)
        return next%65536
    }
}
// What pads were played last, and where the count of live words stands. There is
// one editor.
private(set) var lastPads=[UUID:Int]()
private var turns=(lane:UUID(),block:0.0,at:0.0,next:0)
private var spokenNotes=(lane:UUID(),stamp:-1,blocks:[MIDIRegion](),said:[Double:[UUID:String]]())

extension Part {
    // The widest grid that n notes fit on.
    private static func step(_ n:Int,_ room:Double)->Double {[4,2,1,0.5,0.25].first{Double(n)*$0<=room+1e-9} ?? 0.125}
    // Whether a block is empty, or holds only what `sing` once wrote into it.
    func plain(_ c:MIDIRegion)->Bool {
        let own=notes.filter{$0.start>=c.start && $0.start<c.sourceEnd}.sorted{$0.start<$1.start},step=Self.step(own.count,c.cycle)
        return own.indices.allSatisfy{i in
            let n=own[i],end=i==own.count-1 ? c.sourceEnd:c.start+step*Double(i+1)
            return abs(n.start-c.start-step*Double(i))<1e-6 && abs(n.end-end)<1e-6 && n.velocity==0.9
        }
    }
    // One note for each word, evenly over the block. The last one stays to its
    // end. Notes that somebody placed by hand stay where they are.
    mutating func sing(_ c:MIDIRegion,_ pads:[Int]) {
        guard plain(c) else{return}
        let own=notes.filter{$0.start>=c.start && $0.start<c.sourceEnd}.sorted{$0.start<$1.start}.map(\.pitch)
        let pads=own.isEmpty ? pads.isEmpty ? [60]:pads:own,words=Verse(c.words).count,step=Self.step(words,c.cycle),n=min(words,Int(c.cycle/step+1e-6))
        notes.removeAll{$0.start>=c.start && $0.start<c.sourceEnd}
        notes+=(0..<n).map{i in
            let start=c.start+step*Double(i)
            return Pitch(pitch:pads[i%pads.count],start:start,duration:(i==n-1 ? c.sourceEnd:start+step)-start,velocity:0.9)
        }
        notes.sort{$0.start<$1.start}
    }
}
extension Track {
    // A new Text track has something to say at once, from the bar of the playhead.
    mutating func greet(_ beat:Double,_ limit:Double) {
        guard instrument==textID,midi?.notes.isEmpty==true else{return}
        let start=max(0,min(floor(beat/4)*4,floor(limit/4)*4-4))
        var c=MIDIRegion(start:start,cycle:4,length:4)
        c.words="your words go here"
        midi?.sing(c,[60,63,69,67])
        midi?.regions=[c]
    }
}
