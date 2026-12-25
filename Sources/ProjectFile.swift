import Foundation

// Projects to and from files. In a large song nearly all of a file is notes,
// so those are taken out and go to all cores (NoteFile.cpp), and Foundation
// does the rest. When anything looks unusual it does the whole file. So what
// is read, what is refused and the messages are always its own.
extension Project {
    static func read(_ url:URL)throws->Project {try read(Data(contentsOf:url))}
    static func read(_ data:Data)throws->Project {
        if data.count>32768,let p=quickly(data) {return p}
        return try JSONDecoder().decode(Project.self,from:data)
    }
    func write(_ url:URL)throws {try text().write(to:url,options:.atomic)}
    func text()throws->Data {
        if tracks.indices.reduce(0,{$0+(tracks[$1].midi?.notes.count ?? 0)})>300,let data=quickText() {return data}
        return try JSONEncoder().encode(self)
    }

    static func quickly(_ data:Data)->Project? {
        NoteForm.known ? data.withUnsafeBytes{read(notes:$0)}:nil
    }
    private static func read(notes raw:UnsafeRawBufferPointer)->Project? {
        guard let text=raw.bindMemory(to:CChar.self).baseAddress,let spans=spans(text,raw.count) else{return nil}
        // Long lists are cut between two notes, so that the cores share them.
        var parts=[Piece]()
        for (k,s) in spans.enumerated() where s.begin<s.end {
            var a=s.begin
            while a<s.end {
                var b=s.end
                if b-a>98304,let cut=memmem(text+a+65536,b-a-65536,"},{",3) {b=UnsafeRawPointer(cut)-UnsafeRawPointer(text)+1}
                parts.append(Piece(span:k,from:a,end:b));a=b+1
            }
        }
        defer{for part in parts {part.notes?.deallocate()}}
        each(&parts){part in
            let size=part.end-part.from,room=size/70+1
            let notes=UnsafeMutablePointer<FileNote>.allocate(capacity:room)
            part.notes=notes;part.count=readNotes(text+part.from,size,notes,room)
        }
        guard parts.allSatisfy({$0.count>0}) else{return nil}

        var rest=Data(),from=0
        for s in spans {rest.append(contentsOf:raw[from..<s.begin]);from=s.end}
        rest.append(contentsOf:raw[from...])
        guard var p=try? JSONDecoder().decode(Project.self,from:rest) else{return nil}
        for s in spans {guard p.tracks.indices.contains(s.track),p.tracks[s.track].midi != nil else{return nil}}

        var lists=spans.map{_ in [Pitch]()},of=spans.map{_ in [Piece]()}
        for part in parts {of[part.span].append(part)}
        each(&lists){list,k in
            list=[Pitch](unsafeUninitializedCapacity:of[k].reduce(0){$0+$1.count}){out,n in
                for part in of[k] {for j in 0..<part.count {(out.baseAddress!+n).initialize(to:Pitch(part.notes![j]));n+=1}}
            }
        }
        for (k,s) in spans.enumerated() where !lists[k].isEmpty {p.tracks[s.track].midi!.notes=lists[k]}
        return p
    }

