import AppKit
import Metal
import simd

// Chroma draws nothing of its own. Its notes color what other tracks draw: the
// ones that were chosen for it, or the whole stage. The note chooses the way
// the color comes and the octave chooses the palette. Steps on the song's grid
// walk through the palette, so held notes keep moving in time.
//
// A lane for the whole stage washes the finished picture. A lane with chosen
// tracks is the last insert of each of them, so what it colors keeps its place
// in the picture. Everything is a pure function of the notes and the beat.
let chromaID=24
// These change the pictures of others. They take no effects themselves, and
// join a project instead of taking the place of a track.
let overlays:Set<Int>=[riftID,masqueID,chromaID]
let chromaNames=["Ripple","Flip","Gels","Flood","Oil","Trails","Recast","Refract","Aura","Sunrise","Ink","Glass","Off"]
let chromaDials=["Strength","Detail","Motion","Linger","Mix"]
let chromaHints=["How vivid the colors are","How fine the rings, bands and panes are","How fast and how far the colors travel","How long the colors stay after a note","Blend with the untouched picture"]
let chromaSteps:[(String,Double)]=[("1/4",1),("1/8",2),("1/16",4),("1/2",0.5),("Bar",0.25)]
// Four colors, what each of them is in the shade, then the dark and the light
// they go with.
struct Palette {
    let name:String,hint:String,inks:[Int],rows:[SIMD4<Float>]
    // The same with the warmest color last, for the sun.
    let dawn:[SIMD4<Float>]
    init(_ name:String,_ hint:String,_ inks:[Int],shades:[Int],_ night:Int,_ paper:Int) {
        self.name=name;self.hint=hint;self.inks=inks
        let rows=(inks+shades+[night,paper]).map(Palette.lab),sun=(0..<4).max{rows[$0].z<rows[$1].z}!
        let turned=[1,2,3,4].map{(sun+$0)%4}
        self.rows=rows;dawn=(turned+turned.map{$0+4}+[8,9]).map{rows[$0]}
    }
    // OKLab, where equal steps look equal.
    private static func lab(_ hex:Int)->SIMD4<Float> {
        let c=[hex>>16,(hex>>8)&255,hex&255].map{v in let x=Double(v)/255;return x<=0.04045 ? x/12.92:pow((x+0.055)/1.055,2.4)}
        let l=cbrt(0.4122214708*c[0]+0.5363325363*c[1]+0.0514459929*c[2]),m=cbrt(0.2119034982*c[0]+0.6806995451*c[1]+0.1073969566*c[2]),
            s=cbrt(0.0883024619*c[0]+0.2817188376*c[1]+0.6299787005*c[2])
        return SIMD4(Float(0.2104542553*l+0.7936177850*m-0.0040720468*s),Float(1.9779984951*l-2.4285922050*m+0.4505937099*s),Float(0.0259040371*l+0.7827717662*m-0.8086757660*s),0)
    }
}
let chromaPalettes=[
    Palette("Carnival","Below C4: coral, marigold, jade and violet",[0xff3d5a,0xffc21a,0x00c2a8,0x6a4cff],shades:[0x7a0f4a,0xb8351c,0x0b4a7a,0x2a1480],0x1a0b3b,0xfff4dc),
    Palette("Neon","From C4: hot pink, sky, purple and acid yellow",[0xff2e9a,0x00d5ff,0x8a3dff,0xf4ff3a],shades:[0x6a0a86,0x0a3cc8,0x2c0f9e,0xb3207a],0x12003a,0xf0fbff),
    Palette("Canyon","From C5: orange, crimson, plum and amber",[0xff6b35,0xe0245e,0x7b2cbf,0xffb703],shades:[0x8a1538,0x5a0f5e,0x2b1470,0xb0300f],0x1b0a2e,0xffe8c7),
    Palette("Lagoon","From C6: teal, blue, seafoam and coral",[0x00b4a0,0x1467ff,0x7be0c3,0xff8f70],shades:[0x064a78,0x0a1c8a,0x0a708e,0x9a285a],0x021b2e,0xeafff6),
    Palette("Sorbet","From C7: pink, lilac, honey and mint",[0xff8ad1,0xa685ff,0xffd166,0x5ee6c5],shades:[0xa82c86,0x4a2fb8,0xd2553a,0x1a72a6],0x2a0a2a,0xfff5fb),
    Palette("Gilt","From C8: gold, brick, royal blue and bone",[0xd99a1c,0xb3341e,0x1f4d8f,0xe8dcc0],shades:[0x7a2e12,0x4a0f24,0x0c1a4a,0x80502a],0x0b0a1c,0xfff8e6)]
