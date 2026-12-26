import Foundation

// Which word each note says.
//
// A block holds a phrase. Its notes take the words in turn, from left to right
// and from top to bottom in a chord. Nothing goes round again: a note past the
// last word stays silent, and words past the last note wait. A word can only
// move within its own block, whatever happens to other blocks.

// Spaces part the words. `|` parts a word into syllables that build up, each on
// a note of its own. `!so much!` is several words on one note, and `_` is a note
// without a word.
struct WordUnit:Equatable {
    var parts:[String],raw:String
    var text:String {parts.joined()}
}
func wordUnits(_ phrase:String)->[WordUnit] {
    let tokens=phrase.split(whereSeparator:\.isWhitespace).map(String.init)
    var out=[WordUnit](),i=0
    while i<tokens.count {
        var token=tokens[i],last=i
        if token.hasPrefix("!"),let j=(i..<tokens.count).first(where:{tokens[$0].hasSuffix("!") && ($0>i || token.count>2)}) {
            token=String(tokens[i...j].joined(separator:" ").dropFirst().dropLast());last=j
        }
        let parts=token=="_" ? []:token.split(separator:"|").map(String.init)
        if token=="_" || !parts.isEmpty {out.append(WordUnit(parts:parts,raw:tokens[i...last].joined(separator:" ")))}
        i=last+1
    }
    return out
}

// One word, or one syllable of it, on the stage.
struct Spoken {
    let note:Pitch,pad:Int,text:String,part:Range<Int>,unit:Int,seed:Int
    var start:Double
    // When it begins to leave, and whether another word takes its place then.
    var until:Double,cut=false
    // A chord shares the stage out in rows.
    var row=0,rows=1
    // For phrases that stay together: who else is in it.
    unowned var block:WordBlock?
    func seat(_ look:WordLook,_ gap:Double,_ size:Double)->Seat {
        if look.layout != .one,let block,let s=block.seat(unit,gap) {
            return Seat(x:s.x*size,y:s.y*size,w:s.w*size,h:s.h*size,turn:s.turn,whole:false)
        }
        let k=look.size*size,h=1.3/Double(rows)
        return Seat(x:0,y:rows==1 ? 0:(Double(rows-1)/2-Double(row))*1.86/Double(rows)*size,w:min(1.98,1.84*k),h:min(1.9,(rows==1 ? h:h*1.15)*k),whole:rows==1)
    }
}

