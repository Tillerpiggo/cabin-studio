import AppKit

let bassKeys=[24,36,48]
let bassNames=["Synth","MIDI","Audio"]
let bassLabels=["Quake","Foam","Speed","Release"]
let bassHints=["Surface displacement","Crest and spray brightness","Water movement speed","How long the water rings after release"]

func hertz(_ key:Int)->Double {440*exp2((Double(key)-69)/12)}
func bassToken(_ id:UUID)->UInt64 {UInt64(bitPattern:Int64(id.hashValue)) | 1}
extension Track {
    var bassSource:Int {clamp(bassMode ?? 0,0,2)}
    var audibleBass:Bool {instrument==8 && bassSource==0}
}

// One phase-continuous three-band analysis per backing file. Audio runs at
// the file's own rate, independent of the project's beat grid.
final class Analysis {
    var bins:[Float]?
    func spectrum(_ clip:Clip)->[Float] {
        if let bins {return bins}
        let ticks=Int(ceil(clip.duration*120))
        var data=[Float](repeating:0,count:9*ticks)
        bassSpectrum(clip.samples,Int32(clip.samples.count/2),clip.rate,&data,Int32(ticks))
        bins=data
        return data
    }
}

struct Tremor {
    var band=[SIMD4<Float>](repeating:.zero,count:3)
    var color=SIMD3<Float>.zero,gain:Float=0,foam:Float=0,peak:Float=0,hz:Float=0
    var on=false
    mutating func push(_ i:Int,_ hz:Double,_ level:Double,_ angle:Double,_ tr:Track) {
        let a=Float(level*tr.height)
        guard a>0.0001 else{return}
        let c=tones[tr.color]
        if a>peak {peak=a;self.hz=Float(hz)}
        if a>band[i].w {
            band[i].y=Float(hz);band[i].z=Float(angle);band[i].w=a
        }
        band[i].x+=a*a
        let rgb=SIMD3<Float>(Float(c>>16),Float((c>>8)&255),Float(c&255))/255
        color+=rgb*rgb*SIMD3<Float>(repeating:a)
        gain+=a;foam+=Float(tr.width)*a
    }
    var uniforms:[SIMD4<Float>] {
        let weight=max(0.0001,gain)
        return band.map{var b=$0;b.x=1.72*tanh(sqrt(b.x)/1.36);return b}+[SIMD4<Float>(color/weight,foam/weight)]
    }
}
extension Scene {
    func bassAt(_ t:Double,_ live:[UUID:[Pitch]],_ pads:[Int:[Pitch]])->Tremor{
        var state=Tremor()
        let seconds=60/project.tempo
        for player in cast.playing(8) {
            let r=player.row,rings=2.3/seconds
            var tr=player.at(t)
            tr.height *= player.value(t)
            state.on=true
            let rate=0.25+0.75*tr.drive
            if tr.bassSource==2 {
                let f=t*seconds*120
                let index=Int(f)*9
                guard index>=0,index+8<spectrum.count else{continue}
                let frac=Float(f-floor(f))
                for i in 0..<3 {
                    let k=index+i*3
                    let l=k+9<spectrum.count ? k+9:k
                    let hz=Double(spectrum[k+1]+frac*(spectrum[l+1]-spectrum[k+1]))
                    var a=Double(spectrum[k]+frac*(spectrum[l]-spectrum[k]))
                    let history=Int(tr.gap*18)
                    if history>0 {
                        for h in 1...history where index>=h*9 {
                            a=max(a,Double(spectrum[k-h*9])*(1-Double(h)/Double(history+1)))
                        }
                    }
                    let phase=Double(spectrum[k+2])+Double(frac)*tau*(1+hz*0.044)/120
                    let angle=phase+tau*(rate-1)*t*seconds*[2.4,4.1,7.2][i]
                    let level=1.2*(1-exp(-a*project.backing*tr.volume*10))
                    state.push(i,hz,level,angle,tr)
                }
                continue
            }
            func excite(_ pitch:Int,_ velocity:Double,_ age:Double,_ duration:Double) {
                let a=age*seconds
                let release=(age-duration)*seconds
                guard a>=0,release<2.3 else{return}
                let tail=exp(-max(0,release)*5.3/(0.14+tr.gap))
                let amp=velocity*tail*(1+0.34*exp(-a*9))*(r>=3 && tr.bassSource==1 ? tr.volume:1)
                let f=hertz(pitch),hz=clamp(f,18,215)
                let body=clamp((hz-33)/21,0,1),high=clamp((hz-80)/29,0,1)
                let angle=tau*(1+0.044*hz)*rate*a
                for (i,w) in [1-body,body-high,high].enumerated() where w>0 {
                    state.push(i,f,amp*sqrt(w),angle,tr)
                }
            }
            func hit(_ pitch:Int,_ start:Double,_ v:Double,_ d:Double) {
                guard start<project.length else{return}
                if t>=start {excite(pitch,v,t-start,d)}
                if project.looping {excite(pitch,v,t-start+project.length,d)}
            }
            if let part=tr.midi {
                let held=live[part.id] ?? []
                if (held.isEmpty && pads[r]==nil) || !audition {
                    for e in player.notes.near(t,back:rings,lap:lap) where !held.contains(where:{$0.id==e.id}) {hit(e.pitch,e.start,e.velocity,e.duration)}
                }
                for e in pads[r] ?? [] {excite(bassKeys[r],e.velocity,t-e.start,0.42)}
                for e in held {excite(e.pitch,e.velocity,t-e.start,e.duration)}
            } else {
                if pads[r]==nil || !audition {
                    for n in player.notes.near(t,back:rings,lap:lap) {hit(bassKeys[r],n.start,n.velocity,0.42)}
                }
                for e in pads[r] ?? [] {excite(bassKeys[r],e.velocity,t-e.start,0.42)}
            }
        }
        return state
    }
    func synthNotes(_ ignore:Set<UUID>)->[BassNote] {
        let heard=project.heard()
        var out=[BassNote]()
        for r in project.tracks.indices where heard[r] {out+=voices(r,ignore)}
        return out.sorted{$0.t<$1.t}
    }
    // What the synth plays for one lane, in time order.
    func voices(_ r:Int,_ ignore:Set<UUID>)->[BassNote] {
        let tr=project.tracks[r],patch=Int32(tr.patch),pan=Float(tr.pan ?? 0),limit=project.length
        guard patch>=0 else{return []}
        let ramp=tr.curves?["Level"].map(Slope.init)
        var out=[BassNote](),sorted=true,last = -Double.infinity
        func add(_ pitch:Int,_ t:Double,_ d:Double,_ v:Double){
            guard t<limit else{return}
            let level=ramp.map{min(1,tr.volume*$0.value(t))} ?? tr.volume
            if t<last {sorted=false}
            last=t
            out.append(BassNote(t:t,d:d,frequency:tuned(pitch),level:Float(v*level),patch:patch,pan:pan,lane:Int32(r)))
        }
        if let part=tr.midi {
            out.reserveCapacity(part.notes.count)
            part.notes.withUnsafeBufferPointer{notes in
                for i in notes.indices where ignore.isEmpty || !ignore.contains(notes[i].id) {add(notes[i].pitch,notes[i].start,notes[i].duration,notes[i].velocity)}
            }
        } else {
            for (k,h) in tr.hits {add(bassKeys[r],Double(k)/4,0.42,h.v)}
        }
        return sorted ? out:out.sorted{$0.t<$1.t}
    }
}
extension Project {
    static func seismic()->Project {
        var p=Project.eventide()
        p.name="Seismic";p.stacks=nil;p.music="";p.kit=0.73
        for i in 0..<3 {
            p.tracks[i].parent=nil;p.tracks[i].laneOrder=nil
            p.tracks[i].height=[0.36,0.68,0.41][i]
            p.tracks[i].drive=0.57
            p.tracks[i].envelope=[:]
        }
        var part=Part()
        let bars=[[(0,24,4),(6,24,2),(10,27,3),(14,31,1)],
                  [(0,36,5),(7,39,2),(10,36,2),(12,43,2)],
                  [(0,48,3),(4,51,1),(6,55,2),(10,48,4)],
                  [(0,24,6),(7,36,3),(10,48,2),(14,55,1)],
                  [(0,29,5),(6,29,3),(10,41,2),(13,53,2)],
                  [(0,27,4),(5,39,2),(7,51,2),(12,34,2)],
                  [(0,22,5),(6,34,2),(10,46,2),(12,53,2)],
                  [(0,24,4),(4,36,2),(6,48,1),(8,60,1),(10,24,5)]]
        for (bar,notes) in bars.enumerated() {
            for (step,key,len) in notes {
                part.notes.append(Pitch(pitch:key,start:Double(bar*16+step)/4,duration:Double(len)/4-0.06,velocity:step==0 ? 1:0.83))
            }
        }
        p.tracks[3]=Track(name:"Sub bass",color:0,instrument:8,volume:0.75,height:1.23,width:1.03,drive:1,gap:0.57,midi:part)
        p.makeStack([.lane(0),.lane(1),.lane(2)],name:"Eventide")
        return p
    }
}
extension Editor {
    func addSeismic(){
        let mode=audio.clip==nil ? 0:2
        edit{q in
            q.tracks.append(Track(name:mode==0 ? "Sub bass":"Audio bass",color:0,instrument:8,volume:0.76,height:1.25,midi:Part(),bassMode:mode))
        }
        showTracks(fit:true);maximized=false;openDock(p.tracks.count-1)
        message(mode==0 ? "⌘K for Musical Typing · R to record bass":"Following the low frequencies of the backing track")
    }
}

