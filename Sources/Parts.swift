import AppKit
import AudioToolbox

struct Pitch:Codable,Equatable {
    var id=UUID()
    var pitch:Int, start:Double, duration:Double, velocity:Double
    var calibration:Hit?
    // Beats from here back to where it was played, when quantize moved it.
    var feel:Double?
    var end:Double {start+duration}
    func shifted(_ d:Double)->Pitch {
        Pitch(pitch:pitch,start:start+d,duration:duration,velocity:velocity,calibration:calibration,feel:feel)
    }
}
struct Part:Codable,Equatable {
    var id=UUID(),input=0,notes=[Pitch]()
    var regions:[MIDIRegion]?
    // For regions that recording is about to make.
    var quantize:Quantize?
    var sound:Int?,drum:Int?,pitchedInput:Bool?
    var source:String?,originalName:String?,sourceTrack:Int?,sourceChannel:Int?,sourceTempo:Double?
}
struct Import {
    var tracks=[Track]()
    var bpm:Double?
    var end:Double=0
}
func readMIDI(_ url:URL) throws -> Import {
    var seq:MusicSequence?
    NewMusicSequence(&seq)
    guard let s=seq else{throw Problem("MIDI unavailable")}
    defer{DisposeMusicSequence(s)}
    guard MusicSequenceFileLoad(s,url as CFURL,.midiType,[])==noErr else{throw Problem("Invalid MIDI sequence")}
    var result=Import(), total:UInt32=0
    MusicSequenceGetTrackCount(s,&total)
    for i in (0...total).reversed() {
        var tr:MusicTrack?, it:MusicEventIterator?
        if i==total {MusicSequenceGetTempoTrack(s,&tr)} else {MusicSequenceGetIndTrack(s,i,&tr)}
        guard let track=tr,NewMusicEventIterator(track,&it)==noErr,let iter=it else{continue}
        defer {DisposeMusicEventIterator(iter)}
        var has:DarwinBoolean=false, name="", groups=[Int:[Pitch]]()
        while MusicEventIteratorHasCurrentEvent(iter,&has)==noErr,has.boolValue {
            var t=0.0, type:UInt32=0, data:UnsafeRawPointer?, size:UInt32=0
            MusicEventIteratorGetEventInfo(iter,&t,&type,&data,&size)
            if let data,type==kMusicEventType_MIDINoteMessage,t>=0,t.isFinite {
                let n=data.loadUnaligned(as:MIDINoteMessage.self)
                if n.velocity>0 {
                    let event=Pitch(pitch:Int(n.note),start:t,duration:max(0.001,Double(n.duration)),velocity:Double(n.velocity)/127)
                    groups[Int(n.channel)+1,default:[]].append(event)
                    result.end=max(event.end,result.end)
                }
            } else if let data,type==kMusicEventType_ExtendedTempo,t==0 {
                result.bpm=data.loadUnaligned(as:ExtendedTempoEvent.self).bpm
            } else if let data,type==kMusicEventType_Meta,size>=8,data.load(as:UInt8.self)==3 {
                let length=min(Int(size-8),Int(data.loadUnaligned(fromByteOffset:4,as:UInt32.self)))
                name=String(decoding:UnsafeRawBufferPointer(start:data+8,count:length),as:UTF8.self).trimmingCharacters(in:.controlCharacters)
            }
            MusicEventIteratorNextEvent(iter)
        }
        for channel in groups.keys.sorted(by:>) {
            let part=Part(input:channel,notes:groups[channel]!,source:url.lastPathComponent,originalName:name,sourceTrack:Int(i)+1,sourceChannel:channel,sourceTempo:result.bpm)
            let title=(name.isEmpty ? "Part \(i+1)":name)+(groups.count>1 ? " · \(channel)":"")
            result.tracks.insert(Track(name:title,color:3,instrument:2,midi:part),at:0)
        }
    }
    guard !result.tracks.isEmpty else {throw Problem("No note events in this MIDI file.")}
    return result
}

