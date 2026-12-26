import simd
import Foundation

// Place and Color: where a layer is on stage, and which colors it wears. Place
// is the one effect that works without notes: its dials are the position.
let placeFX=11,colorFX=12
let placeEdges=["Empty","Repeat","Mirror"]
let placePaces:[(String,Double)]=[("2 beats",2),("Half a beat",0.5),("1 beat",1),("1 bar",4),("2 bars",8)]
let colorSources=["Light","Rings","Across","Own hue"]
let basicKinds:[FXKind]=[
    FXKind(name:"Place",family:"Position",icon:"move.3d",color:6,
           actions:["Left","Right","Up","Down","Near","Far","Spin","Flip","Orbit","Bounce","Sway","Shake","Off"],
           labels:["Across","Up","Size","Turn","Mix"],
           hints:["Where it stands, from left to right. 100% is the middle","Where it stands, from the bottom to the top. 100% is the middle","How large it is. 100% is as it comes, 50% is half and 150% is double","How far it is turned. 100% is upside down","Blend with where it was"],
           defaults:[1,1,1,0,1],
           presets:[FXPreset(name:"In the middle",values:[1,1,1,0,1],extra:[:]),
                    FXPreset(name:"Small, top right",values:[1.5,1.5,0.5,0,1],extra:[:]),
                    FXPreset(name:"Small, bottom left",values:[0.5,0.5,0.5,0,1],extra:[:]),
                    FXPreset(name:"Close up",values:[1,1,1.5,0,1],extra:[:]),
                    FXPreset(name:"Conveyor",values:[1,1,0.75,0,1],extra:["edges":1]),
                    FXPreset(name:"Upside down",values:[1,1,1,1,1],extra:[:])]),
    FXKind(name:"Color",family:"Palettes",icon:"swatchpalette",color:4,
           actions:["Sunset","Ocean","Ember","Acid","Vapor","Forest","Candy","Gold","Mono","Riso","Aurora","Spectrum","Off"],
           labels:["Amount","Shift","Contrast","Flow","Mix"],
           hints:["How far colors give way to the palette","Slides the palette along. 100% is as it comes","How far apart dark and bright are","How fast colors wander through the palette","Blend with the picture's own colors"],
           defaults:[1,1,1,0,1],
           presets:[FXPreset(name:"Two worlds",values:[1,1,1,0,1],extra:[:]),
                    FXPreset(name:"Tinted",values:[0.5,1,1,0,1],extra:["release":1]),
                    FXPreset(name:"Poster",values:[1.2,1,1.8,0,1],extra:[:]),
                    FXPreset(name:"Color wheel",values:[1,1,1,0.6,1],extra:["from":1]),
                    FXPreset(name:"Slow wash",values:[1,1,1,0.25,1],extra:["from":2,"release":2])])]
// Five colors from dark to bright, for every pad.
let palettes:[[Int]]=[
    [0x0b0420,0x5b1a6e,0xd8326b,0xff8a3c,0xffe9a8],[0x020818,0x0a3b6e,0x0f8fb3,0x5fe3d4,0xf2fff4],[0x0a0000,0x5a0a00,0xd42a04,0xff8a10,0xfff3b0],
    [0x020a02,0x12521a,0x6fd40a,0xe6ff2a,0xffffff],[0x120528,0x5b2bbd,0xff5fb8,0x7be8ff,0xfff7ff],[0x030a06,0x1d4a2a,0x6f8f2c,0xd9b44a,0xfff3cf],
    [0x1a0618,0x9a1a72,0xff5fa8,0xffc2dc,0xd6fff4],[0x0a0602,0x5c3a0c,0xc98a1e,0xffd76a,0xfffbe6],[0x000000,0x3a3a3a,0x808080,0xc4c4c4,0xffffff],
    [0x0c1a4a,0x1f3fb0,0xff5a5f,0xffb7a0,0xfff1e0],[0x02060f,0x0b4a46,0x19d38a,0x7f6bff,0xf6d6ff],[0x3b00ff,0x00c8ff,0x3dff6a,0xffd300,0xff2a6d]]

