import AppKit
import CryptoKit
import QuartzCore

// What a key does, shown before it is pressed. Each clip is a tiny project with
// one key in it, played once: pressed, held and let go.

// Everything about a lane that its clips depend on, and nothing else. Naming,
// muting or writing notes keeps them.
struct KeyLook:Codable,Equatable {
    var lane:Track,host:Track?=nil
    var row=3               // some instruments draw differently on each row
    var usual=[Int]()       // what the host of an effect mostly plays
}
private let laneID=UUID(uuidString:"00000000-0000-0000-0000-00000000C11A")!
private let hostID=UUID(uuidString:"00000000-0000-0000-0000-00000000C11B")!
extension Project {
    func keyLook(_ r:Int)->KeyLook {
        func plain(_ i:Int,_ id:UUID)->Track {
            var t=tracks[i]
            t.name="";t.mute=false;t.solo=false;t.hits=[:];t.envelope=[:];t.curves=nil
            t.parent=nil;t.laneOrder=nil;t.pan=nil;t.shapeMap=nil;t.host=nil
            t.extra?["octave"]=nil;if t.extra?.isEmpty==true {t.extra=nil}
            // The level says how much of it there is, not what it does.
            t.volume=t.isFX ? max(0.35,t.volume):1
            t.midi=Part(id:id,sound:-1)
            return t
        }
        func row(_ i:Int)->Int {tracks[i].visualFX ? 3:i<3 ? i:3+i%3}
        guard let h=hostIndex(r) else{return KeyLook(lane:plain(r,laneID),row:row(r))}
        var count=[Int:Int]()
        for n in tracks[h].midi?.notes ?? [] where !tracks[h].visualFX || tracks[h].effect(n.pitch)<12 {count[tracks[h].visualFX ? tracks[h].action(n.pitch)!:n.pitch,default:0]+=1}
        let usual=count.sorted{($1.value,$0.key)<($0.value,$1.key)}.prefix(1).map(\.key)
        return KeyLook(lane:plain(r,laneID),host:plain(h,hostID),row:row(h),usual:usual)
    }
}
extension Track {
    // Keys that do the same share a clip. This is the first of them, or nil for
    // a key that does nothing.
    func action(_ pitch:Int)->Int? {
        if instrument==8 && bassSource==2 {return nil}
        guard visualFX else{return pitch}
        let j=effect(pitch)
        guard j<12 else{return nil}
        if drumPads {return rosetteKeys[j]}
        if fx==symmetryFX {return 48+12*foldStyle(pitch)+j}
        if instrument==masqueID {return 48+12*masqueInk(pitch)+j}
        return 60+j
    }
}

// One clip on its way: which moments to draw and how.
struct KeyScene {
    let scene:Scene,row:Int,event:Pitch
    var from=4.0,press=0.15,hold=1.05,beats=2.0
    init(_ look:KeyLook,_ action:Int) {
        var p=Project(name:"Key",tempo:120,bars:8).forEditing()
        p.version=5;p.looping=false
        for r in p.tracks.indices {p.tracks[r].mute=true;p.tracks[r].midi?.notes=[]}
        func put(_ t:Track,_ r:Int) {
            while p.tracks.count<=r {p.tracks.append(Track(name:"",color:0,mute:true,midi:Part(sound:-1)))}
            p.tracks[r]=t
        }
        var lane=look.row
        if var host=look.host {
            let key=look.usual.first ?? (host.visualFX ? host.action(host.padKey(0))!:60)
            host.midi?.notes=[Pitch(pitch:key,start:0,duration:32,velocity:0.9)]
            put(host,look.row)
            var fx=look.lane;fx.host=hostID
            lane=max(3,look.row+1);put(fx,lane)
        }else{put(look.lane,look.row)}
        scene=Scene(p);row=lane
        event=Pitch(id:strikeID(1),pitch:action,start:0,duration:0.25,velocity:0.95)
    }
    // The only place that draws a clip. It hands the scene the same live note as
    // a finger on the key would.
    func picture(_ t:Double,_ n:Int)->CGImage {
        let tr=scene.project.tracks[row],id=tr.midi!.id,age=t-press
        var s=scene,ages=[10.0,10,10],parts=[UUID:[Pitch]]()
        if age>=0 {
            if row<3 {ages[row]=age}
            if age<hold || tr.instrument>=6 {
                var note=event;note.start=from+press
                note.duration=tr.instrument==8 || tr.visualFX ? max(0.001,min(age,hold)):max(0.65,age+0.15)
                parts[id]=[note]
            }
            if tr.instrument==passageID {s.touches=[Touch(lane:id,id:event.id,pitch:event.pitch,velocity:event.velocity,age:age,idle:false)]}
        }
        return s.render(from+t,size:n,live:ages,midi:parts)
    }
}
