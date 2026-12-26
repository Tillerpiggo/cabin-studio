import Metal
import QuartzCore

// An echo shows what was on stage some beats ago, and a few frames later it
// shows the same moment again, one step smaller. So pictures of the past are
// drawn once and kept for as long as there is room. The stage is a pure
// function of the notes, which means a kept picture is the one that would be
// drawn anew, and playback, scrubbing and export still agree.

// Things worth keeping from one version of a project to the next.
final class Lasting<Key:Hashable,Value:AnyObject> {
    private struct Entry {weak var value:Value?;var held:Value?,used:Double}
    private let gate=NSLock()
    private var list=[Key:Entry](),swept=0.0
    // Hands over what was kept last time, if anything. What nobody uses any
    // more goes after a minute.
    func keep(_ key:Key,_ make:(Value?)->Value)->Value {
        let now=CACurrentMediaTime(),value=make(gate.withLock{list[key]?.value})
        gate.withLock {
            list[key]=Entry(value:value,held:value,used:now)
            guard now-swept>10 else{return}
            swept=now
            for (k,e) in list where now-e.used>60 {
                list[k]!.held=nil
                if list[k]!.value==nil {list[k]=nil}
            }
        }
        return value
    }
}

// What a layer shows after some of its inserts. It stays the same reel while
// nobody changes the instrument, those inserts or the length of the song.
final class Reel {
    struct Key:Hashable {var reel:Int,size:Int,depth:Int,time:Double,ground:Int}
    private struct Subject:Hashable {var parts:[ObjectIdentifier],numbers:[Double],sound:Int}
    let id:Int
    // Their places in memory tell the parts apart, so none may be given away.
    private let parts:[AnyObject],sound:[Float]
    private static let known=Lasting<Subject,Reel>(),gate=NSLock()
    private static var count=0
    private init(_ parts:[AnyObject],_ sound:[Float]) {
        self.parts=parts;self.sound=sound
        id=Reel.gate.withLock{Reel.count+=1;return Reel.count}
    }
    static func of(_ parts:[AnyObject],_ p:Project,_ sound:[Float])->Reel {
        let subject=Subject(parts:parts.map(ObjectIdentifier.init),numbers:[p.length,p.looping ? 1:0,p.tempo,p.score ? 1:0,p.backing],
                            sound:sound.withUnsafeBufferPointer{Int(bitPattern:$0.baseAddress)})
        return known.keep(subject){$0 ?? Reel(parts,sound)}
    }
}

// One picture of the past. `picture` is what shaders read.
final class Print {
    let picture:MTLTexture,texture:MTLTexture
    private let paper:Gpu.Paper
    // The job that draws it, until that is known to have worked.
    fileprivate var job:MTLCommandBuffer?,proven=false,spoiled=false
    // How many moments it stands for. An insert that rests passes its input on.
    fileprivate var keys=0
    let bytes:Int
    init(_ paper:Gpu.Paper,_ texture:MTLTexture,_ picture:MTLTexture) {
        self.paper=paper;self.texture=texture;self.picture=picture
        bytes=texture.width*texture.height*(texture.pixelFormat == .rgba16Float ? 8:4)
    }
    // Everything that still reads it holds on to it.
    deinit {Gpu.shared?.shelve(paper,texture)}
}

final class Archive {
    static let shared=Archive()
    // A sixteenth of the memory of this Mac.
    static var room=min(1_500_000_000,Int(ProcessInfo.processInfo.physicalMemory/16))
    // For the benchmarks, which compare it with drawing everything anew.
    static var closed=false
    private struct Entry {let print:Print;var stamp=0,used = -1.0}
    private let lock=NSLock()
    private var entries=[Reel.Key:Entry](),line=[(key:Reel.Key,stamp:Int)](),head=0,clock=0,bytes=0,waiting=false
    private var counts=(found:0,drawn:0)
    // How many pictures were found ready and how many had to be drawn since
    // last asked, and the megabytes in use.
    func tally()->(found:Int,drawn:Int,megabytes:Int) {lock.withLock{defer{counts=(0,0)};return (counts.found,counts.drawn,bytes>>20)}}

    // A picture, and the job to wait for if it is not finished yet.
    func find(_ key:Reel.Key)->(Print,MTLCommandBuffer?)? {
        lock.withLock {
            guard !Archive.closed,let p=entries[key]?.print,!p.spoiled else{return nil}
            touch(key,CACurrentMediaTime());counts.found+=1
            return (p,p.job)
        }
    }
    // Only a job that was sent off may be read by others: the queue keeps the
    // order of work from there on.
    func add(_ list:[(Reel.Key,Print)],_ job:MTLCommandBuffer) {
        lock.withLock {
            let now=CACurrentMediaTime()
            for (key,p) in list {
                if !p.proven && p.job==nil {p.job=job;counts.drawn+=1}
                if entries[key] != nil || Archive.closed {continue}
                if p.keys==0 {
                    // What was asked for a moment ago is about to be asked for
                    // again. Without room for more, new pictures are not kept.
                    while bytes+p.bytes>Archive.room,drop(before:now-2.5) {}
                    if bytes+p.bytes>Archive.room {continue}
                    bytes+=p.bytes
                }
                p.keys+=1;entries[key]=Entry(print:p);touch(key,now)
            }
            if !waiting && !entries.isEmpty {waiting=true;later()}
        }
    }
    // Whether the pictures a job drew can be trusted.
    func settle(_ list:[(Reel.Key,Print)],_ worked:Bool) {
        lock.withLock {
            for (key,p) in list {
                if worked {p.proven=true;p.job=nil}else if !p.proven {
                    p.spoiled=true
                    if entries[key]?.print===p {remove(key)}
                }
            }
        }
    }
    func empty() {lock.withLock{while drop(before:.infinity) {}}}
    private func touch(_ key:Reel.Key,_ now:Double) {
        // The order only needs to be right to a fraction of a second.
        guard now-entries[key]!.used>0.25 else{return}
        clock+=1;entries[key]!.stamp=clock;entries[key]!.used=now
        line.append((key,clock))
        if head>4096 && head>line.count/2 {line.removeFirst(head);head=0}
    }
    private func remove(_ key:Reel.Key) {
        guard let p=entries.removeValue(forKey:key)?.print else{return}
        p.keys-=1
        if p.keys==0 {bytes-=p.bytes}
    }
    // Lets go of the picture nobody asked for the longest, if that is long enough.
    private func drop(before time:Double)->Bool {
        while head<line.count {
            let (key,stamp)=line[head]
            guard let e=entries[key],e.stamp==stamp else{head+=1;continue}
            if e.used>=time {return false}
            head+=1;remove(key)
            return true
        }
        return false
    }
    // Gives the memory back some time after the music stops.
    private func later() {
        DispatchQueue.global(qos:.utility).asyncAfter(deadline:.now()+10) { [self] in
            lock.withLock {
                while drop(before:CACurrentMediaTime()-45) {}
                waiting = !entries.isEmpty
                if waiting {later()}
            }
            Gpu.shared?.tidy()
        }
    }
}
