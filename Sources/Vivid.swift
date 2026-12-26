import simd
import Foundation

// Light, Motion, Tunnel and Texture: four more inserts. They read a layer's
// brightness as height, so a flat picture can be lit, wrapped round a pipe or
// covered in a pattern that follows its shapes. Vivid.metal draws them.
let lightFX=5,motionFX=6,tunnelFX=7,textureFX=8
let motionTints=["Own","Shift","Rainbow"]
let vividKinds:[FXKind]=[
    FXKind(name:"Light",family:"Lighting",icon:"light.max",color:5,
           actions:["Relief","Chrome","Foil","Rim","Orbit","Sweep","Caustics","Backlit","Haze","Streak","Current","Glint","Off"],
           labels:["Depth","Gloss","Speed","Color","Mix"],
           hints:["How far the picture stands out from the page","Strength of the highlights","How fast the lights move","How much color the lights add","Blend with the unlit picture"],
           defaults:[1,1,1,0.6,1],
           presets:[FXPreset(name:"Studio",values:[1,1,1,0.6,1],extra:[:]),
                    FXPreset(name:"Barely there",values:[0.55,0.5,0.5,0.2,0.6],extra:["release":1]),
                    FXPreset(name:"Wet paint",values:[1.5,1.9,0.7,0.4,1],extra:[:]),
                    FXPreset(name:"Club",values:[1.2,1.3,1.5,1.5,1],extra:["release":1])]),
    FXKind(name:"Motion",family:"Formations",icon:"circle.grid.3x3.fill",color:2,
           actions:["Wave","Ripple","Ring","Spiral","Helix","Carousel","Cascade","Figure 8","Fan","Tumble","Breathe","Flock","Off"],
           labels:["Reach","Count","Speed","Stagger","Mix"],
           hints:["How far the copies spread","How many copies there are","How fast the formation moves","How late each copy follows the one before","Blend with the single picture"],
           defaults:[1,1,1,0.6,1],
           presets:[FXPreset(name:"Parade",values:[1,1,1,0.6,1],extra:[:]),
                    FXPreset(name:"In step",values:[1,1,1,0,1],extra:[:]),
                    FXPreset(name:"Follow me",values:[1,1,1,1,1],extra:["tint":1]),
                    FXPreset(name:"Small crowd",values:[1.2,1.8,0.8,0.6,1],extra:["tint":2]),
                    FXPreset(name:"Slow parade",values:[1.1,0.6,0.35,1.4,1],extra:["release":2])]),
    FXKind(name:"Tunnel",family:"Recursion",icon:"tornado",color:4,
           actions:["Droste","Tube","Square","Hexagon","Torus","Portal","Mirrors","Snowflake","Carpet","Bubbles","Disk","Vortex","Off"],
           labels:["Depth","Repeat","Speed","Twist","Mix"],
           hints:["How deep the space goes","How often the picture repeats","How fast you travel","How far the space winds","Blend with the flat picture"],
           defaults:[1,1,0.8,1,1],
           presets:[FXPreset(name:"Fly through",values:[1,1,0.8,1,1],extra:[:]),
                    FXPreset(name:"Straight down",values:[1.4,1,1.2,0,1],extra:[:]),
                    FXPreset(name:"Slow fall",values:[1.2,1,0.3,0.6,1],extra:["release":2]),
                    FXPreset(name:"Crowded",values:[0.8,2,0.8,1.3,1],extra:[:])]),
    FXKind(name:"Texture",family:"Surface",icon:"circle.hexagongrid.fill",color:3,
           actions:["Hilbert","Circuit","Contour","Stripes","Dots","Scales","Weave","Cells","Hexes","Brushed","Grain","Smoke","Off"],
           labels:["Depth","Scale","Flow","Color","Mix"],
           hints:["How far the pattern climbs over the picture","How fine the pattern is","How fast the pattern moves","From the picture's own colors to a rainbow","Blend with the plain picture"],
           defaults:[1,1,1,0.7,1],
           presets:[FXPreset(name:"Etched",values:[1,1,1,0.7,1],extra:[:]),
                    FXPreset(name:"Own colors",values:[1,1,0.6,0,1],extra:[:]),
                    FXPreset(name:"Hyperspace",values:[1.6,1.4,1.3,1.5,1],extra:["release":1]),
                    FXPreset(name:"Light touch",values:[0.6,1.2,0.5,0.3,0.45],extra:["release":1])])]

