import AppKit
import Metal

// Masque is a layer of effects that dance. It has no picture of its own: each
// pad lays a moving pattern over the finished stage and restyles whatever is
// under it. The note chooses the pattern and the octave chooses the ink.
//
// Patterns move in steps on the song's grid. A step leaves on the beat,
// overshoots and settles before the next, so notes choose what dances and the
// grid keeps it in time. Everything is a pure function of the notes.
let masqueID=15
let masqueNames=["Cut","Pinwheel","Vega","Current","Moiré","Starburst","Gallery","Maze","Barcode","Circle limit","Cubes","Quasi","Off"]
let masqueInks=["Invert","Palette","Print","Engrave","Prism"]
let masquePalettes=["Riso","Acid","Dusk","Bauhaus","Silver"]
let masqueDoors=["Cut","Iris","Wipe","Blinds","Clock"]
let masqueSteps:[(String,Double)]=[("1/4",1),("1/8",2),("1/16",4),("1/2",0.5),("Bar",0.25)]
extension Track {
    // Below C4 inverts, C4 is palette, then print, engrave and prism.
    func masqueInk(_ key:Int)->Int {clamp(key/12-4,0,4)}
    func masqueChoice(_ name:String,_ count:Int)->Int {clamp(Int(extra?[name] ?? (name=="door" ? 1:0)),0,count-1)}
    var masqueRate:Double {masqueSteps[masqueChoice("step",masqueSteps.count)].1}
}

struct MasqueLayer {
    // See Layer in Masque.metal.
    var what=SIMD4<Float>(),move=SIMD4<Float>(),door=SIMD4<Float>(),more=SIMD4<Float>()
}
struct MasqueFrame {
    var layers=[MasqueLayer]()
    var bare=false            // nothing else on stage
    var paper=false           // the stage is a light sheet
}
private func ease(_ x:Double)->Double {let u=clamp(x,0,1);return u*u*(3-2*u)}
let masqueLimit=6

extension Scene {
    // The masks at beat t, or nil when no Masque lane is on.
    func masqueFrame(_ t:Double,_ midi:[UUID:[Pitch]],_ pads:[Int:[Pitch]])->MasqueFrame? {
        var found=false,out=[(start:Double,layer:MasqueLayer)]()
        for player in cast.playing(masqueID) {
            found=true
            let lane=player.at(t)
            guard lane.volume>0.001 else{continue}
            let played=(lane.midi.flatMap{midi[$0.id]} ?? [])+(pads[player.row] ?? [])
            let door=lane.masqueChoice("door",masqueDoors.count),palette=lane.masqueChoice("palette",masquePalettes.count)
            let rate=lane.masqueRate,force=lane.height*player.value(t),swap=0.25

            // `clock` is where the note is on the grid, `start` where it began.
            func add(_ n:Pitch,_ clock:Double,_ start:Double,_ serial:Int) {
                let kind=lane.effect(n.pitch),age=clock-start
                guard kind<12,age>=0 else{return}
                let tail=age-max(n.duration,0.25)
                let shut=door==0 ? (tail<0 ? 0:1):tail<=0 ? 0:ease(tail/swap+0.25)
                guard shut<1 else{return}
                let open=door==0 ? 1:ease(age/swap+0.25)
                // A whole frame flips at most twice a beat.
                let pace=kind==0 ? min(rate,2):rate
                var step=floor(clock*pace+1e-6),from=step/pace,to=(step+1)/pace
                if from<start {
                    // Struck between two steps: move at once and be home in
                    // time for the next. Just before a step, wait for it.
                    from=start
                    if to-start<0.3/pace {to+=1/pace;step+=1}
                }else if step>0,from>start,from-start<0.3/pace {from=start}
                let x=clamp((clock-from)/(to-from),0,1)
                let beat=Int(floor(clock+1e-6)),count=Int(step)+serial
                // Cuts go home on the one, unless they were only just struck.
                let fresh=Int(floor(start+1e-6))==beat
                let ink=lane.masqueInk(n.pitch)
                let on=kind != 0 || fresh || (ink==1 ? (beat+serial)%4 != 0:(count-Int(floor(start*pace+1e-6)))%2==0)
                var l=MasqueLayer()
                func f(_ a:Double,_ b:Double,_ c:Double,_ d:Double)->SIMD4<Float> {SIMD4(Float(a),Float(b),Float(c),Float(d))}
                l.what=f(Double(kind),Double(ink),lane.volume*min(1,0.35+0.7*n.velocity),Double(count%240))
                l.move=f(x,force*(0.5+0.5*n.velocity),lane.width,lane.gap)
                l.door=f(age*lane.drive,open,shut,Double(door))
                l.more=f(Double(palette*4+(beat+serial+(kind==0 ? 0:kind))%4),on ? 1:0,Double((Int((start*2).rounded())+serial)%64),0)
                out.append((clock-age,l))
            }
            // While stopped, hands on the pads replace what is written.
            if !(audition && !played.isEmpty) {
                for n in player.notes.near(t,back:1,lap:lap) where n.start<project.length && !played.contains(where:{$0.id==n.id}) {
                    for lap in project.looping ? [0.0,1]:[0] {
                        let clock=t+lap*project.length
                        if clock>=n.start && clock<n.end+1 {add(n,clock,n.start,0)}
                    }
                }
            }
            for n in played {
                let age=max(0,t-n.start)
                // The playhead stands still while stopped, so a strike starts
                // its own count, one step on from the strike before it.
                if audition {let b=n.id.uuid;add(n,age,0,Int(b.14)*256+Int(b.15))}
                else{add(n,max(0,t),max(0,t-age),0)}
            }
        }
        guard found else{return nil}
        var frame=MasqueFrame()
        // The newest masks win. Ties keep their order on the keyboard.
        let order=out.enumerated().sorted{($0.element.start,$0.offset)<($1.element.start,$1.offset)}
        frame.layers=order.suffix(masqueLimit).map(\.element.layer)
        frame.bare = !cast.players.contains{$0.track.instrument != masqueID && $0.track.instrument != riftID && $0.track.volume>0}
        frame.paper=(cast.playing(rosetteID)+cast.playing(loomID)).contains{($0.track.helixMode ?? 0)==0 && $0.track.volume>0}
        return frame
    }
}
extension Project {
    var usesMasque:Bool {tracks.indices.contains{tracks[$0].instrument==masqueID && enabled($0)}}
}