extension Track {
    func chromaPalette(_ key:Int)->Int {clamp(key/12-4,0,chromaPalettes.count-1)}
    var chromaStep:Int {clamp(Int(extra?["step"] ?? 0),0,chromaSteps.count-1)}
    var chromaPresets:[DevicePreset] {
        [("House",[1,1,1,0.75,1],[:]),("Poster",[1.3,0.6,0.7,0,1],[:]),("Watercolor",[0.7,0.8,0.5,1.2,0.8],["step":3]),
         ("Strobe candy",[1.4,1.4,1.3,0.2,1],["step":1]),("Slow dye",[1,0.5,0.35,1.5,1],["step":4]),("Fine lace",[1.1,1.8,0.8,0.6,1],[:])].map{(p:(name:String,values:[Double],extra:[String:Double])) in
            var d=device,e=p.extra
            if let octave=extra?["octave"] {e["octave"]=octave}
            d.values=p.values;d.extra=e.isEmpty ? nil:e
            return DevicePreset(name:p.name,state:d)
        }
    }
}

// What one lane does to the picture at one moment. The rows are laid out like
// Layer in Chroma.metal, after three for the whole pass.
struct ChromaCoat {
    var rows=[SIMD4<Float>](),pads=Set<Int>()
    // How many beats ago the three prints of Trails were made.
    var prints=[Double]()
}
// A Chroma lane as an insert. No kind of effect has this number.
let chromaCoat=100
private let chromaLimit=4
private func ease(_ x:Double)->Double {let u=clamp(x,0,1);return u*u*(3-2*u)}
extension FXUnit {
    // The coat at beat t, or nil while the lane rests. `part` tells the tracks
    // of one lane apart: Recast gives each of them a color of its own.
    func coat(_ t:Double,_ input:FXInput,part:Int=0)->ChromaCoat? {
        let lane=dials.at(t),rate=chromaSteps[lane.chromaStep].1,linger=0.1*pow(40,clamp(lane.gap,0,1.5)/1.5)
        guard lane.volume>0.001 else{return nil}
        var coat=ChromaCoat(),found=[(start:Double,held:Bool,rows:[SIMD4<Float>],pad:Int)]()
        func f(_ a:Double,_ b:Double,_ c:Double,_ d:Double)->SIMD4<Float> {SIMD4(Float(a),Float(b),Float(c),Float(d))}
        // `clock` is where the note is on the grid now, `start` where it began.
        func add(_ key:Int,_ v:Double,_ long:Double,_ clock:Double,_ start:Double,_ serial:Int,live:Bool=false) {
            let pad=lane.effect(key),age=clock-start,after=age-max(long,0.25)
            guard pad<12,age>=0,after<linger else{return}
            func early(_ at:Double,_ next:Double)->Bool {next-at<0.3/rate}
            var step=floor(clock*rate+1e-6),first=floor(start*rate+1e-6),from=step/rate,to=(step+1)/rate
            // Struck between two steps: change at once and be home in time for
            // the next. Struck just before a step, stay until the one after.
            if early(start,(first+1)/rate) {first+=1}
            if from<start || step<first {from=start;if early(start,to) {to+=1/rate;step+=1}}
            else if step==first {from=start}
            let palette=chromaPalettes[lane.chromaPalette(key)]
            let gone=clamp(after/linger,0,1),shaped=[0,3,10].contains(pad)
            let weight=min(1,0.35+0.7*v)*(shaped ? 1:(0.6+0.4*ease(age/0.06))*(1-ease(gone)))
            let count=Int(step)+serial+(pad==6 ? part:0)
            found.append((start:t-age,held:after<0,rows:[
                f(Double(pad),weight,Double(count%240),Double((Int((start*4).rounded())*7+key*13+serial)%499)),
                f(age,clock-from,clamp((clock-from)/(to-from),0,1),min(step-first,64)),
                // Nobody knows how long a hand will stay down. The sun takes a bar.
                f(gone,live ? 4:long,1/rate,1)]+(pad==9 ? palette.dawn:palette.rows),pad:pad))
        }
        let hands=(track.midi.flatMap{input.midi[$0.id]} ?? [])+(input.pads[row] ?? [])
        // While stopped, hands on the pads replace what is written.
        if !(input.audition && !hands.isEmpty) {
            var written=input;written.midi=[:];written.pads=[:]
            for h in hits(t,written) {
                // A note that began in the lap before counts on from there.
                let lap=looping ? floor(h.t/length)*length:0
                add(h.key,h.v,h.d,t-lap,h.t-lap,0)
            }
        }
        for n in hands {
            let age=max(0,t-n.start),b=n.id.uuid
            // The playhead stands still while stopped, so a strike starts its
            // own count, one step on from the strike before it.
            if input.audition {add(n.pitch,n.velocity,n.duration,age,0,Int(b.14)*256+Int(b.15),live:true)}
            else{add(n.pitch,n.velocity,n.duration,max(0,t),max(0,t-age),0,live:true)}
        }
        guard !found.isEmpty else{return nil}
        let list=found.sorted{$0.start<$1.start}.suffix(chromaLimit),held=list.contains{$0.held}
        let pace=clamp(lane.drive,0.1,1.5)
        // Slow motion goes round a whole number of times in a loop.
        let speed=clamp(track.drive,0.1,1.5)/16,rounds=looping ? max(1,(length*speed).rounded())/length:speed
        // Prints are made on the grid and stay, so each is drawn only once.
        let now=input.clock ?? t,gap=0.25/rate,print=floor(now/gap+1e-6),old=max(0,now/gap-print)
        coat.prints=(0..<3).map{(old+Double($0))*gap}
        coat.rows=[f(0,Double(list.count),0,0),f(lane.height*dials.value(t),max(0.2,lane.width),pace,lane.volume),
                   f((now*rounds).truncatingRemainder(dividingBy:1)*tau,old,Double(((Int(print)%3)+3)%3),0)]
        for n in list {
            var rows=n.rows
            // What is on its way out makes room for what is played now.
            if held && !n.held {rows[2].w=0.15}
            coat.rows+=rows;coat.pads.insert(n.pad)
        }
        return coat
    }
}