// Where one copy of the picture stands. The camera is 2.6 away and looks down z.
struct Pose {
    var x=0.0,y=0.0,z=0.0,roll=0.0,tilt=0.0,turn=0.0,scale=1.0,place=0.0
    // A copy between the plain picture and its place in the formation.
    func blended(_ a:Double)->Pose {
        Pose(x:x*a,y:y*a,z:z*a,roll:roll*a,tilt:tilt*a,turn:turn*a,scale:1+(scale-1)*min(1,a),place:place)
    }
}
struct CloneData {var x:SIMD4<Float>,y:SIMD4<Float>,w:SIMD4<Float>,look:SIMD4<Float>}
let crowdLimit=64,crowdSlots=5
// Early in each beat a step moves and overshoots, then it rests until the next.
func strut(_ x:Double)->Double {
    let f=x-floor(x),o=min(1,f/0.55)-1
    return floor(x)+1+2.4*o*o*o+1.4*o*o
}
private func wrap(_ x:Double)->Double {x-floor(x)}

// One frame of a formation. `t` is the beat, already scaled by Speed.
func formation(_ j:Int,_ t:Double,reach:Double,count:Double,stagger:Double)->[Pose] {
    let more=0.35+0.65*count,far=0.25+0.75*reach
    func ring(_ n:Int,_ body:(Int,Double)->Pose)->[Pose] {(0..<n).map{body($0,Double($0)/Double(n))}}
    // The middle of one of n equal parts between -1 and 1.
    func middle(_ i:Int,_ n:Int)->Double {(Double(i)+0.5)/Double(n)*2-1}
    func many(_ base:Double,_ least:Int)->Int {clamp(Int((base*more).rounded()),least,crowdLimit)}
    switch j {
    case 0:
        // Three rows ride a wave that travels across and into the stage.
        let n=many(9,3)
        return (0..<3).flatMap{row in ring(n){i,u in
            let phase=tau*(u*1.25-t*0.25-Double(row)*0.16*(0.4+stagger)),x=(wrap(u+0.5/Double(n)+t*0.02*Double(row-1))-0.5)*2.3
            return Pose(x:x,y:Double(row-1)*0.58+0.30*far*sin(phase),z:0.75*far*cos(phase),roll:0.35*cos(phase),turn:0.6*sin(phase),
                        scale:1.15/Double(n)+0.12,place:u)
        }}
    case 1:
        // A floor of copies. Every beat drops a stone in the middle.
        let n=clamp(Int((6*more.squareRoot()).rounded()),3,8)
        return (0..<n*n).map{i in
            let a=middle(i%n,n),b=middle(i/n,n),r=(a*a+b*b).squareRoot()
            let age=wrap(t)-r*0.42*(0.3+stagger),front=age>0 ? exp(-age*3.2)*sin(age*13):0
            return Pose(x:a*1.12,y:b*1.12,z:0.95*far*front,roll:0.5*front,tilt:-0.55*b*front,turn:0.55*a*front,scale:(1.12/Double(n))*(1+0.45*front),place:r/1.42)
        }
    case 2:
        // A ring that moves on by one place per beat, one copy after another.
        let n=many(9,3)
        return ring(n){i,u in
            let s=strut(t-0.45*u*stagger),a=tau*u+tau/Double(n)*s,hop=exp(-wrap(t-0.45*u*stagger)*5)
            return Pose(x:0.66*far*cos(a),y:0.66*far*sin(a),z:0.35*hop,roll:a+0.25*tau,scale:min(0.36,1.9*far/Double(n))*(1+0.22*hop),place:u)
        }
    case 3:
        // Sunflower seeds. New ones are born in the middle and push out.
        let n=many(34,8),flow=t*2
        return ring(n){i,_ in
            let k=Double(i)+wrap(flow),serial=Double(i)-floor(flow),u=k/Double(n),a=serial*2.399963+t*0.12,r=1.12*far*u.squareRoot()
            return Pose(x:r*cos(a),y:r*sin(a),z:0.5*(u-0.5)*far,roll:a,scale:(0.08+0.20*u)*min(1,k*0.7)*min(1,(1-u)*Double(n)*0.5),place:u)
        }
    case 4:
        // Two strands wind round each other and climb.
        let n=many(13,4)
        return (0..<2).flatMap{strand in ring(n){_,u in
            let v=wrap(u+t*0.06),y=(v-0.5)*2.5,a=tau*v*1.35+t*0.8+Double(strand)*Double.pi
            return Pose(x:0.56*far*cos(a),y:y,z:0.70*far*sin(a),turn:-0.5*cos(a),scale:0.21+0.02*sin(a),place:v)
        }}
    case 5:
        // A roundabout seen from a little above. Horses bob out of step.
        let n=many(8,3)
        return ring(n){_,u in
            let a=tau*u+t*0.4,swing:Double=t*0.5-u*2*(0.3+stagger),bob:Double=sin(tau*swing)
            return Pose(x:0.92*far*sin(a),y:-0.28*cos(a)*far+0.13*bob,z:0.95*far*cos(a),tilt:0.10*bob,turn:0.9*sin(a),scale:0.40,place:u)
        }
    case 6:
        // Dominoes: each tile falls over just after its neighbour.
        let n=many(9,3)
        return ring(n){i,u in
            let s=strut(t-u*(0.25+0.6*stagger)),x=(u+0.5/Double(n)-0.5)
            return Pose(x:x*1.75*far,y:-x*1.35*far,z:-x*1.1*far,tilt:Double.pi*s,scale:0.40,place:u)
        }
    case 7:
        // A train on a figure eight. It passes over itself in the middle.
        let n=many(14,4)
        return ring(n){_,u in
            let a=tau*(u*(0.55+0.45*min(1,0.4+stagger))-t*0.125),x=sin(a),y=sin(2*a)
            return Pose(x:0.86*far*x,y:0.50*far*y,z:0.60*far*cos(a),roll:0.55*cos(2*a),turn:0.35*cos(a),scale:0.25,place:u)
        }
    case 8:
        // A hand of cards that opens on one beat and closes on the next.
        let n=many(9,3)
        return ring(n){_,u in
            let s=strut(t-0.3*u*stagger),odd=s-2*floor(s/2),open=odd<1 ? odd:2-odd,a=(u-0.5+0.5/Double(n))*(0.45+2.1*open)*far
            return Pose(x:1.05*sin(a),y:0.78-1.05*cos(a),z:0.45*(u-0.5),roll:a,scale:0.42,place:u)
        }
    case 9:
        // A wall of tiles. A diagonal wind turns them over, a new axis each beat.
        let n=clamp(Int((4*more.squareRoot()).rounded()),2,7)
        return (0..<n*n).map{i in
            let a=middle(i%n,n),b=middle(i/n,n),u=(a+b+2)/4
            let late=t-u*(0.2+0.5*stagger),s=strut(late),flip=Double.pi*s,level=Int(floor(late))%2==0,lift=sin(Double.pi*min(1,wrap(late)/0.55))
            return Pose(x:a*0.98,y:b*0.98,z:0.55*far*lift,tilt:level ? flip:0,turn:level ? 0:flip,scale:0.96/Double(n),place:u)
        }
    case 10:
        // Shells swell and sink in turn, each against its neighbour.
        let outer=many(12,5),inner=max(3,outer/2)
        var out=[Pose(z:0.25*sin(tau*t*0.5),roll:t*0.3,scale:0.34+0.07*sin(tau*t*0.5))]
        for (shell,n) in [(1,inner),(2,outer)] {
            let q=Double(shell),beat=sin(tau*(t*0.5-q*0.22*(0.4+stagger))),way=shell==1 ? 1.0:-1
            out+=ring(n){_,u in
                let a=tau*u+way*t*0.28,r=(0.10+0.38*q)*far*(1+0.20*beat)
                return Pose(x:r*cos(a),y:r*sin(a),z:0.40*beat,roll:a,scale:(shell==1 ? 0.24:0.20)*(1+0.22*beat),place:(q+u)/3)
            }
        }
        return out
    default:
        // Birds share one path but never quite agree about it.
        let n=many(22,5)
        return ring(n){i,u in
            let k=Double(i),a=t*0.42-u*2.4*(0.35+0.65*stagger),stray=0.20+0.10*sin(k*7.7)
            let lean:Double=a*1.7+0.6,aside:Double=sin(t*0.71+k*2.4),up:Double=cos(t*0.83+k*1.9)
            let x:Double=0.78*far*sin(a)+stray*aside,y:Double=0.66*far*sin(lean)+stray*up
            return Pose(x:x,y:y,z:0.75*far*sin(a*0.8+k*0.13),roll:0.7*cos(lean),tilt:0.45*sin(t*1.9+k),turn:0.6*cos(a),scale:0.21+0.06*sin(k*3.1),place:u)
        }
    }
}
extension Pose {
    // The shader needs to know which point of the picture is under a pixel, so
    // it gets the inverse. Nothing comes nearer than a tenth of the way to the lens.
    func inverse(hue:Double,gain:Double,slot:Int,solid:Double)->CloneData? {
        let d=2.6,s=max(0.001,scale)
        let (cr,sr,ct,st,cy,sy)=(cos(roll),sin(roll),cos(tilt),sin(tilt),cos(turn),sin(turn))
        // roll about z, then tilt about x, then turn about y
        let u=SIMD3(cr*cy+sr*st*sy,sr*ct,-cr*sy+sr*st*cy)*s,v=SIMD3(-sr*cy+cr*st*sy,cr*ct,sr*sy+cr*st*cy)*s
        guard z+abs(u.z)+abs(v.z)<d*0.9 else{return nil}
        let m=simd_double3x3(rows:[SIMD3(d*u.x,d*v.x,d*x),SIMD3(d*u.y,d*v.y,d*y),SIMD3(-u.z,-v.z,d-z)])
        guard abs(m.determinant)>1e-7 else{return nil}
        let i=m.inverse
        func row(_ r:Int)->SIMD4<Float> {SIMD4(Float(i[0][r]),Float(i[1][r]),Float(i[2][r]),0)}
        return CloneData(x:row(0),y:row(1),w:row(2),look:SIMD4(Float(hue),Float(gain),Float(slot),Float(solid)))
    }
}
extension FXUnit {
    // Every copy on stage, far to near, and how far back in time each slot looks.
    func clones(_ t:Double,_ input:FXInput)->(copies:[CloneData],back:[Double],formed:Double) {
        let lane=dials.at(t),near=hits(t,input),release=max(0.04,track.setting("release")),clock=(input.clock ?? t)*max(0,lane.drive)
        let reach=lane.height*dials.value(t),tint=Int(track.setting("tint"))
        var poses=[(Pose,Double)](),formed=0.0
        let live=(0..<12).compactMap{j->(Int,Double,Double)? in
            let level=level(near,j,t,0.22,release)
            return level>0.004 ? (j,level,near.last{$0.j==j && $0.t<=t}.map{t-$0.t} ?? 9):nil
        }
        for (j,level,age) in live {
            // Copies shoot past their place and settle.
            let out=level*(1+0.35*exp(-age*4)*sin(min(age,2)*9)*min(1,age*6))
            formed=max(formed,min(1,level))
            let all=formation(j,clock,reach:reach,count:lane.width,stagger:lane.gap),room=crowdLimit/live.count
            for pose in all.prefix(room) {poses.append((pose.blended(out),level))}
        }
        let back=(0..<crowdSlots).map{Double($0)*0.22*lane.gap}
        let copies=poses.sorted{$0.0.z<$1.0.z}.compactMap{pose,level->CloneData? in
            let hue=[0,0.30*pose.place,pose.place][clamp(tint,0,2)]*min(1,level)
            return pose.inverse(hue:hue,gain:clamp(1+0.42*pose.z,0.30,1.25)*(level<1 ? 1:1),slot:min(crowdSlots-1,Int(clamp(pose.place,0,1)*Double(crowdSlots))),solid:min(1,level*1.2)*0.9)
        }
        return (copies,back,formed)
    }
}
