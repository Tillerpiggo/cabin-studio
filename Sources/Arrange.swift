import AppKit

struct BarSlice {
    var automation=[[String:[Int:Double]]]()
    var parts=[UUID:[Pitch]](),blocks=[UUID:[MIDIRegion]]()
    var hits:[[Int:Hit]], keys:[[Int:Double]]
    init(_ p:Project,_ b:Int){
        let start=b*16
        func slice<T>(_ values:[Int:T])->[Int:T]{
            var out=[Int:T]()
            for i in 0..<16 {out[i]=values[start+i]}
            return out
        }
        for track in p.tracks {
            if let m=track.midi {parts[m.id]=m.performedNotes().filter{Int($0.start/4)==b}.map{$0.shifted(-Double(b*4))}}
            // On a Text track a bar takes its words along, in a block of its own.
            if track.instrument==textID,let m=track.midi {blocks[m.id]=m.cut(Double(b*4),Double(b*4+4)).map{$0.at($0.start-Double(b*4))}}
        }
        hits=p.tracks.map{slice($0.hits)}
        keys=p.tracks.map{slice($0.envelope)}
        automation=p.tracks.map{($0.curves ?? [:]).mapValues{slice($0)}}
    }
    func paste(_ q:inout Project,_ b:Int,only:Int?=nil,offset:Int=0) {
        for r in q.tracks.indices where only==nil || only==r {
            if let id=q.tracks[r].midi?.id,let events=parts[id] {
                if only==nil,let clips=blocks[id],!clips.isEmpty || q.tracks[r].midi?.regions != nil {
                    q.tracks[r].midi?.clear(Double(b*4),Double(b*4+4))
                    let all=(q.tracks[r].midi?.regions ?? [])+clips.map{$0.at($0.start+Double(b*4))}
                    q.tracks[r].midi?.regions=all.sorted{$0.start<$1.start}
                }else{q.tracks[r].midi?.prepareBar(b)}
                q.tracks[r].midi?.notes.removeAll{Int($0.start/4)==b}
                for note in events {
                    let time=(note.start+Double(offset)/4+4).truncatingRemainder(dividingBy:4)+Double(b*4)
                    if time<q.length {q.tracks[r].midi?.notes.append(note.shifted(time-note.start))}
                }
            }
            guard r<keys.count else{continue}
            for i in 0..<16 {
                let k=b*16+(i+offset+16)%16
                if Double(k)/4>=q.length {continue}
                q.tracks[r].hits[k]=hits[r][i]
                q.tracks[r].envelope[k]=keys[r][i]
                for (name,curve) in automation[r] {q.tracks[r].setPoint(name,k,curve[i])}
            }
        }
    }
}
extension Editor {
    func copyBar(){
        clipboard=BarSlice(p,bar)
        message("Copied bar \(bar+1) with automation")
    }
    func pasteBar(){
        guard let clip=clipboard else{message("Copy a bar first");return}
        let b=bar
        edit{clip.paste(&$0,b)}
    }
    func nudge(_ offset:Int){
        let b=bar,part=BarSlice(p,b),r=selected
        edit{part.paste(&$0,b,only:r,offset:offset)}
    }
    func deleteBar(){
        guard !p.score,p.bars>1 else {message("Keep at least one bar. The mapped song has a fixed length.");return}
        let b=bar
        edit{q in
            for r in q.tracks.indices {
                if var part=q.tracks[r].midi {
                    part.prepareBar(b,delete:true)
                    part.notes.removeAll{Int($0.start/4)==b}
                    for j in part.notes.indices where part.notes[j].start>=Double((b+1)*4) {part.notes[j].start-=4}
                    q.tracks[r].midi=part
                }
                for i in (b*16)..<(q.bars*16){
                    q.tracks[r].hits[i]=q.tracks[r].hits[i+16]
                    q.tracks[r].envelope[i]=q.tracks[r].envelope[i+16]
                    for name in (q.tracks[r].curves ?? [:]).keys {
                        let next=q.tracks[r].points(name)[i+16]
                        q.tracks[r].setPoint(name,i,next)
                    }
                }
            }
            q.bars-=1
        }
        seek(Double(min(b,p.bars-1)*4))
    }
    func analyze(){
        guard let clip=audio.clip else{message("Import a backing track before analyzing it.");return}
        let alert=NSAlert()
        alert.messageText="Build three visual lanes from the audio?"
        alert.informativeText="This replaces only the three original drum lanes with estimated low, mid and high attacks snapped to sixteenths at \(Int(p.tempo)) BPM. Undo restores the previous score."
        alert.addButton(withTitle:"Map Attacks");alert.addButton(withTitle:"Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else{return}
        let lanes=clip.mapAttacks(p.tempo,p.length)
        edit{q in
            q.addDrums()
            for r in 0..<3 {q.tracks[r].loadDrums(r,lanes[r],q.length)}
            q.kit=0
        }
        message("Mapped \(scene.notes.count) attacks across three lanes  ·  ⌘Z to restore")
    }
}
extension Clip {
    // Two one-pole crossovers and a fast/slow envelope pair per band.
    // Snap attack maxima, not sustain, to the nearest grid line.
    func mapAttacks(_ tempo:Double,_ length:Double)->[[Int:Hit]] {
        let steps=Int(ceil(length*4)), hop=Int(rate*0.01)
        let n=min(samples.count/2,Int(length*60/tempo*rate))
        var scores=Array(repeating:[Double](repeating:0,count:steps),count:3)
        var avg=[0.0,0,0],prev=avg
        let a=1-exp(-tau*155/rate),b=1-exp(-tau*3400/rate)
        var low=0.0,body=0.0
        for start in stride(from:0,to:n,by:hop) {
            var bass=0.0,mid=0.0,high=0.0
            let end=min(start+hop,n)
            for j in start..<end {
                let x=Double(samples[j*2]+samples[j*2+1])*0.5
                low+=a*(x-low);body+=b*(x-body)
                bass+=low*low;mid+=(body-low)*(body-low);high+=(x-body)*(x-body)
            }
            let k=min(steps-1,Int((Double(start)*tempo/(rate*15)).rounded()))
            let bands=[bass,mid,high]
            for r in 0..<3 {
                let amp=sqrt(bands[r]/Double(hop))
                let novelty=max(0,amp-0.74*prev[r]-0.28*avg[r])
                scores[r][k]=max(scores[r][k],novelty*sqrt(amp/(0.012+avg[r])))
                prev[r]=amp;avg[r]+=0.055*(amp-avg[r])
            }
        }
        var result=Array(repeating:[Int:Hit](),count:3)
        for r in 0..<3 {
            let values=scores[r],sorted=values.sorted()
            let scale=max(0.003,sorted[Int(Double(steps)*0.96)])
            var last = -32
            for i in 0..<steps {
                let region=values[max(0,i-8)...min(steps-1,i+8)]
                let mean=region.reduce(0,+)/Double(region.count)
                let threshold=max(scale*0.16,mean*[1.24,1.42,1.05][r])
                guard values[i]>threshold,i-last >= [2,2,1][r] else{continue}
                if r != 2 && i+1<steps && values[i+1]>values[i] {continue}
                result[r][i]=Hit(v:clamp(sqrt(values[i]/scale),0.27,1))
                last=i
            }
        }
        return result
    }
}