extension Scene {
    // Rows that can be chosen for a Chroma lane, and are.
    func painted(by r:Int)->[Int] {
        (project.tracks[r].paints ?? []).compactMap(project.place).filter{cast.heard[$0] && !project.tracks[$0].isFX && !overlays.contains(project.tracks[$0].instrument)}
    }
    // The lanes that wash the whole stage, first to last.
    private var washes:[FXUnit] {
        cast.once("washes") {
            let p=project,bare=empty
            let rows=Set(cast.playing(chromaID).filter{$0.track.volume>0 && (bare || $0.track.paints == nil)}.map(\.row))
            return rows.isEmpty ? []:p.listed().filter(rows.contains).map{FXUnit.of(p,$0)}
        }
    }
    // Only lanes that change the pictures of others.
    private var empty:Bool {!cast.players.contains{!overlays.contains($0.track.instrument) && $0.track.volume>0}}
    // Draws the stage through its washes. Returns false when none is needed.
    func wash(_ take:Take,_ t:Double,_ input:FXInput,_ out:MTLTexture)->Bool {
        let units=washes
        guard !units.isEmpty,let engine=Chroma.engine else{return false}
        let coats=units.compactMap{$0.coat(t,input)},bare=empty,n=out.width
        guard bare || !coats.isEmpty else{return false}
        let paper=(cast.playing(rosetteID)+cast.playing(loomID)).contains{($0.track.helixMode ?? 0)==0 && $0.track.volume>0}
        func stage(_ t:Double,_ input:FXInput,_ out:MTLTexture) {
            if bare {engine.silk(take,units[0],input.clock ?? t,coats.isEmpty ? 0.35:1,out)}else{plain(take,t,input,out)}
        }
        guard !coats.isEmpty else{stage(t,input,out);return true}
        // Moments of the past lie on a grid of a sixtieth of a second, so that
        // the next frames find most of them done.
        func earlier(_ back:Double,_ size:Int)->MTLTexture {
            let grid=project.tempo/3600,beat=((t-back)/grid+0.5001).rounded(.down)*grid
            var then=input.past(back,t),s=self,time=beat
            if time<0 && project.looping {
                let shift=ceil(-time/project.length)*project.length
                time+=shift
                then.midi=then.midi.mapValues{$0.map{var a=$0;a.start+=shift;return a}}
                then.pads=then.pads.mapValues{$0.map{var a=$0;a.start+=shift;return a}}
            }
            s.helixClock=then.clock
            func draw()->MTLTexture {
                let picture=bare ? take.light(size):take.picture(size)
                if bare {stage(time,then,picture)}else{s.plain(take,time,then,picture)}
                return picture
            }
            let still=then.clock==nil && coast==0 && touches.isEmpty && input.live.allSatisfy{$0>=10} && then.midi.values.allSatisfy(\.isEmpty) && then.pads.values.allSatisfy(\.isEmpty)
            guard still,!bare else{return take.scope(draw)}
            let reel=cast.once("stage"){Reel.of((cast.players.filter{$0.track.instrument != chromaID} as [AnyObject])+inserts.sorted{$0.key<$1.key}.flatMap{$0.value.map{$0 as AnyObject}},project,spectrum)}
            return take.recall(Reel.Key(reel:reel.id,size:size,depth:0,time:beat),draw)
        }
        // Silk is so smooth that 8 bits would show their steps.
        var under=bare ? take.light(n,.mips):take.picture(n,.mips)
        stage(t,input,under)
        for (i,coat) in coats.enumerated() {
            let next=i==coats.count-1 ? out:take.picture(n,.mips)
            engine.paint(take,coat,under,paper:paper,alone:false,next,earlier)
            take.done(under)
            under=next
        }
        return true
    }
}

