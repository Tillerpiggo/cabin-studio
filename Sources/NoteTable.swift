import Foundation

// The notes of one lane as flat columns, in the order they are drawn. The
// brush draws a whole lane from it, and the meters look up what sounds.
final class NoteTable {
    let notes:[Pitch],count:Int,serial:UInt64
    let start:UnsafeMutablePointer<Double>,length:UnsafeMutablePointer<Double>,end:UnsafeMutablePointer<Double>
    let pitch:UnsafeMutablePointer<Int32>
    // The earliest start and the latest end in each run of 64 notes.
    let first:UnsafeMutablePointer<Double>,last:UnsafeMutablePointer<Double>
    let low:Int,high:Int
    private var colors=[Int:NoteDyes]()
    private static var made:UInt64=0
    static func next()->UInt64 {made+=1;return made}
    init(_ notes:[Pitch]) {
        let n=notes.count,runs=(n+63)/64
        func column(_ n:Int)->UnsafeMutablePointer<Double> {.allocate(capacity:max(1,n))}
        let start=column(n),length=column(n),end=column(n),first=column(runs),last=column(runs)
        let pitch=UnsafeMutablePointer<Int32>.allocate(capacity:max(1,n))
        var low=Int32.max,high=Int32.min
        notes.withUnsafeBufferPointer{notes in
            for b in 0..<runs {
                var a=Double.infinity,z = -Double.infinity
                for i in b*64..<min(notes.count,b*64+64) {
                    let t=notes[i].start,d=notes[i].duration,e=notes[i].end,k=Int32(clamping:notes[i].pitch)
                    start[i]=t;length[i]=d;end[i]=e;pitch[i]=k
                    a=min(a,t);z=max(z,e);low=min(low,k);high=max(high,k)
                }
                first[b]=a;last[b]=z
            }
        }
        self.notes=notes;count=n;serial=Self.next()
        self.start=start;self.length=length;self.end=end;self.first=first;self.last=last;self.pitch=pitch
        self.low=n==0 ? 60:Int(low);self.high=n==0 ? 60:Int(high)
    }
    deinit {for p in [start,length,end,first,last] {p.deallocate()};pitch.deallocate()}
    // An edit leaves the notes of other lanes where they are in memory.
    func holds(_ list:[Pitch])->Bool {
        list.count==count && list.withUnsafeBufferPointer{a in notes.withUnsafeBufferPointer{a.baseAddress==$0.baseAddress}}
    }
    // Every note that starts before `to` and ends after `from`, in order.
    @inline(__always) func each(from:Double,to:Double,_ body:(Int)->Void) {
        for b in 0..<(count+63)/64 where first[b]<to && last[b]>from {
            for i in b*64..<min(count,b*64+64) where start[i]<to && end[i]>from {body(i)}
        }
    }
    // One color for each note, brighter with its velocity.
    func dyes(_ color:Int)->NoteDyes {
        if let known=colors[color] {return known}
        let new=NoteDyes(notes,color)
        if colors.count>=4 {colors.removeAll()}
        colors[color]=new
        return new
    }
}
final class NoteDyes {
    let list:UnsafeMutablePointer<UInt32>?,plain:UInt32,serial:UInt64
    init(_ plain:UInt32) {self.plain=plain;list=nil;serial=1<<63 | UInt64(plain)}
    init(_ notes:[Pitch],_ color:Int) {
        let list=UnsafeMutablePointer<UInt32>.allocate(capacity:max(1,notes.count))
        var last=Double.nan,shade:UInt32=0
        notes.withUnsafeBufferPointer{notes in
            for i in notes.indices {
                let v=notes[i].velocity
                if v != last {last=v;shade=dye(color,0.68+0.32*v)}
                list[i]=shade
            }
        }
        self.list=list;plain=0;serial=NoteTable.next()
    }
    deinit {list?.deallocate()}
}
// The selected notes of a lane, which have a color of their own.
final class NoteMarks {
    let on:UnsafeMutablePointer<UInt8>,dye:UInt32,serial=NoteTable.next()
    init(_ count:Int,_ places:[Int],_ dye:UInt32) {
        on = .allocate(capacity:max(1,count));on.initialize(repeating:0,count:max(1,count))
        for i in places {on[i]=1}
        self.dye=dye
    }
    deinit {on.deallocate()}
}
