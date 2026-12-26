import AppKit
import Metal

let rgbSpace=CGColorSpace(name:CGColorSpace.sRGB)!
let flags=CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
let tau=Double.pi*2
func rgb(_ value:Int,_ alpha:Double=1)->CGColor {
    CGColor(colorSpace:rgbSpace,components:[Double(value>>16)/255,Double((value>>8)&255)/255,Double(value&255)/255,alpha])!
}
func bitmap(_ size:Int)->CGContext {
    CGContext(data:nil,width:size,height:size,bitsPerComponent:8,bytesPerRow:size*4,space:rgbSpace,bitmapInfo:flags)!
}
extension Scene {
    func render(_ time:Double,size:Int=720,live:[Double]=[10,10,10],midi:[UUID:[Pitch]]=[:],pads:[Int:[Pitch]]=[:])->CGImage {
        (Take.still(size){picture($0,time,playing(live,midi,pads),$1)} ?? bitmap(size)).makeImage()!
    }
    func playing(_ live:[Double]=[10,10,10],_ midi:[UUID:[Pitch]]=[:],_ pads:[Int:[Pitch]]=[:])->FXInput {
        FXInput(live:live,midi:midi,pads:pads,clock:helixClock,audition:audition)
    }
    // Adds a finished picture to a frame in the making. Every level paints the
    // one below it into a picture of its own, or straight into `out` when it
    // has nothing to do: master effects, Rift, masks, inserts, instruments.
    func picture(_ take:Take,_ time:Double,_ input:FXInput,_ out:MTLTexture) {
        let p=project
        guard p.glow>0 || p.spin != 0,let stage=Stage.engine else{bend(take,time,input,out);return}
        let raw=take.picture(out.width)
        bend(take,time,input,raw)
        stage.finish(take,raw,glow:p.glow,angle:p.spin==0 ? 0:time*tau*p.spin/16,out)
        take.done(raw)
    }
    private func bend(_ take:Take,_ time:Double,_ input:FXInput,_ out:MTLTexture) {
        guard let rift=riftFrame(time,input.midi,input.pads),let engine=Rift.engine else{dress(take,time,input,out);return}
        func stage(_ clock:Double,_ into:MTLTexture) {
            var under=self,past=input
            let shift=clock-time
            under.helixClock=helixClock.map{$0+shift};past.clock=under.helixClock
            // A drum struck after the borrowed moment has not sounded yet.
            past.live=input.live.map{$0+shift<0 ? 10:$0+shift}
            under.dress(take,clock,past,into)
        }
        if rift.busy || rift.bare {engine.encode(take,rift,stage,out)}else{stage(rift.clock,out)}
    }
    // Every instrument that draws, then the masks that restyle them. Rift bends
    // the result, so a crash breaks the masks along with the picture.
    private func dress(_ take:Take,_ time:Double,_ input:FXInput,_ out:MTLTexture) {
        guard let masque=masqueFrame(time,input.midi,input.pads),let engine=Masque.engine,masque.bare || !masque.layers.isEmpty else{
            gather(take,time,input,out);return
        }
        engine.encode(take,masque,masque.bare ? nil:{self.gather(take,time,input,$0)},out)
    }
    // The instruments through their inserts, then the colors of Chroma over all
    // of them.
    private func gather(_ take:Take,_ time:Double,_ input:FXInput,_ out:MTLTexture) {
        if !wash(take,time,input,out) {plain(take,time,input,out)}
    }
    func plain(_ take:Take,_ time:Double,_ input:FXInput,_ out:MTLTexture) {
        if !stackLayers(take,time,input,out) {ensemble(take,time,input,out)}
    }
    // Every instrument, before Rift and the master effects. `frame` brings the
    // tracks whose inserts sound now. `over` is one of those tracks, which will
    // lie over other instruments and has to say what it hides.
    func ensemble(_ take:Take,_ time:Double,_ input:FXInput,_ out:MTLTexture,_ frame:FXFrame?=nil,ground start:FXFrame.Ground = .none) {
        let p=project,live=input.live,midi=input.midi,pads=input.pads
        func on(_ id:Int)->Bool {!cast.playing(id).isEmpty}
        // Each step paints over the picture so far, or starts one. Steps that
        // work in place add to it as it is.
        var steps=[(name:String,inPlace:Bool,draw:(MTLTexture?,MTLTexture)->Void)]()
        // Light would not show on a white page, so what comes after one is laid
        // over it like a layer.
        var paged=false,ground=FXFrame.Ground.none,there=Set<Int>()
        let over=start != .none
        func add(_ name:String,_ kind:Int,_ draw:@escaping(MTLTexture?,MTLTexture)->Void) {
            if paged,let frame {steps.append((name,false,{under,to in frame.lay(kind,under,to,last:to===out){draw(take.blank,$0)}}))}
            else{steps.append((name,false,draw))}
            if name=="night" {ground = .night}else{ground = .others;there.insert(kind)}
        }
        // Tracks with inserts stand where their instrument stands without them.
        func stand(_ kinds:ClosedRange<Int>) {
            guard let frame else{return}
            for i in frame.layers.indices where kinds.contains(p.tracks[frame.layers[i].host].instrument) {
                let id=p.tracks[frame.layers[i].host].instrument
                let after=paged,on=there.contains(id) && Staging.of(id) != nil ? FXFrame.Ground.floor:ground
                if frame.page(i,on) {paged=true}
                steps.append(("inserts",false,{under,to in frame.lay(i,under,on,paged:after,to,last:to===out)}))
                ground = .others;there.insert(id)
            }
        }
        var paths=[E](),voices=[Int:[Voice]]()
        var styles=[Style](repeating:Style(drive:0,gap:0,red:0,green:0,blue:0),count:p.tracks.count)
        for player in cast.players where player.track.instrument<6 {
            let r=player.row,tr=player.at(time),tall=tr.height*player.value(time)
            let c=tones[tr.color]
            styles[r]=Style(drive:Float(tr.drive),gap:Float(tr.gap),red:Float(c>>16),green:Float((c>>8)&255),blue:Float(c&255))
            if r>=3,let m=tr.midi {
                guard tr.volume>0 else {continue}
                let played=midi[m.id] ?? []
                func add(_ note:Pitch,_ offset:Double){
                    let age=time-note.start-offset
                    if tr.instrument==0 {
                        guard age >= -4 && age<=note.duration+0.22 else{return}
                        let height=Double(note.pitch)*2.8+38
                        let v=tall*height*(0.5+note.velocity*0.6)
                        let w=tr.width*tr.volume*(0.28+note.velocity*0.6)
                        paths.append(E(r:Int32(r),t:Float(note.start+offset),d:Float(max(0.1,note.duration)),peak:Float(v),w:Float(w)))
                    }else if age>=0 && age<note.duration+0.16 {
                        let amount=tr.volume*note.velocity*min(1,(note.duration+0.16-age)/0.16),pitch=Double(note.pitch)
                        voices[tr.instrument,default:[]].append(tr.voice(r,time,tall,min(1,age/note.duration),0.34+0.58*amount,
                                                                         turn:pitch*tau/31,size:0.45+pitch/122,strength:amount))
                    }
                }
                for note in player.notes.near(time,back:0.22,ahead:tr.instrument==0 ? 4:0,lap:lap) where !played.contains(where:{$0.id==note.id}) {
                    add(note,0)
                    if p.looping {
                        if note.end+0.22>p.length {add(note,-p.length)}
                        if time+4>=p.length {add(note,p.length)}
                    }
                }
                for note in played {add(note,0)}
                continue
            }
            var row=nearby(r,time)
            if live[r]<1.5 {
                let t=Float(time-live[r])
                row.removeAll{$0.t<=t && $0.t+$0.d>t || ($0.t>=t && $0.t<t+1.5)}
                row.append(E(r:Int32(r),t:t,d:1.5,peak:Float([236,305,160][r]),w:1.2))
            }
            if tr.instrument==0 {
                let scale=Float(tall)
                for var e in row {
                    e.peak*=scale;e.w*=Float(tr.width);paths.append(e)
                }
            } else if let e=row.last(where:{$0.t<=Float(time) && $0.t+$0.d>Float(time)}) {
                voices[tr.instrument,default:[]].append(tr.voice(r,time,tall,Double((Float(time)-e.t)/e.d),Double(e.w)))
            } else if let e=row.first(where:{$0.t>Float(time)}) {
                voices[tr.instrument,default:[]].append(tr.voice(r,time,tall,1-min(1,(Double(e.t)-time)/4),Double(e.w)))
            }
        }
        // What the stage is like does not change when a track of it is drawn apart.
        let mixed = !(frame?.scene ?? self).visualOnly,stars=on(6),lake=on(7) || on(8) ? water(time,live,midi,pads):nil
        let wet=lake != nil || frame?.layers.contains{(7...8).contains(p.tracks[$0.host].instrument)}==true
        let helix=visualData(helixID,time,midi,pads),lattice=visualData(latticeID,time,midi,pads)
        let passage=passageView(time,midi,pads),swarm=murmurSky(time,midi,pads)
        let solids=shapeStage(solidsID,time,midi,pads),pop=shapeStage(popID,time,midi,pads)
        let rosette=rosettePage(time,midi,pads),loom=loomPage(time,midi,pads),words=wordPage(time,midi,pads)
        // Pictures that mix with others stand on the night sky, and on black
        // when they are drawn alone for an effect.
        let sets=stagings.compactMap{s in diorama(s,time,input,guest:start == .floor).map{(s,$0)}}
        let empty=frame==nil && sets.isEmpty && helix==nil && lattice==nil && passage==nil && swarm==nil && solids==nil && pop==nil && rosette==nil && loom==nil && words==nil
        if (!wet || !paths.isEmpty) && (mixed || empty),let engine=Stage.engine {
            if bare && paths.isEmpty {add("night",0){take.clear($1,over ? 0:1)}}
            else{
                let flying=arcs(paths,Float(time),styles,p.score),night=nightly
                add(paths.isEmpty ? "night":"rush",0){engine.rush(take,flying,night:night,layer:over,$1)}
            }
        }
        stand(0...0)
        if let lake,let engine=Tide.engine {
            let bursts=stars ? novaBursts(time,live,midi,pads,sky:true):[]
            add("water",7){engine.encode(take,lake,bursts,$0,$1)}
        }
        stand(7...8)
        if let passage,let engine=TunnelEngine.shared {add("passage",passageID){engine.encode(take,passage,$0,$1)}}
        stand(passageID...passageID)
        // Solid things say what they hide when they do not go straight over the rest.
        func models(_ front:Bool) {
            for s in stagings where s.front==front {
                if let set=sets.first(where:{$0.0.id==s.id})?.1,let engine=Backlot.engine {
                    let layer=over || paged
                    add(s.name,s.id){engine.encode(take,set,$0,$1,layer:layer,shared:start == .floor)}
                }
                stand(s.id...s.id)
            }
        }
        models(false)
        if let helix,let engine=Helix.engine {add("helix",helixID){engine.encode(take,helix,symmetry:false,$0,$1)}}
        stand(helixID...helixID)
        if let lattice,let engine=Helix.engine {add("lattice",latticeID){engine.encode(take,lattice,symmetry:true,$0,$1)}}
        stand(latticeID...latticeID)
        if !voices.isEmpty,let engine=Stage.engine {
            if paged {add("lines",1){engine.lines(take,voices,fresh:true,$1)}}
            else{steps.append(("lines",true,{engine.lines(take,voices,fresh:$0==nil || $0===take.blank,$1)}))}
        }
        stand(1...5)
        if stars && lake==nil,let engine=Nova.engine {
            let bursts=novaBursts(time,live,midi,pads)
            if !bursts.isEmpty {add("nova",6){engine.encode(take,bursts,$0 ?? take.blank,$1)}}
        }
        stand(6...6)
        if let swarm,let engine=Murmur.engine {add("murmur",murmurID){engine.encode(take,swarm,$0,$1)}}
        stand(murmurID...murmurID)
        for (stage,id) in [(solids,solidsID),(pop,popID)] {
            // Nothing sounds: the picture under it is already finished.
            if let stage,let engine=Solids.engine,stage.count>0 || steps.isEmpty {
                let layer=over || paged
                add(id==popID ? "pop":"solids",id){engine.encode(take,stage,pop:id==popID,$0,$1,layer:layer)}
            }
            stand(id...id)
        }
        models(true)
        // Paper goes under the finished light-on-black picture, never over it.
        if let rosette,let engine=Rosette.engine {add("rosette",rosetteID){engine.encode(take,rosette,$0,$1)}}
        stand(rosetteID...rosetteID)
        if let loom,let engine=Loom.engine {add("loom",loomID){engine.encode(take,loom,$0,$1)}}
        stand(loomID...loomID)
        // Words stand in front of everything, so that they can always be read.
        if let words,let engine=Typesetter.engine {
            let layer=over || paged
            add("words",textID){engine.encode(take,words,$0,$1,layer:layer)}
        }
        stand(textID...textID)

        guard !steps.isEmpty else{take.clear(out,over ? 0:1);return}
        // From the last step that needs a sheet of its own, all share `out`.
        let last=steps.lastIndex{!$0.inPlace} ?? 0
        var base:MTLTexture?
        for (i,step) in steps.enumerated() {
            let next=step.inPlace && base != nil ? base!:i>=last ? out:take.picture(out.width)
            take.enter("\(step.name) \(out.width)"){step.draw(base ?? (over ? take.blank:nil),next)}
            take.drew(out.width*out.height)
            if base===next {continue}
            if let base {take.done(base)}
            base=next
        }
    }
}