final class Chroma {
    static let engine:Chroma? = {
        do{return try Chroma()}catch{print("Chroma shader error",error);return nil}
    }()
    // One for each pad by itself, one for any mix of them, and the silk.
    private let kernels:[Gpu.Kernel]
    init() throws {
        guard let shared=Gpu.shared else{throw Problem("Missing Metal support")}
        let lib=try shared.library("Chroma"),count=14
        var built=[Result<Gpu.Kernel,Error>?](repeating:nil,count:count)
        let door=NSLock()
        DispatchQueue.concurrentPerform(iterations:count){i in
            let result=Result{()->Gpu.Kernel in
                if i==13 {return try shared.kernel(lib.makeFunction(name:"chromaSilk")!)}
                let values=MTLFunctionConstantValues();var only=Int32(i<12 ? i:-1)
                values.setConstantValue(&only,type:.int,index:0)
                return try shared.kernel(lib.makeFunction(name:"chromaPicture",constantValues:values))
            }
            door.withLock{built[i]=result}
        }
        kernels=try built.map{try $0!.get()}
    }
    // Colors `picture`, a finished stage or the layer of one track, which has
    // room for its small copies. Its alpha stays as it is. `past` gives the same picture some beats ago.
    func paint(_ take:Take,_ coat:ChromaCoat,_ picture:MTLTexture,paper:Bool,alone:Bool,_ out:MTLTexture,_ past:(Double,Int)->MTLTexture) {
        let n=out.width
        var rows=coat.rows
        rows[0]=SIMD4(Float(n),rows[0].y,paper ? 1:0,alone ? 1:0)
        let old=coat.pads.contains(5) ? coat.prints.map{past($0,max(64,n/8*4))}:[picture,picture,picture]
        take.enter("chroma \(n)"){take.mips(picture);take.compute(kernels[Int(rows[0].y)==1 ? coat.pads.first!:12],[out,picture]+old,rows)}
    }
    // The layer of one track with the color of a lane, as the last insert.
    func layer(_ take:Take,_ coat:ChromaCoat?,_ dry:MTLTexture,paper:Bool,_ past:(Double,Int)->MTLTexture)->MTLTexture {
        guard let coat else{return dry}
        let source=take.light(dry.width,.mips),out=take.light(dry.width)
        take.shrink(dry,source)
        paint(take,coat,source,paper:paper,alone:true,out,past)
        return out
    }
    func silk(_ take:Take,_ unit:FXUnit,_ clock:Double,_ level:Double,_ out:MTLTexture) {
        let rounds=unit.looping ? max(1,(unit.length/16).rounded())/unit.length:1/16.0
        take.compute(kernels[13],[out],[SIMD4(Float(out.width),0,0,0),.zero,SIMD4(Float((clock*rounds).truncatingRemainder(dividingBy:1)*tau),Float(level),0,0)])
    }
}

