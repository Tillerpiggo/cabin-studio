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
    private func gather(_ take:Take,_ time:Double,_ input:FXInput,_ out:MTLTexture) {
        if layers.isEmpty || !stackLayers(take,time,input,out) {ensemble(take,time,input,out)}
    }
    // Every instrument, before inserts, Rift and the master effects.
    func ensemble(_ take:Take,_ time:Double,_ input:FXInput,_ out:MTLTexture) {
        let p=project,live=input.live,midi=input.midi,pads=input.pads
        // Each step paints over the picture so far, or starts one. Steps that
        // are `inPlace` add to it where it is.
        var steps=[(inPlace:Bool,draw:(MTLTexture?,MTLTexture)->Void)]()
        func add(_ draw:@escaping(MTLTexture?,MTLTexture)->Void) {steps.append((false,draw))}
        var paths=[E](),styles=[Style](),voices=[Int:[Voice]]()
        for (r,source) in p.tracks.enumerated() {
            let tr=source.animated(time)
            let c=tones[tr.color]
            styles.append(Style(drive:Float(tr.drive),gap:Float(tr.gap),red:Float(c>>16),green:Float((c>>8)&255),blue:Float(c&255)))
            if tr.instrument>=6 {continue}
            if r>=3,let m=tr.midi {
                guard p.enabled(r),tr.volume>0 else {continue}
                let played=midi[m.id] ?? []
                func add(_ note:Pitch,_ offset:Double){
                    let age=time-note.start-offset
                    if tr.instrument==0 {
                        guard age >= -4 && age<=note.duration+0.22 else{return}
                        let height=Double(note.pitch)*2.8+38
                        let v=tr.height*tr.value(time)*height*(0.5+note.velocity*0.6)
                        let w=tr.width*tr.volume*(0.28+note.velocity*0.6)
                        paths.append(E(r:Int32(r),t:Float(note.start+offset),d:Float(max(0.1,note.duration)),peak:Float(v),w:Float(w)))
                    }else if age>=0 && age<note.duration+0.16 {
                        let amount=tr.volume*note.velocity*min(1,(note.duration+0.16-age)/0.16),pitch=Double(note.pitch)
                        voices[tr.instrument,default:[]].append(tr.voice(r,time,min(1,age/note.duration),0.34+0.58*amount,
                                                                         turn:pitch*tau/31,size:0.45+pitch/122,strength:amount))
                    }
                }
                for note in m.notes where !played.contains(where:{$0.id==note.id}) {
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
            if live[r]<1.5 && p.enabled(r) {
                let t=Float(time-live[r])
                row.removeAll{$0.t<=t && $0.t+$0.d>t || ($0.t>=t && $0.t<t+1.5)}
                row.append(E(r:Int32(r),t:t,d:1.5,peak:Float([236,305,160][r]),w:1.2))
            }
            if tr.instrument==0 {
                let scale=Float(tr.height*tr.value(time))
                for var e in row {
                    e.peak*=scale;e.w*=Float(tr.width);paths.append(e)
                }
            } else if let e=row.last(where:{$0.t<=Float(time) && $0.t+$0.d>Float(time)}) {
                voices[tr.instrument,default:[]].append(tr.voice(r,time,Double((Float(time)-e.t)/e.d),Double(e.w)))
            } else if let e=row.first(where:{$0.t>Float(time)}) {
                voices[tr.instrument,default:[]].append(tr.voice(r,time,1-min(1,(Double(e.t)-time)/4),Double(e.w)))
            }
        }
        let mixed = !visualOnly,wet=p.tracks.contains{$0.instrument==7 || $0.instrument==8}
        let stars=p.tracks.contains{$0.instrument==6},lake=wet ? water(time,live,midi,pads):nil
        let helix=visualData(helixID,time,midi,pads),lattice=visualData(latticeID,time,midi,pads)
        let passage=passageView(time,midi,pads),swarm=murmurSky(time,midi,pads)
        let solids=shapeStage(solidsID,time,midi,pads),pop=shapeStage(popID,time,midi,pads)
        let rosette=rosettePage(time,midi,pads),loom=loomPage(time,midi,pads)
        // Pictures that mix with others stand on the night sky, and on black
        // when they are drawn alone for an effect.
        let empty=helix==nil && lattice==nil && passage==nil && swarm==nil && solids==nil && pop==nil && rosette==nil && loom==nil
        if (lake==nil || !paths.isEmpty) && (mixed || empty),let engine=Stage.engine {
            if bare && paths.isEmpty {steps.append((false,{take.clear($1)}))}
            else{
                let flying=arcs(paths,Float(time),styles,p.score),night=nightly
                add{engine.rush(take,flying,night:night,$1)}
            }
        }
        if let lake,let engine=Tide.engine {
            let bursts=stars ? novaBursts(time,live,midi,pads,sky:true):[]
            add{engine.encode(take,lake,bursts,$0,$1)}
        }
        if let passage,let engine=TunnelEngine.shared {add{engine.encode(take,passage,$0,$1)}}
        if let helix,let engine=Helix.engine {add{engine.encode(take,helix,symmetry:false,$0,$1)}}
        if let lattice,let engine=Helix.engine {add{engine.encode(take,lattice,symmetry:true,$0,$1)}}
        if !voices.isEmpty,let engine=Stage.engine {steps.append((true,{engine.lines(take,voices,fresh:$0==nil,$1)}))}
        if stars && lake==nil,let engine=Nova.engine {
            let bursts=novaBursts(time,live,midi,pads)
            if !bursts.isEmpty {add{engine.encode(take,bursts,$0 ?? take.blank,$1)}}
        }
        if let swarm,let engine=Murmur.engine {add{engine.encode(take,swarm,$0,$1)}}
        for (stage,flat) in [(solids,false),(pop,true)] {
            // Nothing sounds: the picture under it is already finished.
            if let stage,let engine=Solids.engine,stage.count>0 || steps.isEmpty {add{engine.encode(take,stage,pop:flat,$0,$1)}}
        }
        // Paper goes under the finished light-on-black picture, never over it.
        if let rosette,let engine=Rosette.engine {add{engine.encode(take,rosette,$0,$1)}}
        if let loom,let engine=Loom.engine {add{engine.encode(take,loom,$0,$1)}}

        guard !steps.isEmpty else{take.clear(out);return}
        // From the last step that needs a sheet of its own, all share `out`.
        let last=steps.lastIndex{!$0.inPlace} ?? 0
        var base:MTLTexture?
        for (i,step) in steps.enumerated() {
            if step.inPlace,let base {step.draw(base,base);continue}
            let next=i>=last ? out:take.picture(out.width)
            step.draw(base,next)
            if let base {take.done(base)}
            base=next
        }
    }
}