// A block with its phrase and the notes it has for it.
final class WordBlock {
    let region:MIDIRegion,notes:ArraySlice<Pitch>
    private let track:Track,next:Double?,gate=NSLock()
    private var said:[Spoken]?,seats:(gap:Double,all:[Int:Seat])?
    init(_ region:MIDIRegion,_ notes:ArraySlice<Pitch>,_ track:Track,_ next:Double?) {
        self.region=region;self.notes=notes;self.track=track;self.next=next
    }
    // One entry for each word or syllable, in order. A silent one has no part.
    private lazy var verse=Verse(region.words)
    var count:Int {gate.withLock{verse.count}}
    func word(_ k:Int,_ note:Pitch,_ start:Double,_ until:Double)->Spoken? {
        gate.withLock{make(k,note,start,until)}
    }
    private func make(_ k:Int,_ note:Pitch,_ start:Double,_ until:Double)->Spoken? {
        guard verse.entries.indices.contains(k),verse.entries[k].part>=0 else{return nil}
        let (u,part)=verse.entries[k],w=verse.units[u],pad=track.effect(note.pitch)
        guard pad<12 else{return nil}
        let from=w.parts[..<part].reduce(0){$0+$1.count}
        return Spoken(note:note,pad:pad,text:w.text,part:from..<from+w.parts[part].count,unit:u,seed:Int(region.start.rounded())*7+u,start:start,until:until,block:self)
    }
    // Everything the block says, with the time each word has. Worked out when the
    // block first comes near the playhead.
    var spoken:[Spoken] {
        gate.withLock {
            if let said {return said}
            var list=[Spoken]()
            for (k,n) in notes.enumerated() {if let s=make(k,n,n.start,max(n.end,n.start+0.5)) {list.append(s)}}
            settle(&list,next)
            // Words that stand together leave together, with their block, or for
            // the first word of the next one.
            let last=max(region.end,list.map(\.note.end).max() ?? 0),end=min(last,next ?? last)
            for i in list.indices where track.wordLook(list[i].pad).layout != .one {list[i].until=end;list[i].cut=next.map{$0<last+0.05} ?? false}
            said=list
            return list
        }
    }
    private func settle(_ list:inout [Spoken],_ next:Double?) {
        func alone(_ s:Spoken)->Bool {track.wordLook(s.pad).layout == .one}
        // Syllables wait for the end of their word.
        for i in list.indices.dropLast().reversed() where list[i+1].unit==list[i].unit {list[i].until=max(list[i].until,list[i+1].until)}
        var i=0
        while i<list.count {
            var j=i+1
            while j<list.count && list[j].start<list[i].start+0.06 {j+=1}
            let chord=(i..<j).filter{alone(list[$0])},units=Array(Set(chord.map{list[$0].unit})).sorted()
            for k in chord {list[k].row=units.firstIndex(of:list[k].unit)!;list[k].rows=units.count}
            // A word makes way for the next one, unless it is held well into it.
            for k in chord {
                let after=list[j...].first{alone($0) && $0.unit != list[k].unit}?.start ?? next
                guard let after,after>list[k].start+0.06 else{continue}
                let last=list.last{$0.unit==list[k].unit}!.note
                if list[k].until>after-0.05,last.end-after<max(0.35,0.3*last.duration) {list[k].until=after;list[k].cut=true}
            }
            i=j
        }
    }
    // The place of a word among those of its phrase that stand together.
    func seat(_ unit:Int,_ gap:Double)->Seat? {
        let list=spoken
        return gate.withLock {
            if let seats,seats.gap==gap {return seats.all[unit]}
            var all=[Int:Seat]()
            for layout in WordLayout.allCases where layout != .one {
                var words=[(unit:Int,look:WordLook,text:String)]()
                for s in list where words.last?.unit != s.unit {
                    let look=track.wordLook(s.pad)
                    if look.layout==layout {words.append((s.unit,look,s.text))}
                }
                for (w,s) in zip(words,layout.seats(words.map{($0.look,$0.text)},gap,Int(region.start))) {all[w.unit]=s}
            }
            seats=(gap,all)
            return all[unit]
        }
    }
}

// The words of one lane.
final class WordLines {
    let blocks:[WordBlock]
    private let track:Track,notes:Notes,lap:Double?,bars:Bars
    private init(_ player:Player,_ lap:Double?) {
        track=player.track;notes=player.notes;self.lap=lap
        let regions=(track.midi?.regions ?? []).filter{$0.words?.isEmpty==false}
        var list=[WordBlock]()
        if !regions.isEmpty {
            let all=Self.sorted(notes.all)
            // Blocks never overlap, so one walk along the lane files every note.
            var i=0,cuts=[Range<Int>]()
            for r in regions {
                while i<all.count && all[i].start<r.start {i+=1}
                let from=i
                while i<all.count && all[i].start<r.end {i+=1}
                cuts.append(from..<i)
            }
            for (k,r) in regions.enumerated() {
                let after=cuts[(k+1)...].first{!$0.isEmpty}.map{all[$0.lowerBound].start} ?? lap.flatMap{l in cuts.first{!$0.isEmpty}.map{all[$0.lowerBound].start+l}}
                list.append(WordBlock(r,all[cuts[k]],track,after))
            }
        }
        blocks=list
        bars=Bars(list.map{b in (b.region.start,max(b.region.end,b.notes.map(\.end).max() ?? 0))})
    }
    static func sorted(_ notes:[Pitch])->[Pitch] {
        func before(_ a:Pitch,_ b:Pitch)->Bool {a.start<b.start || (a.start==b.start && a.pitch>b.pitch)}
        for i in notes.indices.dropFirst() where before(notes[i],notes[i-1]) {return notes.sorted(by:before)}
        return notes
    }
    // An edit leaves most lanes as they were, and what they say as well.
    private static let known=Lasting<UUID,WordLines>()
    static func of(_ player:Player,_ lap:Double?)->WordLines {
        guard let id=player.track.midi?.id else{return WordLines(player,lap)}
        return known.keep(id){old in old.flatMap{$0.fits(player,lap) ? $0:nil} ?? WordLines(player,lap)}
    }
    private func fits(_ p:Player,_ lap:Double?)->Bool {
        notes===p.notes && lap==self.lap && track.styles==p.track.styles && track.shapeMap==p.track.shapeMap && track.midi?.regions==p.track.midi?.regions
    }