// MARK: Choosing what gets colored
extension Project {
    // Every track from top to bottom, the way the timeline lists them.
    func listed(_ stack:UUID?=nil)->[Int] {
        children(stack).flatMap{n->[Int] in switch n {case .lane(let r):return [r];case .stack(let id):return listed(id)}}
    }
    // The tracks of a Chroma lane that are still there, or nil for the stage.
    func painted(_ r:Int)->[Int]? {tracks[r].paints.map{$0.compactMap(place)}}
    func paintLabel(_ r:Int)->String {
        guard let list=painted(r) else{return "Whole stage"}
        return list.isEmpty ? "Nothing":list.count<3 ? list.map{tracks[$0].name}.joined(separator:" + "):"\(list.count) tracks"
    }
    func paintLine(_ r:Int)->String {painted(r)==nil ? "Colors the whole stage":"Colors "+(painted(r)!.isEmpty ? "nothing":paintLabel(r))}
}
extension Editor {
    // Whole Stage, then every track that draws. Several can be on.
    func paintItems(_ lane:UUID)->[MenuItem] {
        guard let r=p.place(of:lane) else{return []}
        func set(_ change:@escaping(inout [UUID]?)->Void) {
            edit{q in if let r=q.place(of:lane) {change(&q.tracks[r].paints)}}
        }
        let on=p.tracks[r].paints
        let rows=p.listed().filter{!overlays.contains(p.tracks[$0].instrument) && p.tracks[$0].midi != nil}
        return [MenuItem("Whole Stage",on:on==nil){set{$0=nil}},.line]+rows.map{i in
            let id=p.tracks[i].midi!.id
            return MenuItem(p.tracks[i].name,art:.instrument(p.tracks[i].instrument),on:on?.contains(id)==true) {
                set{list in
                    if let at=list?.firstIndex(of:id) {list!.remove(at:at);if list!.isEmpty {list=nil}}
                    else{list=(list ?? [])+[id]}
                }
            }
        }
    }
}
extension PluginView {
    // The rows under the knobs. Each is 22 high, 27 from the next.
    func chromaOptions(_ x:Double,_ y:Double,_ w:Double) {
        let t=track,c=tones[t.color],left=x+58,wide=w-58
        text("Colors",x,y+11,10.5,dim,.semibold)
        let b=R(x:left,y:y,width:wide*0.6-4,height:22),s=R(x:left+wide*0.6,y:y,width:wide*0.4-4,height:22)
        chip(b,desk.p.paintLabel(row)+"  ⌄","What the notes color: the whole stage, or only the tracks you choose",t.paints != nil,c) {
            guard let id=self.track.midi?.id else{return}
            self.desk.showMenu(self.desk.paintItems(id),nil,self,P(x:b.minX,y:b.maxY))
        }
        chip(s,"Step · "+chromaSteps[t.chromaStep].0+"  ⌄","How often the next color comes while a note is held",false,c) {
            self.desk.popUp(chromaSteps.enumerated().map{j,o in (o.0,j==t.chromaStep,{self.change{$0.set("step",j==0 ? nil:Double(j))}})},nil,self,P(x:s.minX,y:s.maxY))
        }
        text("Palette",x,y+38,10.5,dim,.semibold)
        let step=wide/Double(chromaPalettes.count)
        for (j,p) in chromaPalettes.enumerated() {
            let b=R(x:left+step*Double(j),y:y+27,width:step-4,height:22)
            chip(b,p.name,p.hint,j==t.octave,c,9.5) {self.change{$0.set("octave",j==1 ? nil:Double(j))}}
            // Its four colors, along the foot of the chip.
            for k in 0..<4 {box(R(x:b.minX+5+(b.width-10)/4*Double(k),y:b.maxY-4,width:(b.width-10)/4,height:2),p.inks[k],0)}
        }
    }
}

