import Foundation

// Files read and written on all cores against the same files by Foundation
// alone. It picks a new order of keys for every save, so keys are sorted
// before texts are compared.
private func must(_ ok:Bool,_ what:@autoclosure()->String)throws {if !ok {throw Problem(what())}}
// A text with every object's keys in order and each number exactly as written.
private func sorted(_ data:Data)throws->String {
    let s=[UInt8](data);var i=0
    func string()->ArraySlice<UInt8> {
        let a=i;i+=1
        while s[i] != 34 {i+=s[i]==92 ? 2:1}
        i+=1;return s[a..<i]
    }
    func value()->[UInt8] {
        switch s[i] {
        case 34:return Array(string())
        case 123:
            i+=1;var parts=[(key:String,all:[UInt8])]()
            while s[i] != 125 {
                if s[i]==44 {i+=1}
                let key=string();i+=1
                parts.append((String(decoding:key,as:UTF8.self),key+[58]+value()))
            }
            i+=1;return [123]+parts.sorted{$0.key<$1.key}.map(\.all).joined(separator:[44])+[125]
        case 91:
            i+=1;var parts=[[UInt8]]()
            while s[i] != 93 {if s[i]==44 {i+=1};parts.append(value())}
            i+=1;return [91]+parts.joined(separator:[44])+[93]
        default:
            let a=i
            while i<s.count,![44,93,125].contains(s[i]) {i+=1}
            return Array(s[a..<i])
        }
    }
    return String(decoding:value(),as:UTF8.self)
}
private func odd(_ d:inout Dice)->Double {
    switch d.roll(12) {
    case 0:return 0
    case 1:return -0.0
    case 2:return Double(d.roll(1000))/480
    case 3:return Double(d.roll(1000))/3
    case 4:return d.part()*1e-5
    case 5:return pow(10,Double(d.roll(28))-14)
    case 6:return pow(2,Double(d.roll(80))-28)
    case 7:return -d.part()
    case 8:return d.part()*1e12
    case 9:return Double(bitPattern:UInt64(1023-30+d.roll(60))<<52 | d.next()>>12)
    default:return (d.part()*64*100).rounded()/100
    }
}
private func note(_ d:inout Dice,_ strange:Bool)->Pitch {
    func x()->Double {strange ? odd(&d):Double(d.roll(640))/4}
    return Pitch(pitch:strange ? d.roll(400)-200:36+d.roll(50),start:x(),duration:x(),velocity:x(),
                 calibration:d.chance(20) ? Hit(v:x(),originalD:x(),peak:x(),weight:x()):nil,feel:d.chance(20) ? x():nil)
}
private func same(_ a:Project,_ b:Project)->Bool {
    guard a==b else{return false}
    // `==` holds 0 and -0 for the same number.
    func bits(_ n:Pitch)->[UInt64] {
        let c=n.calibration ?? Hit(v:0)
        return [n.start,n.duration,n.velocity,n.feel ?? 0,c.v,c.originalD,c.peak,c.weight].map(\.bitPattern)
    }
    for r in a.tracks.indices {
        for (m,n) in zip(a.tracks[r].midi?.notes ?? [],b.tracks[r].midi?.notes ?? []) where bits(m) != bits(n) {return false}
    }
    return true
}
func projectFileChecks()throws {
    var d=Dice(29),fast=0,slow=0,broken=0
    for round in 0..<40 {
        var p=Project.giant(tracks:3+d.roll(9),bars:8,notes:1,effects:d.roll(3))
        let large=round%4>1,huge=round%8==5
        p.name="\"Brackets\" ] } , {[ \\ é 音 \u{1F3B9}"
        for r in p.tracks.indices where p.tracks[r].midi != nil {
            let n=large ? [0,1024,3000][d.roll(3)]:[0,1,3,150,400][d.roll(5)]
            p.tracks[r].midi!.notes=(0..<n).map{_ in note(&d,round%2==1)}
            if d.chance(10) {p.tracks[r].midi=nil}
            if d.chance(10) {p.tracks[r].name="\"midi\":{\"notes\":["}
        }
        // The files that are read back below have to be worth cutting up.
        p.tracks[2].midi=Part(notes:(0..<400).map{_ in note(&d,round%2==1)})
        // Numbers that notes never hold are left to Foundation.
        if huge {p.tracks[2].midi!.notes[7].start=1e19}
        let plain=try JSONEncoder().encode(p)
        guard let quick=p.quickText() else{
            try must(huge,"project \(round) was not written quickly")
            try must(same(try Project.read(p.text()),p),"a project with a huge number")
            slow+=1;continue
        }
        fast+=1
        try must(try sorted(quick)==sorted(plain),"the text of project \(round)")
        for data in [plain,quick] {
            guard let back=Project.quickly(data) else{throw Problem("Project \(round) was not read quickly")}
            try must(same(back,try JSONDecoder().decode(Project.self,from:data)),"reading project \(round)")
        }
        // Files that other programs changed, and damaged ones.
        let pretty=JSONEncoder();pretty.outputFormatting=[.prettyPrinted,.sortedKeys]
        try must(same(try Project.read(pretty.encode(p)),p),"a file with spaces, project \(round)")
        for _ in 0..<(large ? 2:12) {
            var bad=quick
            switch d.roll(5) {
            case 0:bad=bad.prefix(d.roll(bad.count))
            case 1:bad[d.roll(bad.count)]=UInt8(d.roll(256))
            case 2:let a=d.roll(bad.count);bad.removeSubrange(a..<min(bad.count,a+1+d.roll(40)))
            case 3:bad.append(contentsOf:Array("}".utf8))
            default:
                let a=d.roll(bad.count);bad.insert(contentsOf:Array(["null","0","-",".5",",","{}","[]"," ","e9","1e999","\"\""][d.roll(11)].utf8),at:a)
            }
            let want=try? JSONDecoder().decode(Project.self,from:bad),got=try? Project.read(bad)
            if want==nil {broken+=1}
            try must(want==nil ? got==nil:got.map{same($0,want!)} == true,"a damaged file, project \(round)")
        }
    }
    try must(fast>25 && slow>0 && broken>100,"the file test is too easy: \(fast) quick, \(slow) left to Foundation, \(broken) unreadable")
    // Single numbers, as many as there is time for.
    var texts=0
    for _ in 0..<30 {
        let notes=(0..<4000).map{_ in Pitch(pitch:0,start:Double(bitPattern:UInt64(1023-40+d.roll(80))<<52 | d.next()>>12),duration:d.part(),velocity:odd(&d))}
        var p=Project();p.tracks[0].midi?.notes=notes
        if p.tracks[0].midi==nil {p.tracks[0].midi=Part(notes:notes)}
        guard let quick=p.quickText(),let back=Project.quickly(quick) else{continue}
        try must(same(back,p),"numbers do not come back")
        let words=Set(quick.split{[44,58,91,93,123,125].contains($0)}.map{String(decoding:$0,as:UTF8.self)})
        for n in notes {
            for x in [n.start,n.duration,n.velocity] {
                var want=x.description;if want.hasSuffix(".0") {want.removeLast(2)}
                try must(words.contains(want),"\(x) is written differently");texts+=1
            }
        }
    }
    try must(texts>200000,"only \(texts) numbers were compared")
    // `--edit-check a.cabin ...` compares real projects as well.
    for path in CommandLine.arguments.dropFirst().filter({$0.hasSuffix(".cabin")}) {
        let data=try Data(contentsOf:URL(fileURLWithPath:path)),plain=try JSONDecoder().decode(Project.self,from:data)
        guard let quick=Project.quickly(data),let text=plain.quickText() else{throw Problem("\(path) was not handled quickly")}
        try must(same(quick,plain),"reading \(path)")
        try must(try sorted(text)==sorted(JSONEncoder().encode(plain)),"writing \(path)")
        print("  \(plain.tracks.count) tracks from a file, the same")
    }
    print("Files match Foundation: \(fast) projects, \(broken) unreadable files, \(texts) numbers")
}