    struct Showing {var said:Spoken,age:Double,gone:Double,older:Double,born:Double,last=true}
    static let fade=0.24
    // What is on stage at beat t, the oldest first.
    func near(_ t:Double,_ lap:Double?)->[Showing] {
        var out=[Showing]()
        func look(_ s:Spoken,_ others:ArraySlice<Spoken>=[]) {
            for clock in lap.map({[t,t+$0]}) ?? [t] {
                let age=clock-s.start
                // What stands after the end of the song never plays.
                guard age>=0,s.start<(lap ?? .infinity) else{continue}
                // Whoever makes way is gone when the next one lands.
                let from=s.cut ? max(s.start+(s.until-s.start)*0.6,s.until-Self.fade*0.8):s.until,gone=(clock-from)/(s.cut ? s.until-from:Self.fade)
                guard gone<1 else{continue}
                // Newer words of the phrase, and the other syllables of this one.
                let next=others.first{$0.unit>s.unit}.map{max(0,clock-$0.start)} ?? 0
                let word=others.filter{$0.unit==s.unit && $0.pad==s.pad && $0.start<=clock}
                out.append(Showing(said:s,age:age,gone:max(0,gone),older:next,born:clock-(word.first?.start ?? s.start),last:!word.contains{$0.start>s.start}))
            }
        }
        guard !blocks.isEmpty else{
            // Nobody has written anything yet: every note says what its style is.
            for n in notes.near(t,back:0.6,lap:lap) {
                if let s=name(n) {look(s)}
            }
            return out
        }
        for i in bars.near(t,back:0.6,lap:lap) {
            let all=blocks[i].spoken
            // The syllables of a word follow each other, so they are close by.
            for (k,s) in all.enumerated() {look(s,all[max(0,k-8)..<min(all.count,k+9)])}
        }
        // The end of the last round is still leaving when the song begins again.
        return out.sorted{$0.age>$1.age}
    }
    func name(_ n:Pitch)->Spoken? {
        let pad=track.effect(n.pitch)
        guard pad<12 else{return nil}
        return Spoken(note:n,pad:pad,text:textNames[pad],part:0..<textNames[pad].count,unit:0,seed:pad,start:n.start,until:max(n.end,n.start+0.5))
    }
    // The block whose words are next at this beat: the one there, else the last
    // one before it, else the first.
    func block(_ t:Double)->WordBlock? {blocks.last{$0.region.start<=t+1e-6} ?? blocks.first}
    // What the pads say. Each strike carries the number of its word.
    func live(_ played:[Pitch],_ t:Double,_ placed:[UUID:Double],_ lane:Track,_ still:Bool)->[Showing] {
        var out=[Showing]()
        for (i,n) in played.enumerated() {
            var said:Spoken?
            if blocks.isEmpty {said=name(n)}
            else if let k=place(n,placed[n.id]) {said=blocks[k.block].word(k.entry,n,n.start,max(n.end,n.start+0.5))}
            else if placed[n.id]==nil,notes.place(n.id)==nil,let b=block(still ? t:n.start),b.count>0 {
                let u=n.id.uuid
                said=b.word((Int(u.14)*256+Int(u.15))%b.count,n,n.start,max(n.end,n.start+0.5))
            }
            guard let s=said else{continue}
            // One word at a time: a new strike sends the one before it away,
            // unless that is still held.
            let after=played[(i+1)...].first{$0.start>n.start+0.06}?.start
            var until=s.until
            if let after,n.end<t-0.02 {until=min(until,after)}
            let gone=(t-until)/Self.fade
            guard gone<1 else{continue}
            // The word stands as far as it has been played, and so does a phrase
            // whose words stay together.
            let layout=lane.wordLook(s.pad).layout,spoken=s.block?.spoken ?? []
            let before=spoken.filter{$0.unit==s.unit ? $0.part.lowerBound<s.part.lowerBound:layout != .one && $0.unit<s.unit && lane.wordLook($0.pad).layout==layout}
            if layout != .one || !before.isEmpty,played.last?.id != n.id {continue}
            let age=max(0,t-n.start)
            for o in before {out.append(Showing(said:o,age:age+4,gone:max(0,gone),older:o.unit==s.unit ? 0:age,born:age+4,last:o.unit != s.unit || o.pad != s.pad))}
            out.append(Showing(said:s,age:age,gone:max(0,gone),older:0,born:before.contains{$0.unit==s.unit && $0.pad==s.pad} ? age+4:age))
        }
        return out
    }
    // Where a note that is written stands among the words: its own, or the one
    // it previews, which began at `beat`.
    private func place(_ n:Pitch,_ beat:Double?)->(block:Int,entry:Int)? {
        let from=beat ?? n.start
        guard beat != nil || notes.place(n.id) != nil else{return nil}
        for (i,b) in blocks.enumerated() where beat != nil ? b.region.contains(from):b.notes.contains(where:{$0.id==n.id}) {
            for (k,m) in b.notes.enumerated() where beat != nil ? m.pitch==n.pitch && abs(m.start-from)<1e-6:m.id==n.id {return (i,k)}
        }
        return nil
    }
}

