import Foundation

// Words stay with their notes through every edit of a block.
//
// `at` copies a block and changes only its place, so whatever it holds comes
// along by itself. `piece` cuts a part out of a block and gives it the words that
// its notes have there. All that moves, splits, joins or stretches blocks goes
// through these two.

// What a phrase comes apart into: one entry for each note.
struct Verse {
    let units:[WordUnit],entries:[(unit:Int,part:Int)]
    init(_ phrase:String?) {
        let all=wordUnits(phrase ?? "")
        units=all
        entries=all.enumerated().flatMap{u,w in w.parts.isEmpty ? [(u,-1)]:w.parts.indices.map{(u,$0)}}
    }
    var count:Int {entries.count}
    // The phrase for some of them in a row, as it was typed. `|` in front says
    // that the word began before.
    func phrase(_ range:Range<Int>)->String {
        let r=range.clamped(to:0..<count)
        var out=[String](),i=r.lowerBound
        while i<r.upperBound {
            let u=entries[i].unit,w=units[u],j=(i..<r.upperBound).last{entries[$0].unit==u}!
            out.append(j-i+1==max(1,w.parts.count) ? w.raw:(entries[i].part>0 ? "|":"")+w.parts[entries[i].part...entries[j].part].joined(separator:"|"))
            i=j+1
        }
        return out.joined(separator:" ")
    }
    // Phrases one after the other, each with the number of its notes. Notes that
    // have no word get `_`, so that what follows stays on its own notes. Words
    // that no note has claimed yet wait at the end, those of the last one first.
    static func joined(_ list:[(verse:Verse,notes:Int)])->String? {
        let last=list.lastIndex{$0.notes>0} ?? -1
        var text="",spare=[String](),owed=0
        func add(_ s:String,_ close:Bool=true) {
            if s.isEmpty {return}
            // A word that was cut between its syllables grows together again.
            text+=(text.isEmpty || close && s.hasPrefix("|") && !text.hasSuffix("_") ? "":" ")+s
        }
        for (i,(v,n)) in list.enumerated() {
            if v.count>0 && n>0 {
                for _ in 0..<owed {add("_")}
                add(v.phrase(0..<(i==last ? max(n,v.count):n)));owed=0
            }
            if v.count>n && i != last {spare.append(v.phrase(n..<v.count))}
            owed+=max(0,n-v.count)
        }
        for s in spare {add(s,false)}
        return text.isEmpty ? nil:text
    }
}
extension MIDIRegion {
    // The same block somewhere else or with another length.
    func at(_ start:Double,cycle:Double?=nil,length:Double?=nil)->MIDIRegion {
        var c=self
        c.start=start;c.cycle=cycle ?? c.cycle;c.length=length ?? c.length
        return c
    }
    // Stretched notes have left the grid they were quantized to.
    func stretched(_ start:Double,_ k:Double)->MIDIRegion {
        var c=at(start,cycle:cycle*k,length:length*k)
        c.quantize=nil
        return c
    }
    // The part of a block from a to b, its repeats written out. `notes` are those
    // of the lane. What no note has claimed yet goes along with the last part.
    func piece(_ a:Double,_ b:Double,_ notes:[Pitch])->MIDIRegion {
        var c=at(a,cycle:b-a,length:b-a)
        guard words != nil,repeats || a>start+1e-9 || b<end-1e-9 else{return c}
        let verse=Verse(words),own=WordLines.sorted(notes.filter{$0.start>=start && $0.start<sourceEnd}).map{$0.start-start}
        var out=[(verse:Verse,notes:Int)](),spare=own.isEmpty ? a<=start+1e-9:b>=end-1e-9
        for lap in stride(from:start,to:end-1e-8,by:cycle) {
            let mine=own.indices.filter{let t=own[$0]+lap;return t>=a && t<b && t<end}
            guard let i=mine.first else{continue}
            let rest=spare && lap+cycle>=end-1e-8 && i+mine.count==own.count
            out.append((Verse(verse.phrase(i..<max(i+mine.count,rest ? verse.count:0))),mine.count))
            if rest {spare=false}
        }
        if spare,verse.count>own.count {out.append((Verse(verse.phrase(own.count..<verse.count)),0))}
        c.words=Verse.joined(out)
        return c
    }
    // What is left to say once the notes from a to b are gone.
    func without(_ a:Double,_ b:Double,_ notes:[Pitch])->String? {
        guard words != nil,start<b,end>a else{return words}
        let sides=[(start,min(a,end)),(max(b,start),end)].filter{$0.1>$0.0+1e-9}
        return Verse.joined(sides.map{x,y in (Verse(piece(x,y,notes).words),notes.filter{$0.start>=x && $0.start<y}.count)})
    }
}
extension Part {
    // Every time a loop comes round as a block of its own, with the same words.
    var laps:[MIDIRegion]? {
        regions?.flatMap{c -> [MIDIRegion] in
            guard c.repeats else{return [c]}
            return stride(from:c.start,to:c.end-1e-8,by:c.cycle).map{let n=min(c.cycle,c.end-$0);return c.at($0,cycle:n,length:n)}
        }
    }
    // Blocks that follow each other turn into one, and every word keeps its note.
    mutating func join(_ list:[MIDIRegion])->MIDIRegion? {
        let starts=Set(list.map(\.start))
        for c in list {unlink(c)}
        let parts=(regions ?? []).filter{starts.contains($0.start)}
        guard parts.count>1,let a=parts.first,let b=parts.last else{return nil}
        var one=a.at(a.start,cycle:b.end-a.start,length:b.end-a.start)
        if parts.contains(where:{$0.quantize != a.quantize}) {one.quantize=nil}
        one.words=Verse.joined(parts.map{c in (Verse(c.words),notes.filter{c.contains($0.start)}.count)})
        regions=((regions ?? []).filter{$0.end<=a.start || $0.start>=b.end}+[one]).sorted{$0.start<$1.start}
        return one
    }
    // Sends every note where `way` says, for copies that answer or run backwards.
    // The blocks are drawn anew around them, and each note says what it said.
    mutating func scatter(_ limit:Double,_ way:(Pitch)->[Pitch]) {
        let all=performedNotes(true),blocks=(laps ?? []).filter{$0.words != nil}
        guard !blocks.isEmpty else{notes=all.flatMap(way);regions=nil;return}
        var out=[(note:Pitch,word:Int,part:Int,text:String)]()
        for (i,c) in blocks.enumerated() {
            let verse=Verse(c.words)
            for (k,n) in WordLines.sorted(all.filter{c.contains($0.start)}).enumerated() {
                var word = -1,part = -1,text="_"
                if k<verse.count,verse.entries[k].part>=0 {
                    (word,part)=verse.entries[k]
                    text=verse.units[word].parts.count==1 ? verse.units[word].raw:verse.units[word].parts[part]
                    word+=i<<20
                }
                out+=way(n).map{($0,word,part,text)}
            }
        }
        out+=all.filter{n in !blocks.contains{$0.contains(n.start)}}.flatMap(way).map{($0,-1,-1,"_")}
        out.sort{$0.note.start<$1.note.start || ($0.note.start==$1.note.start && $0.note.pitch>$1.note.pitch)}
        notes=out.map(\.note)
        regions=Part(notes:notes).phrases(limit).map{c in
            var c=c,text="",last:(word:Int,part:Int)?
            for n in out where c.contains(n.note.start) {
                // Syllables that still follow each other stay one word.
                let joins=n.part>0 && last?.word==n.word && last?.part==n.part-1
                text+=(text.isEmpty ? "":joins ? "|":" ")+n.text;last=(n.word,n.part)
            }
            while text=="_" || text.hasSuffix(" _") {text=String(text.dropLast(2))}
            c.words=text.isEmpty ? nil:text
            return c
        }
    }
}