let pianoLetters=Array("zxcvbnm,./")
func pitchName(_ k:Int)->String {
    ["C","C♯","D","D♯","E","F","F♯","G","G♯","A","A♯","B"][k%12]+String(k/12-1)
}
struct Held {
    var lane:UUID, key:String, event:Pitch, started:Double, recorded:Bool, released:Double?=nil
    // Set when the hit previews a written note: which one, and its beat.
    var source:UUID?=nil,beat=0.0
}
extension Editor {
    var isPart:Bool {selected>=3}
    func selectLane(_ r:Int) {
        guard p.tracks.indices.contains(r),p.tracks[r].gone != true else{return}
        if selected != r && !isPicked(.lane(r)) {unpick()}
        if selected != r {typing?.reset();activeRegion=nil;selection=[];pitchRows=0;compactMixer=false;scrollTravel=0}
        selected=r;typing?.needsDisplay=true;mixerPanel?.board.needsDisplay=true
        if r>=3 {all=false}
        if !docked,r>=3,let m=p.tracks[r].midi {
            all=false
            let pitches=m.notes.filter{$0.start<Double((bar+1)*4) && $0.end>Double(bar*4)}.map{$0.pitch}.sorted()
            let center=pitches.isEmpty ? (p.tracks[r].instrument==8 ? 30:m.notes.first?.pitch ?? 65):pitches[pitches.count/2]
            let bottom=pitches.first ?? center,top=pitches.last ?? center
            let middle=top-bottom<pitchCount ? (bottom+top+1)/2:center
            low=p.tracks[r].instrument==8 && arranging ? 24:clamp(middle-pitchCount/2,0,128-pitchCount)
            // Show all twelve pads when they fit.
            if p.tracks[r].visualFX,pitchCount>=12,bottom>=60,top<72 {low=clamp(low,72-pitchCount,60)}
        }
        if docked && pitchRows==0 {fitPitches()}
        ensureRow(r)
        redraw()
    }
    func addPart(){
        let r=p.tracks.count
        edit{q in q.tracks.append(Track(name:"MIDI \(r-2)",color:r%tones.count,instrument:1+(r-2)%5,midi:Part()))}
        openDock(r)
        message("⌘-click to draw · Choose Sound to change playback · ⌘K for Musical Typing · R to record")
    }
    func removePart(){removeLane(selected)}
    func insert(_ file:Import)throws {
        guard file.end<=2048.00001, !p.score || file.end<=p.length+0.001 else{
            throw Problem("The MIDI file exceeds this timeline. The Rush score has a fixed length. Pattern projects support up to 512 bars.")
        }
        let r=p.tracks.count
        let useTempo=untouched && p.name=="Untitled"
        edit{q in
            if !q.score {q.bars=max(q.bars,Int(ceil((file.end-0.00001)/4)))}
            if useTempo,let bpm=file.bpm,(40...240).contains(bpm) {q.tempo=bpm;q.manual=true}
            for var track in file.tracks {
                let i=q.tracks.count
                track.color=i%tones.count;track.instrument=1+(i-2)%5
                q.tracks.append(track)
            }
        }
        showTracks(fit:true);openDock(r)
        message("Added \(file.tracks.count) MIDI tracks · Choose a sound or Visual only")
    }
    func settings(){
        let r=selected
        guard let m=p.tracks[r].midi else{return}
        let a=NSAlert()
        a.messageText="MIDI track"
        var detail="Selected listens on any channel while this lane is selected. A channel assignment listens even when another track is selected."
        if let source=m.source {
            detail+="\n\n\(source)  ·  Track \(m.sourceTrack ?? 0)  ·  Ch \(m.sourceChannel ?? 0)"
            if let bpm=m.sourceTempo {detail+=String(format:"  ·  %.1f BPM",bpm)}
        }
        if r<3 {detail+="\n\nDrum pads maps incoming notes to the kit. Choose Selected or a channel to play and record pitched notes on this drum."}
        a.informativeText=detail
        let fields=NSView(frame:R(x:0,y:0,width:300,height:70))
        let name=NSTextField(frame:R(x:0,y:39,width:300,height:25));name.stringValue=p.tracks[r].name
        let input=NSPopUpButton(frame:R(x:0,y:0,width:300,height:28))
        input.addItems(withTitles:["Input · Selected"]+(1...16).map{"Input · Channel \($0)"})
        if r<3 {input.addItem(withTitle:"Input · Drum pads")}
        input.selectItem(at:r<3 && m.pitchedInput != true ? 17:m.input)
        fields.addSubview(name);fields.addSubview(input)
        a.accessoryView=fields;a.window.initialFirstResponder=name
        a.addButton(withTitle:"Apply");a.addButton(withTitle:"Cancel")
        if a.runModal() == .alertFirstButtonReturn {
            edit{q in
                if !name.stringValue.isEmpty {q.tracks[r].name=name.stringValue}
                let index=input.indexOfSelectedItem
                q.tracks[r].midi?.input=index==17 ? 0:index
                if r<3 {q.tracks[r].midi?.pitchedInput=index != 17}
            }
        }
    }
    func incoming(_ channel:Int,_ pitch:Int,_ v:Double){
        let key="m\(channel)-\(pitch)"
        if v==0 {release(key);return}
        let routes=p.tracks.indices.filter{r in
            guard let lane=p.tracks[r].midi,p.tracks[r].gone != true,r>=3 || lane.pitchedInput==true || p.tracks[r].visualFX else{return false}
            return lane.input==channel || (lane.input==0 && r==selected)
        }
        if routes.isEmpty && !isPart && p.tracks[selected].midi?.pitchedInput != true {trigger(rowFor(UInt8(pitch)),v)}
        for r in routes {press(r,pitch,v,key)}
    }
    func press(_ r:Int,_ pitch:Int,_ v:Double,_ key:String) {
        guard let id=p.tracks[r].midi?.id else{return}
        if p.tracks[r].instrument==8 && p.tracks[r].bassSource==2 {return}
        let t=playing ? positionOf(audio.mixer):pos
        if p.tracks[r].visualFX && !playing && helixLiveStart==nil {helixLiveStart=now}
        strikes+=1
        let event=Pitch(id:strikeID(strikeSerial(r,pitch) ?? strikes),pitch:pitch,start:t,duration:0.25,velocity:v)
        typing?.needsDisplay=true
        gripPassage(r,id,event)
        held.append(Held(lane:id,key:key,event:event,started:now,recorded:recording))
        if recording {edit{$0.tracks[r].midi?.notes.append(event)};takes.insert(event.id);pendingTakes.insert(event.id)}
        if r<3 && p.enabled(r) {live[r]=now}
        if let voice=p.tracks[r].kitVoice,p.enabled(r) {
            strikePan(audio.mixer,Int32(voice),Float(v*p.tracks[r].volume),Int32(pitch-drumRoots[r]),0.25,Float(p.tracks[r].pan ?? 0),Int32(r))
        }else if p.tracks[r].patch>=0 && p.enabled(r) {
            keyBass(audio.mixer,bassToken(event.id),Float(hertz(pitch)),Float(v*p.tracks[r].volume),3600,Int32(p.tracks[r].patch))
            panBass(audio.mixer,bassToken(event.id),Float(p.tracks[r].pan ?? 0),Int32(r))
        }
        invalidate()
    }
    // Loom's kicks take turns between the two ends, so they are counted alone.
    func strikeSerial(_ r:Int,_ pitch:Int)->Int? {
        // Each snare or crash on Murmur leads to the next shape.
        if p.tracks[r].instrument==murmurID,[1,9].contains(p.tracks[r].effect(pitch)) {murmurTurns+=1;return murmurTurns%65536}
        if p.tracks[r].instrument==textID {return wordTurn(r,pitch)}
        guard p.tracks[r].instrument==loomID else{return nil}
        guard p.tracks[r].effect(pitch)==0 else{return 0}
        defer{loomKicks+=1}
        return loomKicks%65536
    }
    func release(_ key:String?=nil){
        guard held.contains(where:{key==nil || key==$0.key}) else{return}
        for h in held where (key==nil || h.key==key) && h.recorded {
            guard let r=p.tracks.firstIndex(where:{$0.midi?.id==h.lane}),
                  let i=p.tracks[r].midi?.notes.firstIndex(where:{$0.id==h.event.id}) else{continue}
            let end=positionOf(audio.mixer)
            let duration=end-h.event.start+(end<h.event.start ? p.cycle?.length ?? p.length:0)
            let actual=clamp(duration,0.03125,p.length)
            p.tracks[r].midi?.notes[i].duration=actual
        }
        for var h in held where key==nil || key==h.key {
            keyBass(audio.mixer,bassToken(h.event.id),0,0,h.recorded ? -1:0,0)
            if !h.recorded && p.tracks.contains(where:{$0.midi?.id==h.lane && $0.instrument>=6}) {
                h.released=now;tails.append(h)
            }
        }
        held.removeAll{key==nil || key==$0.key}
        sync()
    }
    func flashes()->[Int:[Pitch]] {
        var result=[Int:[Pitch]]()
        for hit in padFlashes {
            result[hit.row,default:[]].append(Pitch(id:strikeID(hit.serial),pitch:p.tracks[hit.row].drumPads ? drumRoots[hit.row]:60,
                                                        start:pos-(now-hit.start)*beatRate,duration:1,velocity:hit.velocity))
        }
        return result
    }
    // `ahead` is how many beats after this moment the picture is for.
    func liveParts(ahead:Double=0)->[UUID:[Pitch]] {
        var out=[UUID:[Pitch]]()
        for h in held+tails {
            var e=h.event
            e.start=pos-(now-h.started)*beatRate
            if h.source != nil || p.tracks.contains(where:{($0.instrument==8 || $0.visualFX) && $0.midi?.id==h.lane}){
                e.duration=max(0.001,((h.released ?? now)-h.started)*beatRate+(h.released==nil ? ahead:0))
            } else {e.duration=max(0.65,pos+ahead-e.start+0.15)}
            out[h.lane,default:[]].append(e)
        }
        return out
    }
    // Strike a written note on the stage while the transport is stopped. The
    // hit has an id of its own, so the page behind it stays as it was. Moving
    // the same note strikes again in place of the previous preview.
    func show(_ note:Pitch){
        let r=selected,tr=p.tracks[r]
        guard !playing,p.enabled(r),let id=tr.midi?.id,!(tr.instrument==8 && tr.bassSource==2) else{return}
        if r<3 && tr.instrument<6 {live[r]=now;display.pending=true;return}
        tails.removeAll{$0.source==note.id}
        if tr.visualFX && helixLiveStart==nil {helixLiveStart=now}
        strikes+=1
        // Kit lanes tune Supernova and Eventide around their original drum.
        let pitch=r<3 && (6...7).contains(tr.instrument) ? 60+note.pitch-drumRoots[r]:note.pitch
        let length=clamp(note.duration,tr.instrument<6 ? 0.65:0.1,2)
        tails.append(Held(lane:id,key:"note",event:Pitch(id:strikeID(strikes),pitch:pitch,start:pos,duration:length,velocity:note.velocity),
                          started:now,recorded:false,released:now+length*60/p.tempo,source:note.id,beat:note.start))
        display.pending=true
    }
    var placements:[UUID:Double] {
        Dictionary(tails.filter{$0.source != nil}.map{($0.event.id,$0.beat)}){$1}
    }
    override func keyUp(with event:NSEvent) {
        if typing?.lift(event)==true {return}
        if held.isEmpty{return}
        release("k\(event.keyCode)")
    }
}

