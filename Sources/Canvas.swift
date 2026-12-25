import AppKit
import Accelerate

let rgbSpace=CGColorSpace(name:CGColorSpace.sRGB)!
let flags=CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
let tau=Double.pi*2
// CoreGraphics keeps stroke colors in a small shared table. With five or more
// contexts drawing at once, one can finish a line in another's color. Export
// workers therefore take turns here. The live stage and editor never exceed three.
private let brush=NSLock()
func rgb(_ value:Int,_ alpha:Double=1)->CGColor {
    CGColor(colorSpace:rgbSpace,components:[Double(value>>16)/255,Double((value>>8)&255)/255,Double(value&255)/255,alpha])!
}
func bitmap(_ size:Int)->CGContext {
    CGContext(data:nil,width:size,height:size,bitsPerComponent:8,bytesPerRow:size*4,space:rgbSpace,bitmapInfo:flags)!
}
extension Scene {
    func render(_ time:Double,size:Int=720,live:[Double]=[10,10,10],midi:[UUID:[Pitch]]=[:],pads:[Int:[Pitch]]=[:])->CGImage {
        paint(time,bitmap(size),live:live,midi:midi,pads:pads).makeImage()!
    }
    // Draws into a zeroed square context. A spinning stage returns a second
    // context, because it resamples the finished picture.
    func paint(_ time:Double,_ ctx:CGContext,live:[Double]=[10,10,10],midi:[UUID:[Pitch]]=[:],pads:[Int:[Pitch]]=[:])->CGContext {
        let size=ctx.width
        if let rift=riftFrame(time,midi,pads),let engine=Rift.engine {
            func stage(_ clock:Double,_ into:CGContext) {
                if rift.bare {return}
                var under=self
                let shift=clock-time
                under.helixClock=helixClock.map{$0+shift}
                // A drum struck after the borrowed moment has not sounded yet.
                under.compose(clock,into,live:live.map{$0+shift<0 ? 10:$0+shift},midi:midi,pads:pads)
            }
            stage(rift.clock,ctx)
            if rift.busy || rift.bare {
                var past:CGContext?
                if let b=rift.broken,b.clock != rift.clock,!rift.bare {past=bitmap(size);stage(b.clock,past!)}
                drawn(engine.draw(rift,ctx,past))
            }
        }else{compose(time,ctx,live:live,midi:midi,pads:pads)}
        return finish(time,ctx)
    }
    // Every instrument that draws, then the masks that restyle them. Rift bends
    // the result, so a crash breaks the masks along with the picture.
    private func compose(_ time:Double,_ ctx:CGContext,live:[Double],midi:[UUID:[Pitch]],pads:[Int:[Pitch]]) {
        guard let masque=masqueFrame(time,midi,pads),let engine=Masque.engine else{
            gather(time,ctx,live:live,midi:midi,pads:pads);return
        }
        if !masque.bare {gather(time,ctx,live:live,midi:midi,pads:pads)}
        if masque.bare || !masque.layers.isEmpty {drawn(engine.draw(masque,ctx))}
    }
    private func gather(_ time:Double,_ ctx:CGContext,live:[Double],midi:[UUID:[Pitch]],pads:[Int:[Pitch]]) {
        if layers.isEmpty || !stackLayers(time,ctx,FXInput(live:live,midi:midi,pads:pads,clock:helixClock,audition:audition)) {
            instrumentsOnly(time,ctx,live:live,midi:midi,pads:pads)
        }
    }
    // Every instrument, before inserts, Rift and the master effects.
    func instrumentsOnly(_ time:Double,_ ctx:CGContext,live:[Double],midi:[UUID:[Pitch]],pads:[Int:[Pitch]]) {
        let p=project,size=ctx.width,n=Double(size)
        let helix=visualData(helixID,time,midi,pads)
        let lattice=visualData(latticeID,time,midi,pads)
        let rosette=rosettePage(time,midi,pads)
        let loom=loomPage(time,midi,pads)
        let swarm=murmurSky(time,midi,pads)
        let solids=shapeStage(solidsID,time,midi,pads)
        let pop=shapeStage(popID,time,midi,pads)
        let passage=passageView(time,midi,pads)
        let mixed = !visualOnly
        var paths=[E](), styles=[Style](), others=[(Int,Double,Double)]()
        var parts=[(Int,Pitch,Double)]()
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
                        parts.append((r,note,age))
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
                others.append((r,Double((Float(time)-e.t)/e.d),Double(e.w)))
            } else if let e=row.first(where:{$0.t>Float(time)}) {
                others.append((r,1-min(1,(Double(e.t)-time)/4),Double(e.w)))
            }
        }
        let nova=p.tracks.contains(where:{$0.instrument==6})
        let waterData=p.tracks.contains(where:{$0.instrument==7 || $0.instrument==8}) ? water(time,live,midi,pads):nil
        if ((helix==nil && lattice==nil && rosette==nil && loom==nil && swarm==nil && solids==nil && pop==nil && passage==nil) || mixed) && (waterData==nil || !paths.isEmpty || Tide.engine==nil) && !(bare && paths.isEmpty) {
            rush(ctx.data!.assumingMemoryBound(to:UInt8.self),Int32(size),Int32(ctx.bytesPerRow),paths,Int32(paths.count),Float(time),styles,p.score)
        }
        var sky=false
        if let data=waterData,let tide=Tide.engine {
            sky=true
            drawn(tide.draw(data,ctx,!paths.isEmpty,nova ? novaBursts(time,live,midi,pads,sky:true):[]))
        }
        // Each engine adds to the picture so far, or starts a new one if it is empty.
        var painted=mixed
        if let passage,let engine=TunnelEngine.shared {drawn(engine.draw(passage,ctx,painted));painted=true}
        if let helix,let engine=Helix.engine {drawn(engine.draw(helix,ctx,painted));painted=true}
        if let lattice,let engine=Helix.engine {drawn(engine.draw(lattice,ctx,painted,symmetry:true));painted=true}
        let shared=renderingSolo() && !(others.isEmpty && parts.isEmpty)
        if shared {brush.lock()}
        ctx.saveGState()
        ctx.translateBy(x:n/2,y:n/2); ctx.scaleBy(x:n/1080,y:n/1080)
        ctx.setLineCap(.round);ctx.setLineJoin(.round)
        ctx.setBlendMode(.plusLighter)
        for (r,u,w) in others {paint(ctx,r,time,u,w)}
        for (r,note,age) in parts {
            let track=p.tracks[r]
            let u=min(1,age/note.duration), pitch=Double(note.pitch)
            let amount=track.volume*note.velocity*min(1,(note.duration+0.16-age)/0.16)
            let scale=0.45+pitch/122
            ctx.saveGState()
            ctx.setAlpha(amount)
            ctx.rotate(by:pitch*tau/31)
            ctx.scaleBy(x:scale,y:scale)
            paint(ctx,r,time,u,0.34+0.58*amount)
            ctx.restoreGState()
        }
        ctx.restoreGState()
        if shared {ctx.flush();brush.unlock()}
        if nova && !sky {
            let bursts=novaBursts(time,live,midi,pads)
            if !bursts.isEmpty,let engine=Nova.engine {drawn(engine.draw(bursts,ctx))}
        }
        if let swarm,let engine=Murmur.engine {drawn(engine.draw(swarm,ctx,painted));painted=true}
        if let solids,let engine=Solids.engine {drawn(engine.draw(solids,ctx,painted,pop:false));painted=true}
        if let pop,let engine=Solids.engine {drawn(engine.draw(pop,ctx,painted,pop:true));painted=true}
        // Paper goes under the finished light-on-black picture, never over it.
        if let rosette,let engine=Rosette.engine {drawn(engine.draw(rosette,ctx,painted));painted=true}
        if let loom,let engine=Loom.engine {drawn(engine.draw(loom,ctx,painted));painted=true}
    }
    private func finish(_ time:Double,_ ctx:CGContext)->CGContext {
        let p=project,size=ctx.width
        if p.glow>0 {
            ctx.flush()
            let small=bitmap(size/4),pixels=ctx.data!.assumingMemoryBound(to:UInt8.self)
            shrink4(pixels,Int32(ctx.bytesPerRow),Int32(size),small.data!.assumingMemoryBound(to:UInt8.self),Int32(small.bytesPerRow))
            var a=vImage_Buffer(data:small.data,height:UInt(size/4),width:UInt(size/4),rowBytes:small.bytesPerRow)
            let tmp=bitmap(size/4)
            var b=vImage_Buffer(data:tmp.data,height:a.height,width:a.width,rowBytes:tmp.bytesPerRow)
            let d=UInt32(size/95)*2+1
            let tile=vImage_Flags(kvImageEdgeExtend | (renderingSolo() ? kvImageDoNotTile:0))
            vImageBoxConvolve_ARGB8888(&a,&b,nil,0,0,d,d,nil,tile)
            vImageBoxConvolve_ARGB8888(&b,&a,nil,0,0,d,d,nil,tile)
            addGlow4(pixels,Int32(ctx.bytesPerRow),Int32(size),small.data!.assumingMemoryBound(to:UInt8.self),Int32(small.bytesPerRow),p.glow)
        }
        if p.spin==0 {return ctx}
        ctx.flush()
        let rotated=bitmap(size)
        let angle=time*tau*p.spin/16, zoom=max(1,abs(cos(angle))+abs(sin(angle)))
        spinStage(ctx.data!.assumingMemoryBound(to:UInt8.self),Int32(ctx.bytesPerRow),rotated.data!.assumingMemoryBound(to:UInt8.self),Int32(rotated.bytesPerRow),Int32(size),angle,zoom)
        return rotated
    }
    private func paint(_ g:CGContext,_ r:Int,_ t:Double,_ u:Double,_ weight:Double){
        let tr=project.tracks[r].animated(t),c=tones[tr.color],k=Double(r%3)
        let phase=u+0.13*tr.drive*sin(tau*u)
        let lift=sin(.pi*phase), pulse=exp(-min(u,1-u)*17)
        let h=tr.height*tr.value(t),w=tr.width*weight*(1+0.42*pulse)
        let radius=163+114*k, motion=t*tau/32*tr.drive
        let amp=lift*h*tr.gap
        func point(_ a:Double,_ d:Double)->CGPoint {CGPoint(x:cos(a)*d,y:sin(a)*d)}
        func dot(_ pt:CGPoint,_ d:Double,_ alpha:Double) {
            g.setFillColor(rgb(c,alpha));g.fillEllipse(in:CGRect(x:pt.x-d,y:pt.y-d,width:d*2,height:d*2))
        }
        func trace(_ path:CGPath,_ d:Double,_ alpha:Double){
            for (width,opacity) in [(d*2.8,alpha*0.09),(d,alpha),(d*0.34,alpha*0.65)] {
                g.setStrokeColor(rgb(c,opacity));g.setLineWidth(max(0.3,width));g.addPath(path);g.strokePath()
            }
        }
        g.saveGState()
        defer{g.restoreGState()}
        switch tr.instrument {
        case 1:
            for j in -4...4 {
                let path=CGMutablePath()
                for i in 0...220 {
                    let x=Double(i)/220
                    let a=sin(.pi*x)*(80+110*k)*(0.1+amp)
                    let y=a*sin(tau*(x*(k+1)+motion/tau)+Double(j)*0.16)
                    let pt=CGPoint(x:x*1080-540,y:y)
                    if i==0{path.move(to:pt)}else{path.addLine(to:pt)}
                }
                trace(path,j==0 ? 7*w : 2*w,j==0 ? 0.85:0.29)
                g.scaleBy(x:1,y:-1)
                trace(path,j==0 ? 7*w : 2*w,j==0 ? 0.85:0.29)
                g.scaleBy(x:1,y:-1)
            }
        case 2:
            g.rotate(by:motion*(k+1)+k*tau/3)
            for i in 0..<5 {
                let ry=radius*(0.085+0.43*amp),rx=radius*(1+0.11*pulse)
                trace(CGPath(ellipseIn:CGRect(x:-rx,y:-ry,width:2*rx,height:2*ry),transform:nil),2*w,0.48)
                let a=phase*tau+Double(i)*tau/5
                let pt=CGPoint(x:rx*cos(a),y:ry*sin(a))
                dot(pt,25*w,0.13);dot(pt,11*w,0.95)
                g.rotate(by:.pi/5)
            }
        case 3:
            g.rotate(by:motion/2)
            for j in 0...6 {
                let path=CGMutablePath()
                for i in 0...360 {
                    let a=Double(i)*tau/360
                    let d=(radius+Double(j)*7)*(1-0.64*lift+0.68*amp*cos(4*a+k*0.33+Double(j)*0.06))
                    let q=point(a,d)
                    if i==0{path.move(to:q)}else{path.addLine(to:q)}
                }
                trace(path,(j==0 ? 5:2)*w,j==0 ? 0.8:0.28)
            }
        case 4:
            for i in 1...420 {
                let v=Double(i),z=(v*0.618034+t*0.077*tr.drive+0.12*phase).truncatingRemainder(dividingBy:1)
                let a=v*2.39996+motion*(1-z)+k*2
                let d=(22+34*k+amp*45)/(1.06-z)
                let q=point(a,d)
                dot(q,max(0.7,w*d/59),min(1,0.2+z*z))
                if z>0.64 { dot(q,w*d/23,0.09) }
            }
        default:
            for j in 0..<5 {
                let a=motion+k*0.6+amp*0.6+Double(j)*0.09
                let b=a*0.63+0.8, d=(radius-Double(j)*20)*(0.48+amp*0.39)
                var pts=[CGPoint]()
                for i in 0..<8 {
                    let x=i&1==0 ? d:-d, y=i&2==0 ? d:-d, z=i&4==0 ? d:-d
                    let f=x*sin(a)+z*cos(a),depth=f*cos(b)-y*sin(b)
                    let s=1300/(1540-depth)
                    pts.append(CGPoint(x:s*(x*cos(a)-z*sin(a)),y:s*(f*sin(b)+y*cos(b))))
                }
                let path=CGMutablePath()
                for i in 0..<8 {for bit in [1,2,4] where i&bit==0 {path.move(to:pts[i]);path.addLine(to:pts[i+bit])}}
                trace(path,(j==0 ? 5:2)*w,j==0 ? 0.85:0.23)
            }
        }
    }
}