extension Editor {
    func drawSeismic(_ rect:R,_ a:R,meterOnly:Bool=false){
        let tr=p.tracks[selected],r=selected
        var preview=scene
        preview.audition = !playing
        let b=preview.bassAt(pos,liveParts(),flashes())
        let margin=rect.minX-a.minX
        if margin<93 || a.height<260 {
            text(b.hz>0 ? String(format:"%.1f Hz",b.hz):"Seismic",a.midX,a.maxY-9,11,accentColor,.bold,0.5,true)
            return
        }
        let x=a.minX+floor(margin/2),w=min(119,margin-22)
        let label=b.hz>0 ? String(format:"%.1f",b.hz):"—"
        let top=a.midY-108
        title("Bass",x-15,top)
        text(label,x,top+25,w>96 ? 24:19,white,.semibold,0.5,true)
        text("Hz",x,top+46,10,dim,.bold,0.5,true)
        let bands=b.uniforms
        for i in 0..<3 {
            let level=Double(bands[i].x)/1.72
            let y=top+76+Double(i)*50,c=[tones[0],tones[4],tones[2]][i]
            text(["Surge","Cross","Spray"][i],x-w/2,y,11,soft,.medium)
            text(["SUB","MID","HI"][i],x+w/2,y,9,c,.semibold,1,true)
            let count=14
            for j in 0..<count {
                let step=w/Double(count)
                box(R(x:x-w/2+Double(j)*step,y:y+11,width:step-1.5,height:11),c,1,Double(j)/Double(count)<level ? 1:0.13)
            }
        }
        if meterOnly {return}
        let rx=a.maxX-floor(margin/2)
        if tr.bassSource==2 {
            text(audio.clip==nil ? "Drop audio":"Audio in",rx,a.midY,12,violet,.medium,0.5)
        } else if isPart {
            title("Play",rx-15,top)
            for i in 0..<3 {
                let pitch=bassKeys[i],name=typing?.label(for:pitch) ?? ["Q","W","E"][i],c=[tones[0],tones[4],tones[2]][i]
                let pad=R(x:rx-w/2,y:top+23+Double(i)*65,width:w,height:55)
                let lit=held.contains{$0.lane==tr.midi?.id && $0.event.pitch==pitch},hover=hot(pad)
                box(pad,c,7,lit ? 0.29:hover ? 0.18:0.08)
                outline(pad,c,7,lit ? 1:0.3)
                text(name,rx,pad.midY-9,15,c,.bold,0.5,true)
                text(String(format:"%.1f Hz",hertz(pitch)),rx,pad.midY+10,11,soft,.medium,0.5,true)
                zone(pad,"Hold to play "+pitchName(pitch)+" · "+name){_,first in
                    if first {self.press(r,pitch,1,"bassPad")}
                }
            }
        }
    }
}