// How a layer stands: its dials and every move that sounds.
struct Stand:Equatable {
    var x=0.0,y=0.0,size=1.0,roll=0.0,turn=0.0
}
extension FXUnit {
    var edges:Int {clamp(Int(track.setting("edges")),0,2)}
    private var pace:Double {placePaces[clamp(Int(track.setting("pace")),0,placePaces.count-1)].1}
    func stand(_ t:Double,_ input:FXInput)->Stand {
        let lane=dials.at(t),near=hits(t,input),clock=input.clock ?? t,release=max(0.05,track.setting("release")),beat=pace
        var s=Stand(x:(lane.height*dials.value(t)-1)*1.2,y:(lane.width-1)*1.2,size:pow(4,lane.drive-1),roll:-lane.gap*Double.pi)
        // A move shoots past its place and settles there.
        func lean(_ j:Int)->Double {
            let level=level(near,j,t,0.16,release)
            guard level>0,let h=near.last(where:{$0.j==j && $0.t<=t}) else{return 0}
            let age=t-h.t
            return level*(1+0.30*exp(-age*4.5)*sin(min(age,2)*10)*min(1,age*6))
        }
        // Over an edge that repeats, a layer keeps going for as long as the note
        // lasts, and then on to where it looks the same again.
        func ride(_ j:Int)->Double {
            let lap=edges==2 ? 2.0:1
            return near.filter{$0.j==j && $0.t<=t}.reduce(0.0){sum,h in
                let gone=(t-h.t)/beat,stop=max(1,((min(h.d,1e4)/beat)/lap-0.02).rounded(.up))*lap,w=0.05
                // Slows down just before it stops.
                let at=stop-gone>1 ? gone:stop-w*log(1+exp((stop-gone)/w))
                return sum+(h.d>1e4 ? gone:at)
            }
        }
        if edges==0 {s.x+=0.62*(lean(1)-lean(0));s.y+=0.62*(lean(2)-lean(3))}
        else{s.x+=2*s.size*(ride(1)-ride(0));s.y+=2*s.size*(ride(2)-ride(3))}
        s.size*=pow(1.9,lean(4)-1.25*lean(5))
        // A whole turn on every note, so it always ends where it began.
        func round(_ j:Int)->Double {
            near.filter{$0.j==j && $0.t<=t}.reduce(0.0){sum,h in let u=clamp((t-h.t)/beat,0,1);return sum+1-(1-u)*(1-u)*(1-u)}
        }
        s.roll+=tau*round(6);s.turn=tau*round(7)
        func since(_ j:Int)->Double {near.last{$0.j==j && $0.t<=t}.map{$0.t < -1e4 ? clock:t-$0.t} ?? 0}
        let orbit=level(near,8,t,0.3,release),bounce=level(near,9,t,0.05,release),sway=level(near,10,t,0.2,release)
        if orbit>0 {let a=tau*since(8)/(2*beat);s.x+=0.52*orbit*sin(a);s.y+=0.52*orbit*cos(a)}
        if bounce>0 {let u=since(9)/beat,f=u-floor(u);s.y+=bounce*(1.5*f*(1-f)*2-0.25)}
        if sway>0 {let a=tau*since(10)/beat;s.x+=0.30*sway*sin(a);s.roll-=0.22*sway*sin(a);s.y-=0.06*sway*(1-cos(2*a))*0.5}
        for h in near where h.j==11 && h.t<=t {
            // Hard at first, then as long as the note holds.
            let age=t-h.t,power=h.v*(0.25+0.75*exp(-age*3))*(1-clamp((age-max(h.d,0.12))/min(release,0.4),0,1)),k=age*9
            func wild(_ seed:Double)->Double {
                let i=floor(k),f=k-i,e=f*f*(3-2*f)
                func at(_ n:Double)->Double {let q=sin(n*127.1+seed*311.7)*43758.5453;return (q-floor(q))*2-1}
                return at(i)*(1-e)+at(i+1)*e
            }
            guard power>0 else{continue}
            s.x+=0.13*power*wild(1);s.y+=0.13*power*wild(2);s.roll+=0.10*power*wild(3)
        }
        return s
    }
    // The rows of the shader: size, blend and edges, where it stands, and how
    // to get from a point on screen to a point of the picture.
    func placed(_ t:Double,_ input:FXInput,_ size:Int)->[SIMD4<Float>]? {
        let s=stand(t,input)
        let aside:Double=abs(s.x)+abs(s.y)+abs(s.size-1),around:Double=abs(sin(s.roll/2))+abs(sin(s.turn/2)),moved=aside+around
        guard moved>1e-6 else{return nil}
        guard let c=Pose(roll:s.roll,turn:s.turn).inverse(hue:0,gain:1,slot:0,solid:1) else{return nil}
        return [SIMD4(Float(size),0,Float(dials.at(t).volume),Float(edges)),SIMD4(Float(s.x),Float(s.y),Float(1/max(0.02,s.size)),Float(min(1,moved*6))),c.x,c.y,c.w]
    }
    // The palette of the moment. Two pads that sound together share it.
    func palette(_ u:[SIMD4<Float>])->[SIMD4<Float>] {
        var out=[SIMD4<Float>](repeating:.zero,count:6),sum:Float=0
        for j in 0..<12 where u[4+j].x>0.001 {
            let w=u[4+j].x
            for (k,c) in palettes[j].enumerated() {out[k]+=SIMD4(Float(c>>16)/255,Float((c>>8)&255)/255,Float(c&255)/255,0)*w}
            sum+=w
        }
        for k in 0..<5 {out[k]/=max(sum,1e-4)}
        out[5]=SIMD4(min(1,sum),Float(clamp(Int(track.setting("from")),0,colorSources.count-1)),0,0)
        return out
    }
}