extension WordLayout {
    // Places for the words of a phrase, as large as they fit together.
    func seats(_ words:[(look:WordLook,text:String)],_ gap:Double,_ seed:Int)->[Seat] {
        guard !words.isEmpty else{return []}
        // How wide each word is for a capital of height 1.
        let wide=words.map{w -> Double in
            if w.look.scraps {return Double(w.text.count)*0.92}
            let set=TypeCase.shared.word(w.look.caps ? w.text.uppercased():w.text,w.look.face)
            return set.width(max(-0.06,w.look.track+(gap-1)*0.12))/set.tall*w.look.size
        }
        let n=words.count,room=0.42+0.10*gap+(words.map(\.look.track).max() ?? 0)*3.4
        // Every way to part the words into this many lines, by the widest line.
        func lines(_ count:Int)->[Range<Int>] {
            func parts(_ limit:Double)->[Range<Int>] {
                var out=[Range<Int>](),from=0,x=0.0
                for i in 0..<n {
                    let w=wide[i]+(i>from ? room:0)
                    if i>from && x+w>limit {out.append(from..<i);from=i;x=wide[i]}else{x+=w}
                }
                return out+[from..<n]
            }
            var lo=wide.max()!,hi=wide.reduce(0,+)+room*Double(n)
            for _ in 0..<24 {let m=(lo+hi)/2;if parts(m).count<=count {hi=m}else{lo=m}}
            return parts(hi)
        }
        func length(_ r:Range<Int>)->Double {r.reduce(0){$0+wide[$1]}+room*Double(r.count-1)}
        switch self {
        case .one:return words.map{_ in Seat()}
        case .line:
            // Few lines, unless more of them make the type much larger.
            // Typed lines begin at the left and leave room for the cursor.
            let left=words[0].look.face.contains("Typewriter") || words[0].look.face.contains("Mono")
            let most=words.map(\.look.most).max()!,lead=1.55+0.25*(gap-1)
            var best:(size:Double,rows:[Range<Int>])=(0,[0..<n])
            for count in 1...min(n,9) {
                let rows=lines(count),size=min(most,(left ? 1.56:1.72)/rows.map(length).max()!,1.72/(Double(rows.count-1)*lead+1))
                if size>best.size*1.3 {best=(size,rows)}
            }
            let (size,rows)=best,wideMost=rows.map(length).max()!*size
            return rows.enumerated().flatMap{k,r -> [Seat] in
                var x=left ? -wideMost/2:-length(r)*size/2
                let y=(Double(rows.count-1)/2-Double(k))*lead*size
                return r.map{i in
                    let w=wide[i]*size;defer{x+=w+room*size}
                    return Seat(x:x+w/2,y:y,w:w,h:size*words[i].look.size*1.001,whole:false)
                }
            }
        case .stack:
            // Lines of one width. The way that comes closest to filling the stage.
            let width=1.86,between=0.035+0.035*gap
            func heights(_ rows:[Range<Int>])->[Double] {rows.map{width/length($0)}}
            var best=(miss:Double.infinity,rows:[0..<n])
            if n<=11 {
                for way in 0..<(1<<(n-1)) {
                    var rows=[Range<Int>](),from=0
                    for i in 1..<n where way>>(i-1)&1==1 {rows.append(from..<i);from=i}
                    rows.append(from..<n)
                    let all=heights(rows).reduce(0,+)+between*Double(rows.count-1),miss=abs(log(all/1.86))
                    if miss<best.miss {best=(miss,rows)}
                }
            }else{
                for count in 1...min(n,12) {
                    let rows=lines(count),all=heights(rows).reduce(0,+)+between*Double(rows.count-1),miss=abs(log(all/1.86))
                    if miss<best.miss {best=(miss,rows)}
                }
            }
            let rows=best.rows,high=heights(rows),all=high.reduce(0,+)+between*Double(rows.count-1),fit=min(1,1.86/all)
            var y=all*fit/2
            return zip(rows,high).flatMap{r,h -> [Seat] in
                var x = -width*fit/2
                defer{y-=(h+between)*fit}
                return r.map{i in
                    let w=wide[i]*h*fit;defer{x+=w+room*h*fit}
                    return Seat(x:x+w/2,y:y-h*fit/2,w:w,h:h*fit*1.001,whole:false)
                }
            }
        case .scatter:
            // A cell each, shaken a little. Long words get theirs in full width.
            let across=n<3 ? 1:n<9 ? 2:3,down=(n+across-1)/across
            func roll(_ a:Int,_ b:Int)->Double {let x=sin(Double(a*127+b*311+seed*74)+0.5)*43758.5453;return x-floor(x)}
            let order=(0..<n).sorted{roll($0,1)<roll($1,1)}
            return (0..<n).map{i in
                let k=order.firstIndex(of:i)!,cw=1.86/Double(across),ch=1.86/Double(down),big=0.72+0.28*roll(i,2)
                let w=cw*0.92*big,h=min(ch*0.62,w/wide[i])
                let slackX=max(0,cw*0.96-min(w,h*wide[i])),slackY=max(0,ch*0.92-h)
                return Seat(x:-0.93+cw*(Double(k%across)+0.5)+(roll(i,3)-0.5)*slackX,y:0.93-ch*(Double(k/across)+0.5)+(roll(i,4)-0.5)*slackY*0.8,w:w,h:h,turn:(roll(i,5)-0.5)*0.22,whole:false)
            }
        }
    }
}
