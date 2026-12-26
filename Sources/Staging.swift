import AppKit
import Metal
import simd

// Instruments built from models. Each is one row in `stagings`: its name, what
// its pads and dials are called, and a function that dresses a set for one
// moment. The menus, the library, device windows, effects and tests all read
// the row, so a new instrument needs nothing else.
struct Staging {
    let id:Int,name:String,family:String,note:String
    // Twelve things to play and "Off", then the ways the whole set can look.
    let pads:[String],looks:[String],lookHints:[String]
    // The four dials, and a line of help for each and for the level.
    let dials:[String],hints:[String]
    var color=0
    // Stands before the other instruments. A world of its own stands behind them.
    var front=false
    // Beats that a note shows after it ended, and before it begins.
    var tail=4.0,ahead=0.0
    var presets=[(name:String,dials:[Double],look:Int)]()
    // The beat of the demo that pictures it best.
    var still=2.5
    let set:(Cue)->Diorama?
    let demo:()->Project
}
let exhibitID=19,gladeID=20,carapaceID=21,contraptionID=22,heliographID=23
let stagings:[Staging]=[.exhibit,.glade,.carapace,.contraption,.heliograph]
extension Staging {
    static func of(_ id:Int)->Staging? {id>=exhibitID && id<exhibitID+stagings.count ? stagings[id-exhibitID]:nil}
}
extension Track {
    var staged:Bool {fx==nil && instrument>=exhibitID && instrument<exhibitID+stagings.count}
    var staging:Staging? {staged ? stagings[instrument-exhibitID]:nil}
}

// One note as an instrument sees it now.
struct Played {
    let pad:Int,pitch:Int
    // How hard, never quite nothing.
    let v:Float
    // Beats since it began, below 0 while it is still to come, and beats it lasts.
    let age:Double,long:Double
    // Where it is written. The same note has the same luck every time.
    let start:Double
    // Which of the tracks it is on.
    let lane:Int
    var after:Double {max(0,age-long)}
    func luck(_ k:Int=0)->Float {Played.luck(start*7.31+Double(pitch)*1.7,k)}
    static func luck(_ x:Double,_ k:Int=0)->Float {
        let s=sin(x*12.9898+Double(k)*78.233)*43758.5453
        return Float(s-s.rounded(.down))
    }
}
func smooth(_ a:Float,_ b:Float,_ x:Float)->Float {let t=clamp((x-a)/(b-a),0,1);return t*t*(3-2*t)}
func blend<T:SIMD>(_ a:T,_ b:T,_ k:Float)->T where T.Scalar==Float {a+(b-a)*k}
func blend(_ a:Float,_ b:Float,_ k:Float)->Float {a+(b-a)*k}

// Everything the notes and dials say at one moment.
struct Cue {
    let id:Int
    // The beat, and the beat that things at rest move by. The second runs on
    // while pads are played with the song stopped.
    let beat:Double,clock:Double
    // Beats until the song comes round again, or nil.
    let lap:Double?,tempo:Double
    private(set) var tracks:[Track]
    // The rows of those tracks, and which of them are drawn if not all.
    private var rows=[Int]()
    var drawn:Set<Int>?
    // The room itself, with its lamps, is already in the picture.
    var guest=false
    func shows(_ k:Int)->Bool {drawn?.contains(rows[k]) ?? true}
    // The first began first.
    private(set) var strikes:[Played]
    // The dials, around 1, and the brightness.
    private(set) var size:Float,weight:Float,speed:Float,spread:Float,level:Float
    private(set) var look:Int,tone:V3,color:Int
    private var pace:Double
    private var own=[(dials:SIMD4<Float>,level:Float,tone:V3)]()