    func quickText()->Data? {
        guard NoteForm.known else{return nil}
        var bare=self
        for i in tracks.indices where tracks[i].midi != nil {bare.tracks[i].midi!.notes=[]}
        guard let rest=try? JSONEncoder().encode(bare) else{return nil}
        return rest.withUnsafeBytes{fill($0)}
    }
    // Puts the notes into the text of a project without them.
    private func fill(_ rest:UnsafeRawBufferPointer)->Data? {
        guard let base=rest.baseAddress,let spans=Project.spans(base.assumingMemoryBound(to:CChar.self),rest.count),
              spans.map(\.track)==tracks.indices.filter({tracks[$0].midi != nil}) else{return nil}
        let size=1024
        var parts=[Piece]()
        for (k,s) in spans.enumerated() {
            let n=tracks[s.track].midi!.notes.count
            for a in stride(from:0,to:n,by:size) {parts.append(Piece(span:k,from:a,end:min(n,a+size)))}
        }
        defer{for part in parts {part.text?.deallocate()}}
        each(&parts){part in
            let n=part.end-part.from,room=n*480+700
            let text=UnsafeMutablePointer<CChar>.allocate(capacity:room)
            part.text=text
            tracks[spans[part.span].track].midi!.notes.withUnsafeBufferPointer{notes in
                let list=notes[part.from..<part.end].map{FileNote($0)}
                part.count=writeNotes(list,n,NoteForm.samples,text,room)
            }
        }
        guard parts.allSatisfy({$0.count>0}) else{return nil}

        // Everything in its place: a piece of the rest, then a lane's notes.
        var copies=[(from:UnsafeRawPointer,count:Int,at:Int)](),total=0,from=0,i=0
        func add(_ p:UnsafeRawPointer,_ n:Int) {copies.append((p,n,total));total+=n}
        let comma=UnsafeMutablePointer<CChar>.allocate(capacity:1);defer{comma.deallocate()}
        comma.pointee=44
        for (k,s) in spans.enumerated() {
            add(base+from,s.begin-from);from=s.begin
            while i<parts.count,parts[i].span==k {
                if parts[i].from>0 {add(comma,1)}
                add(parts[i].text!,parts[i].count);i+=1
            }
        }
        add(base+from,rest.count-from)
        guard let all=malloc(total) else{return nil}
        DispatchQueue.concurrentPerform(iterations:(copies.count+63)/64){j in
            for c in copies[j*64..<min(copies.count,j*64+64)] {memcpy(all+c.at,c.from,c.count)}
        }
        return Data(bytesNoCopy:all,count:total,deallocator:.free)
    }
    // Where the notes of each track stand in a text.
    private static func spans(_ text:UnsafePointer<CChar>,_ size:Int)->[NoteSpan]? {
        var n = -1
        let spans=[NoteSpan](unsafeUninitializedCapacity:16384){out,count in
            n=noteSpans(text,size,out.baseAddress!,out.count);count=max(0,n)
        }
        return n<0 ? nil:spans
    }
}
// Some notes of one list, as text and as notes.
private struct Piece {
    var span:Int,from:Int,end:Int,count=0
    var notes:UnsafeMutablePointer<FileNote>?,text:UnsafeMutablePointer<CChar>?
}
// Changes every element of an array on all cores.
private func each<T>(_ list:inout [T],_ change:(inout T,Int)->Void) {
    let n=list.count
    list.withUnsafeMutableBufferPointer{p in
        guard let base=p.baseAddress else{return}
        DispatchQueue.concurrentPerform(iterations:n){change(&base[$0],$0)}
    }
}
private func each<T>(_ list:inout [T],_ change:(inout T)->Void) {each(&list){x,_ in change(&x)}}
enum NoteForm {
    // Notes as Foundation writes them: plain, calibrated, with a feel, both.
    static let samples:[UnsafePointer<CChar>?]=(0..<4).map{k in
        let note=Pitch(id:UUID(uuid:(0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0)),pitch:1,start:2,duration:3,velocity:4,
                       calibration:k&1==1 ? Hit(v:5,originalD:6,peak:7,weight:8):nil,feel:k&2==2 ? 9:nil)
        guard let data=try? JSONEncoder().encode(note) else{return nil}
        return UnsafePointer(strdup(String(decoding:data,as:UTF8.self)))
    }
    // A note that has learned to store something new must not lose it here.
    static let known:Bool={
        let note=Pitch(pitch:0,start:0,duration:0,velocity:0)
        return Mirror(reflecting:note).children.count==7 && Mirror(reflecting:Hit()).children.count==4 && samples.allSatisfy{$0 != nil}
    }()
}
private extension Pitch {
    init(_ n:FileNote) {
        self.init(id:UUID(uuid:n.id),pitch:n.pitch,start:n.start,duration:n.length,velocity:n.velocity,
                  calibration:n.has&1==0 ? nil:Hit(v:n.hit.0,originalD:n.hit.1,peak:n.hit.2,weight:n.hit.3),feel:n.has&2==0 ? nil:n.feel)
    }
}
private extension FileNote {
    init(_ n:Pitch) {
        let c=n.calibration
        self.init(id:n.id.uuid,pitch:n.pitch,start:n.start,length:n.duration,velocity:n.velocity,
                  hit:(c?.v ?? 0,c?.originalD ?? 0,c?.peak ?? 0,c?.weight ?? 0),feel:n.feel ?? 0,has:(c==nil ? 0:1)+(n.feel==nil ? 0:2))
    }
}