extension Project {
    // Lattice under a drum kit. One pattern at a time for two bars each, then
    // pairs that cancel each other, then everything at double speed.
    static func masqueDemo()->Project {
        var p=Project.latticeDemo().forEditing()
        p.name="Masquerade";p.bars=16;p.kit=0.95
        let host=p.tracks.firstIndex{$0.instrument==latticeID}!
        let phrase=p.tracks[host].midi!.notes
        p.tracks[host].midi?.notes=phrase+phrase.map{$0.shifted(32)}
        var chords=[Pitch]()
        for bar in 0..<16 {
            let root=[45,41,48,43][bar/2%4]
            for (i,step) in [0,7,12,16].enumerated() {
                chords.append(Pitch(pitch:root+step+12,start:Double(bar*4)+Double(i)*0.5,duration:3.6-Double(i)*0.5,velocity:0.7))
            }
            for r in 0..<3 {
                p.tracks[r].mute=false
                for k in [[0,6,10],[4,12],Array(stride(from:0,to:16,by:2))][r] {
                    let hit=p.tracks[r].hitNote(r,Double(bar*4)+Double(k)/4,Hit(v:k%4==0 ? 0.95:0.6))
                    p.tracks[r].midi?.notes.append(hit)
                }
            }
        }
        // Heard, not seen: the picture belongs to Lattice and the masks.
        for r in 0..<3 {p.tracks[r].midi?.regions=nil;p.tracks[r].width=0}
        p.tracks.append(Track(name:"Chords",color:3,instrument:0,volume:0.5,width:0,midi:Part(notes:chords,sound:2)))
        var notes=[Pitch]()
        func mask(_ j:Int,_ ink:Int,_ bar:Double,_ bars:Double,_ v:Double=1) {
            notes.append(Pitch(pitch:48+12*ink+j,start:bar*4,duration:bars*4-0.001,velocity:v))
        }
        mask(0,1,0,1);mask(2,1,1,1);mask(5,1,2,1);mask(6,1,3,1)
        mask(1,2,4,1);mask(10,1,5,1);mask(7,1,6,1);mask(9,1,7,1)
        mask(3,1,8,1);mask(4,1,8.5,0.5);mask(6,4,9,1);mask(11,1,10,1);mask(8,3,11,0.5);mask(8,1,11.5,0.5)
        mask(9,1,12,1);mask(1,1,12.5,0.5);mask(2,2,13,1);mask(5,0,13.5,0.5)
        mask(10,1,14,1);mask(4,0,14.5,0.5);mask(0,0,15,0.5);mask(6,1,15.5,0.5);mask(1,0,15.75,0.25)
        p.tracks.append(Track(name:"Masque",color:4,instrument:masqueID,volume:1,midi:Part(notes:notes.sorted{$0.start<$1.start},sound:-1)))
        p.place(.lane(p.tracks.count-1),in:nil,at:0)
        return p
    }
}

final class Masque {
    static let engine:Masque? = {
        do{return try Masque()}catch{print("Masque shader error",error);return nil}
    }()
    private let dress:Gpu.Kernel,card:Gpu.Kernel
    init() throws {
        guard let shared=Gpu.shared else{throw Problem("Missing Metal support")}
        let gpu=shared.device,lib=try shared.library("Masque")
        dress=try shared.kernel(lib.makeFunction(name:"masquePicture")!)
        card=try shared.kernel(lib.makeFunction(name:"masqueCard")!)
    }
    // Restyles a finished picture. `under` is nil when there is no stage to
    // dress and the masks show themselves on a test card.
    func encode(_ take:Take,_ frame:MasqueFrame,_ under:((MTLTexture)->Void)?,_ out:MTLTexture) {
        let n=out.width,stage=take.picture(n,.mips)
        var rows=[SIMD4<Float>(Float(n),Float(frame.layers.count),frame.paper ? 1:0,0)]
        for l in frame.layers {rows+=[l.what,l.move,l.door,l.more]}
        if let under {under(stage)}else{take.compute(card,[stage],rows)}
        take.mips(stage)
        take.compute(dress,[out,stage],rows)
        take.done(stage)
    }
}