extension Project {
    // Lattice, and a solid that joins it. First the whole stage is colored, then
    // only the solid, then only Lattice, then each in colors of its own, and at
    // the end the stage again, faster and faster.
    static func chromaDemo()->Project {
        var p=Project.latticeDemo().forEditing()
        p.name="Wet Paint";p.tempo=112;p.bars=16;p.kit=0.95
        let back=p.tracks.firstIndex{$0.instrument==latticeID}!,phrase=p.tracks[back].midi!.notes
        p.tracks[back].midi?.notes=phrase+phrase.map{$0.shifted(32)}
        var chords=[Pitch]()
        for bar in 0..<16 {
            for (i,step) in [0,7,14,16,21].enumerated() {
                let at=Double(i)*0.5
                chords.append(Pitch(pitch:[53,50,45,48][bar/2%4]+step,start:Double(bar*4)+at,duration:3.7-at,velocity:0.65))
            }
            for r in 0..<3 {
                p.tracks[r].mute=false
                for k in [[0,4,8,12],[4,12],Array(stride(from:2,to:16,by:4))][r] {
                    let hit=p.tracks[r].hitNote(r,Double(bar*4)+Double(k)/4,Hit(v:k%8==0 ? 0.95:0.7))
                    p.tracks[r].midi?.notes.append(hit)
                }
            }
        }
        // Heard, not seen.
        for r in 0..<3 {p.tracks[r].midi?.regions=nil;p.tracks[r].width=0}
        p.tracks.append(Track(name:"Chords",color:3,instrument:0,volume:0.5,width:0,midi:Part(notes:chords,sound:2)))
        // A pad, the bar it starts in and how many bars it lasts.
        func notes(_ all:[(Int,Double,Double)],_ low:Int=60)->[Pitch] {all.map{Pitch(pitch:low+$0.0,start:$0.1*4,duration:$0.2*4-0.001,velocity:1)}}
        let front=p.tracks.count
        var solid=Track.visual(solidsID)
        solid.midi?.notes=notes([(3,4,2),(10,6,2),(2,8,2),(7,10,1),(5,11,1),(0,12,2),(11,14,1),(4,15,1)])
        p.tracks.append(solid)
        func color(_ name:String,_ on:[Int]?,_ all:[(Int,Int,Double,Double)]) {
            var t=Track.visual(chromaID)
            t.name=name;t.gap=0.5;t.paints=on.map{$0.map{p.tracks[$0].midi!.id}}
            t.midi?.notes=all.flatMap{notes([($0.0,$0.2,$0.3)],48+12*$0.1)}.sorted{$0.start<$1.start}
            p.tracks.append(t)
        }
        color("On Lattice",[back],[(11,1,6,1),(8,3,7,1),(4,2,8,1),(6,0,9,1)])
        color("On Solids",[front],[(1,1,4,1),(4,1,5,1),(0,3,8,1),(1,4,9,1)])
        color("Chroma",nil,[(0,1,0,1),(4,1,1,1),(1,0,2,1),(11,0,3,1),(3,0,10,1),(10,3,11,1),(9,2,12,2),(7,1,14,0.5),(5,4,14.5,0.5),
                            (2,1,15,0.25),(1,1,15.25,0.25),(8,2,15.5,0.25),(11,1,15.75,0.25)])
        for r in stride(from:p.tracks.count-1,through:front,by:-1) {p.place(.lane(r),in:nil,at:0)}
        return p
    }
}