func testBass() throws {
    guard Tide.engine != nil else{throw Problem("Metal unavailable")}
    verifySynth()
    try verifySpectrum()
    let p=Project.seismic(),scene=Scene(p)
    try p.validate()
    let serial=try JSONEncoder().encode(p)
    try serial.write(to:URL(fileURLWithPath:"build/Seismic.cabin"))
    let restored=try JSONDecoder().decode(Project.self,from:serial)
    precondition(restored==p)
    for i in [0,14,23,37,72,420,860,1850,2690] {
        try png(scene.render(Double(i)/100,size:1080),"build/Bass\(i).png")
    }
    let start=ProcessInfo.processInfo.systemUptime
    for i in 0..<120 {autoreleasepool{_ = scene.render(Double(i)/40+5.5,size:720)}}
    print("Seismic 720 fps",120/(ProcessInfo.processInfo.systemUptime-start))
    print("Pitches")
    for key in [24,36,48] {
        var q=Project(name:"Test",tempo:96)
        q.tracks.append(Track(name:"Bass",color:0,instrument:8,height:1.23,midi:Part(notes:[Pitch(pitch:key,start:0,duration:2,velocity:1)])))
        let s=Scene(q),b=s.bassAt(0.18,[:],[:])
        print(key,b.hz,b.uniforms.map{$0.x})
        try png(s.render(0.18,size:1080),"build/Shake\(key).png")
    }
    if CommandLine.arguments.contains("--film") {
        try Movie().write(scene,nil,to:URL(fileURLWithPath:"build/Seismic.mp4")){_ in}
    }
}