    init?(_ scene:Scene,_ staging:Staging,_ players:[Player],_ t:Double,_ input:FXInput) {
        var total=0.0,sum=[0.0,0,0,0],pace=0.0,gain=0.0,tone=V3.zero,look:Int?,color=0
        var tracks=[Track](),strikes=[Played]()
        let looped=scene.lap
        for player in players where player.track.volume>0 {
            let lane=player.at(t),w=max(0.0001,lane.volume)
            tracks.append(lane);rows.append(player.row)
            if look==nil {look=clamp(lane.helixMode ?? 0,0,max(0,staging.looks.count-1));color=lane.color}
            total+=w;gain=max(gain,lane.volume);pace+=player.track.drive*w
            let dials=[lane.height*player.value(t),lane.width,lane.drive,lane.gap],k=own.count
            for (i,v) in dials.enumerated() {sum[i]+=v*w}
            tone+=light(tones[lane.color],Float(w))
            own.append((SIMD4(dials.map(Float.init)),Float(min(1.6,lane.volume)),light(tones[lane.color])))
            func strike(_ n:Pitch,_ at:Double) {
                let pad=lane.effect(n.pitch),age=t-at
                guard pad<12,age>=(-staging.ahead),age<n.duration+staging.tail else{return}
                strikes.append(Played(pad:pad,pitch:n.pitch,v:Float(0.35+0.65*n.velocity),age:age,long:n.duration,start:n.start,lane:k))
            }
            let hands=(lane.midi.flatMap{input.midi[$0.id]} ?? [])
            if !(scene.audition && !hands.isEmpty) {
                for n in player.notes.near(t,back:staging.tail,ahead:staging.ahead,lap:looped) where !hands.contains(where:{$0.id==n.id}) {
                    strike(n,n.start)
                    if let lap=looped {strike(n,n.start-lap);strike(n,n.start+lap)}
                }
            }
            for n in hands {strike(n,min(t,n.start))}
            for n in input.pads[player.row] ?? [] {strike(n,min(t,n.start))}
            // The three drum keys.
            if player.row<3,input.live.indices.contains(player.row),input.live[player.row]<staging.tail,(input.pads[player.row] ?? []).isEmpty {
                let root=drumRoots[player.row],pad=lane.effect(root)
                if pad<12 {strikes.append(Played(pad:pad,pitch:root,v:0.93,age:input.live[player.row],long:0.25,start:0,lane:k))}
            }
        }
        guard total>0 else{return nil}
        id=staging.id;beat=t;clock=scene.helixClock ?? t;lap=looped;tempo=scene.project.tempo
        self.tracks=tracks;self.strikes=strikes.sorted{$0.age>$1.age}
        size=Float(sum[0]/total);weight=Float(sum[1]/total);speed=Float(sum[2]/total);spread=Float(sum[3]/total)
        level=Float(min(1.6,gain));self.look=look ?? 0;self.tone=tone/Float(total);self.color=color;self.pace=pace/total
    }
    // One of the tracks by itself, for instruments where each has its own thing.
    func alone(_ k:Int)->Cue {
        var c=self
        c.tracks=[tracks[k]];c.strikes=strikes.filter{$0.lane==k}
        let o=own[k]
        c.size=o.dials.x;c.weight=o.dials.y;c.speed=o.dials.z;c.spread=o.dials.w;c.level=o.level;c.tone=o.tone;c.color=tracks[k].color;c.pace=tracks[k].drive
        return c
    }
    // Things at rest: the angle of something that goes round once in so many
    // beats. A loop holds whole rounds, so that its ends meet.
    func turn(_ beats:Double,_ phase:Double=0)->Float {
        guard let lap else{return Float((clock*pace/beats+phase).truncatingRemainder(dividingBy:1)*tau)}
        let rounds=lap*pace/beats,whole=rounds<0.4 ? 0:max(1,rounds.rounded())
        return Float((clock/lap*whole+phase).truncatingRemainder(dividingBy:1)*tau)
    }
    // A walk in a circle, for water and wind. It always goes at the same pace:
    // in a short loop the circle is smaller.
    func stroll(_ beats:Double,_ size:Float)->SIMD2<Float> {
        if let lap,lap*pace<beats*0.75 {
            let a=Float((clock/lap).truncatingRemainder(dividingBy:1)*tau)
            return SIMD2(sin(a),cos(a))*size*Float(lap*pace/beats)
        }
        let a=turn(beats)
        return SIMD2(sin(a),cos(a))*size
    }
    func of(_ pad:Int)->[Played] {strikes.filter{$0.pad==pad && $0.age>=0}}
    // How much a pad is on: there at once, or after `rise` beats, and leaving
    // over `fall` beats after the note. `late` is for things further away.
    func hold(_ pad:Int,rise:Double=0.08,fall:Double=1,late:Double=0)->Float {
        of(pad).reduce(0){
            let age=$1.age-late
            return age<0 ? $0:max($0,$1.v*smooth(-0.35,1,Float(age/max(0.001,rise)))*(1-smooth(0,1,Float(max(0,age-$1.long)/fall))))
        }
    }
    // What is left of the last blow: 1 on the note, a third after `fall` beats.
    func hit(_ pad:Int,_ fall:Double=0.6,late:Double=0)->Float {
        of(pad).reduce(0){$1.age<late ? $0:max($0,$1.v*Float(exp(-($1.age-late)/fall)))}
    }
    // The same for whatever was struck last.
    func any(_ fall:Double=0.6)->Float {strikes.reduce(0){$1.age<0 ? $0:max($0,$1.v*Float(exp(-$1.age/fall)))}}
    // The second color of the set: the voice color turned towards its partner.
    var partner:V3 {light([0xff7ad9,0x7a6bff,0x3aa0ff,0x8a6bff,0x46d9ff,0xff5c7a,0x86a8ff][color])}
}
extension Scene {
    func diorama(_ s:Staging,_ t:Double,_ input:FXInput,guest:Bool=false)->Diorama? {
        // Models in one room share its light and camera, also when only some are drawn.
        let own=cast.playing(s.id),all=s.id==exhibitID ? company?.playing(s.id) ?? own:own
        guard !own.isEmpty,var cue=Cue(self,s,all,t,input) else{return nil}
        if all.count != own.count {cue.drawn=Set(own.map(\.row))}
        cue.guest=guest
        guard var set=s.set(cue) else{return nil}
        set.exposure*=0.12+0.88*cue.level
        return set
    }
}