extension Project {
    static func glassGarden()->Project {
        var p=Project.beat(2)
        p.name="Glass Garden";p.bars=4;p.version=2;p.glow=0.19
        for r in 0..<3 {
            let base=p.tracks[r].hits
            for bar in 1...3 {
                for (step,hit) in base {p.tracks[r].hits[16*bar+step]=hit}
            }
        }
        var chords=Part(input:1), sparks=Part(input:2)
        for (bar,root) in [60,57,62,59].enumerated(){
            for i in 0..<4 {
                let t=Double(bar*4+i)
                let pitch=root+[0,5,2,7][i]
                chords.notes.append(Pitch(pitch:pitch,start:t,duration:0.85,velocity:i%2==0 ? 0.97:0.68))
                chords.notes.append(Pitch(pitch:pitch+4,start:t,duration:0.55,velocity:0.82))
                sparks.notes.append(Pitch(pitch:pitch+12,start:t+0.25,duration:0.5,velocity:0.96))
                if i%2==1 {sparks.notes.append(Pitch(pitch:pitch+9,start:t+0.75,duration:0.25,velocity:0.7))}
            }
        }
        p.tracks.append(Track(name:"Aurora",color:3,instrument:2,volume:0.96,midi:chords))
        p.tracks.append(Track(name:"Sparks",color:5,instrument:4,volume:0.62,midi:sparks))
        return p
    }
}
