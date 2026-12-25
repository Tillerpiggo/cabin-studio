import AppKit
import simd

// Clones draws one instrument many times in space. A level is one way to place
// copies: a line, a grid, a ring, a sponge. Levels nest, so every copy of the
// first level holds the whole of the second. A level with a depth above 1 also
// holds itself, which makes a fractal of any shape.
//
// A rig has a base, which is there whenever a pad is, and a chain of levels on
// each of the twelve pads. Pads that are held together nest inside each other
// in the order they were struck. Everything is a pure function of the notes.
let clonesFX=10
struct CloneLevel:Codable,Equatable {
    var shape=0
    // What these count depends on the shape. See cloneShapes.
    var x=1,y=1,z=1,w=1
    var depth=1,plane=0,middle=false
    var gap=1.0,size=1.0,spin=0.0
}
struct CloneChain:Codable,Equatable {var name:String?,levels=[CloneLevel]()}
struct CloneRig:Codable,Equatable {
    var base=[CloneLevel]()
    var pads=[CloneChain]()
}
typealias CloneCount=(name:String,path:WritableKeyPath<CloneLevel,Int>,range:ClosedRange<Int>,usual:Int)
struct CloneShape {let name:String,icon:String,help:String,counts:[CloneCount],depth:Int}
let cloneShapes:[CloneShape]=[
    CloneShape(name:"Line",icon:"ellipsis",help:"Copies in a row · A grid in one dimension",counts:[("Copies",\.x,1...32,5)],depth:1),
    CloneShape(name:"Grid",icon:"square.grid.3x3",help:"Rows and columns · Two dimensions",counts:[("Across",\.x,1...16,4),("Down",\.y,1...16,4)],depth:1),
    CloneShape(name:"Cube",icon:"cube",help:"A block of copies · Three dimensions",counts:[("Across",\.x,1...8,3),("Down",\.y,1...8,3),("Deep",\.z,1...8,3)],depth:1),
    CloneShape(name:"Hyper",icon:"cube.transparent",help:"A grid in four dimensions, turning through itself",counts:[("Across",\.x,1...4,2),("Down",\.y,1...4,2),("Deep",\.z,1...4,2),("Fourth",\.w,1...4,2)],depth:1),
    CloneShape(name:"Ring",icon:"circle.dashed",help:"Copies around a circle",counts:[("Copies",\.x,1...48,8)],depth:1),
    CloneShape(name:"Rings",icon:"target",help:"Circles inside circles",counts:[("First",\.x,1...12,6),("Rings",\.y,1...6,2)],depth:1),
    CloneShape(name:"Sphere",icon:"globe",help:"Copies spread evenly over a ball",counts:[("Copies",\.x,1...200,24)],depth:1),
    CloneShape(name:"Helix",icon:"tornado",help:"Strands that wind around a column",counts:[("Copies",\.x,2...48,12),("Strands",\.y,1...4,2),("Turns",\.z,1...6,1)],depth:1),
    CloneShape(name:"Torus",icon:"circle.circle",help:"A ring of rings",counts:[("Around",\.x,3...32,12),("Tube",\.y,1...12,5)],depth:1),
    CloneShape(name:"Sponge",icon:"square.grid.3x3.middle.filled",help:"A fractal block with its middles left out, in one to four dimensions",counts:[("Dims",\.x,1...4,3)],depth:2),
    CloneShape(name:"Pyramid",icon:"pyramid",help:"A Sierpiński fractal of triangles, pyramids or their four-dimensional cousin",counts:[("Dims",\.x,2...4,3)],depth:3),
    CloneShape(name:"Flake",icon:"snowflake",help:"A fractal cross with arms along every axis, in one to four dimensions",counts:[("Dims",\.x,1...4,3)],depth:2)]
let cloneDials:[WritableKeyPath<CloneLevel,Double>]=[\.gap,\.size,\.spin]
let cloneViews=["Sway","Orbit","Front","Inside"]
let cloneCuts=["Round","Whole"],cloneFaces=["Camera","Surface"],cloneBlends=["Solid","Light"]
let cloneLimit=12000,cloneLevels=8

extension CloneLevel {
    init(_ shape:Int,_ counts:[Int]=[],depth:Int?=nil,gap:Double=1,size:Double=1,spin:Double=0,plane:Int=0,middle:Bool=false) {
        self.shape=shape
        let kind=cloneShapes[shape]
        for (j,c) in kind.counts.enumerated() {self[keyPath:c.path]=clamp(j<counts.count ? counts[j]:c.usual,c.range.lowerBound,c.range.upperBound)}
        self.depth=depth ?? kind.depth;self.gap=gap;self.size=size;self.spin=spin;self.plane=plane;self.middle=middle
    }
    // The same place in the nest with another shape in it.
    func turned(into shape:Int)->CloneLevel {CloneLevel(shape,gap:gap,size:size,spin:spin,plane:plane,middle:middle)}
    var valid:Bool {
        cloneShapes.indices.contains(shape) && cloneShapes[shape].counts.allSatisfy{$0.range.contains(self[keyPath:$0.path])}
            && (1...6).contains(depth) && (0...2).contains(plane) && (0...2).contains(gap) && (0.1...2).contains(size) && (-1...1).contains(spin)
    }
    var title:String {
        let name:String
        switch shape {
        case 0,4,6:name=cloneShapes[shape].name+" \(x)"
        case 1:name="Grid \(x)×\(y)"
        case 2:name=x==y && y==z ? "Cube \(x)":"Cube \(x)×\(y)×\(z)"
        case 3:name=x==y && y==z && z==w ? "Hyper \(x)":"Hyper \(x)×\(y)×\(z)×\(w)"
        case 9:name=["Dust","Carpet","Sponge","Hypersponge"][x-1]
        case 10:name=["Triangle","Pyramid","Simplex"][x-2]
        case 11:name="Flake \(x)D"
        case 7:name="Helix \(y)×\(x)"
        default:name=cloneShapes[shape].name+" \(x)×\(y)"
        }
        return depth==cloneShapes[shape].depth && depth==1 ? name:name+" ↻\(depth)"
    }
}
extension CloneRig {
    var names:[String] {
        pads.map{$0.name ?? ($0.levels.isEmpty ? "Base only":$0.levels.map(\.title).joined(separator:" › "))}+["Off"]
    }
    // Chain -1 is the base.
    func chain(_ c:Int)->[CloneLevel] {c<0 ? base:pads.indices.contains(c) ? pads[c].levels:[]}
    func level(_ c:Int,_ k:Int)->CloneLevel? {let l=chain(c);return l.indices.contains(k) ? l[k]:nil}
    mutating func setChain(_ c:Int,_ levels:[CloneLevel]) {
        if c<0 {base=levels}else if pads.indices.contains(c) {
            // A name says what a preset built. Once that changes, the levels speak.
            if pads[c].levels.map(\.outline) != levels.map(\.outline) {pads[c].name=nil}
            pads[c].levels=levels
        }
    }
    var valid:Bool {
        pads.count==12 && ([base]+pads.map(\.levels)).allSatisfy{$0.count<=cloneLevels && $0.allSatisfy(\.valid)}
    }
}
private extension CloneLevel {
    // Everything but the dials.
    var outline:CloneLevel {var l=self;l.gap=1;l.size=1;l.spin=0;return l}
}
extension Track {
    var clonePads:CloneRig {rig ?? .standard}
    mutating func reshape(_ chain:Int,_ k:Int,_ action:(inout CloneLevel)->Void) {
        var q=clonePads,l=q.chain(chain)
        guard l.indices.contains(k) else{return}
        action(&l[k]);q.setChain(chain,l)
        rig=q==CloneRig.standard ? nil:q
    }
    mutating func setChain(_ chain:Int,_ levels:[CloneLevel],_ name:String?=nil) {
        var q=clonePads
        q.setChain(chain,Array(levels.prefix(cloneLevels)))
        if chain>=0,let name {q.pads[chain].name=name}
        rig=q==CloneRig.standard ? nil:q
    }
}

// MARK: Presets
private func pad(_ name:String?,_ levels:CloneLevel...)->CloneChain {CloneChain(name:name,levels:levels)}
private func one(_ shape:Int,_ counts:Int...,depth:Int?=nil,plane:Int=0,middle:Bool=false,spin:Double=0)->CloneChain {
    CloneChain(levels:[CloneLevel(shape,counts,depth:depth,spin:spin,plane:plane,middle:middle)])
}
extension CloneRig {
    // One shape on every pad, so any chord is a new structure.
    static let standard=CloneRig(pads:[
        pad("Line",CloneLevel(0)),pad("Grid",CloneLevel(1)),pad("Cube",CloneLevel(2)),pad("Hypercube",CloneLevel(3)),
        pad("Ring",CloneLevel(4)),pad("Rings",CloneLevel(5)),pad("Sphere",CloneLevel(6)),pad("Helix",CloneLevel(7)),
        pad("Torus",CloneLevel(8)),pad("Sponge",CloneLevel(9)),pad("Pyramid",CloneLevel(10)),pad("Flake",CloneLevel(11))])
    // Finished structures on single keys.
    static let worlds=CloneRig(pads:[
        pad("Cubes",CloneLevel(4,[6],spin:0.5),CloneLevel(2,[2,2,2],spin:-0.5)),
        pad("Halos",CloneLevel(2,[2,2,2]),CloneLevel(4,[8],spin:0.5)),
        pad("Planet",CloneLevel(6,[60],spin:0.25),CloneLevel(4,[3],spin:1)),
        pad("Atom",CloneLevel(6,[6]),CloneLevel(4,[12],spin:1,plane:1)),
        pad("Galaxy",CloneLevel(5,[5,4],spin:0.5,plane:1,middle:true),CloneLevel(0,[3],plane:1)),
        pad("Tower",CloneLevel(0,[7],size:2,plane:1),CloneLevel(4,[12],size:1.4,spin:0.5,plane:1)),
        pad("Tunnel",CloneLevel(0,[12],gap:2,size:2,plane:2),CloneLevel(4,[10],size:2,spin:0.3)),
        pad("DNA",CloneLevel(7,[16,2,2],size:1.2,spin:0.6),CloneLevel(4,[5],spin:1)),
        pad("Mail",CloneLevel(8,[16,6],spin:0.25),CloneLevel(4,[4],spin:0.5)),
        pad("Tesseract",CloneLevel(3,spin:0.5),CloneLevel(4,[8],spin:-0.5)),
        pad("City",CloneLevel(9,[3],depth:1,spin:0.2),CloneLevel(2,[2,2,3])),
        pad("Star",CloneLevel(4,[5],depth:4,spin:0.12,middle:true))])
    // The number is the note: rings from two copies to twenty-four.
    static let radial=CloneRig(base:[CloneLevel(4,[6],spin:0.35)],pads:
        [2,3,4,5,6,8,12,16,24].map{CloneChain(levels:[CloneLevel(4,[$0],spin:-0.5)])}
            + [pad("Rings",CloneLevel(5,[6,3])),pad("Gyro",CloneLevel(4,[8],spin:0.5,plane:1),CloneLevel(4,[4],spin:1,plane:2)),pad("Rosette",CloneLevel(4,[6],depth:3,middle:true))])
    // One to four dimensions, three sizes of each.
    static let dimensions=CloneRig(pads:
        [one(0,3),one(0,7),one(0,16),one(1,2,2),one(1,4,4),one(1,9,9),one(2,2,2,2),one(2,4,4,4),one(2,6,6,6),
         one(3,2,2,2,2,spin:0.5),one(3,3,3,3,3,spin:0.4),one(3,4,4,4,4,spin:0.3)])
    static let fractals=CloneRig(pads:
        [one(0,2,depth:5),one(9,1,depth:4),one(9,2,depth:2),one(9,2,depth:3),one(9,3,depth:1),one(9,3,depth:2),
         one(9,4,depth:1,spin:0.4),one(10,2,depth:5),one(10,3,depth:4),one(10,4,depth:3,spin:0.4),one(11,2,depth:4),one(11,3,depth:3)])
    static let mandala=CloneRig(base:[CloneLevel(4,[8],spin:0.25)],pads:
        [one(4,3,spin:-0.5),one(4,4,spin:-0.5),one(4,6,spin:-0.5),one(4,8,spin:-0.5),one(4,12,spin:-0.5),one(5,6,1),
         one(5,6,2),one(4,3,depth:3,spin:0.2),one(4,5,depth:2,middle:true,spin:0.3),one(4,6,depth:3,middle:true),one(10,2,depth:3,spin:0.3),one(11,2,depth:2,spin:0.3)])
}
let cloneBanks:[(String,CloneRig)]=[("All shapes",.standard),("Worlds",.worlds),("Radial",.radial),("Dimensions",.dimensions),("Fractals",.fractals),("Mandala",.mandala)]
let clonePresets=[
    FXPreset(name:"All shapes",values:[1,1,1,0.25,1],extra:[:]),
    FXPreset(name:"Worlds",values:[1,1,1,0.4,1],extra:["release":1],rig:.worlds),
    FXPreset(name:"Radial",values:[1,1,1,0.3,1],extra:[:],rig:.radial),
    FXPreset(name:"Dimensions",values:[1,1,0.8,0.3,1],extra:[:],rig:.dimensions),
    FXPreset(name:"Fractals",values:[1,1,0.6,0.35,1],extra:["release":1],rig:.fractals),
    FXPreset(name:"Mandala",values:[1,1,1,0.6,1],extra:["view":2,"release":1],rig:.mandala),
    FXPreset(name:"Fly inside",values:[1.1,1,0.7,0.4,1],extra:["view":3,"release":2],rig:CloneRig(base:[CloneLevel(2,[3,3,3])],pads:CloneRig.standard.pads)),
    FXPreset(name:"Flat and still",values:[1,1,0,0,1],extra:["view":2,"release":0.25],rig:.dimensions)]

// MARK: Geometry
struct CloneCard {var place=SIMD4<Float>(),turn=SIMD4<Float>(),look=SIMD4<Float>()}
struct CloneSpot {
    var p:SIMD3<Double>,s:Double,q=simd_quatd(ix:0,iy:0,iz:0,r:1),hue=0.0
}
private let still=simd_quatd(ix:0,iy:0,iz:0,r:1)
private func turn(_ a:Double,_ x:Double,_ y:Double,_ z:Double)->simd_quatd {simd_quatd(angle:a,axis:SIMD3(x,y,z))}
extension CloneLevel {
    // How many copies one step of this level makes. No geometry needed.
    var step:Int {
        let n:Int
        switch shape {
        case 1:n=x*y
        case 2:n=x*y*z
        case 3:n=x*y*z*w
        case 5:n=x*y*(y+1)/2
        case 7,8:n=x*y
        case 9:n=[2,8,20,48][x-1]
        case 10:n=x+1
        case 11:n=2*x+1
        default:n=x
        }
        return n+(middle && !centered ? 1:0)
    }
    // Shapes that already have a copy in the middle.
    private var centered:Bool {
        switch shape {
        case 0:return x%2==1
        case 1:return x%2==1 && y%2==1
        case 2:return x%2==1 && y%2==1 && z%2==1
        case 3:return x%2==1 && y%2==1 && z%2==1 && w%2==1
        case 4,6:return x==1
        case 11:return true
        default:return false
        }
    }
    // Places inside a ball of radius 1, and the scale that takes a level to the
    // next copy of itself. `angle` is how far it has turned.
    func spots(_ angle:Double,_ spread:Double)->(list:[CloneSpot],again:Double) {
        var out=[CloneSpot](),again:Double?
        // Round shapes face outwards. `flat` ones lie in their own plane.
        func lattice(_ n:Int,_ i:Int,_ most:Int)->Double {Double(2*i-n+1)/Double(most)}
        // Four dimensions turn through two planes at once, then come down to
        // three with the far side smaller.
        func fall(_ p:SIMD4<Double>,_ s:Double) {
            let a=0.45+angle,b=0.3+angle*0.5
            var v=p
            (v.x,v.w)=(cos(a)*v.x-sin(a)*v.w,sin(a)*v.x+cos(a)*v.w)
            (v.y,v.z)=(cos(b)*v.y-sin(b)*v.z,sin(b)*v.y+cos(b)*v.z)
            let k=1.7/(2.3-v.w)
            out.append(CloneSpot(p:SIMD3(v.x,v.y,v.z)*k,s:s*k))
        }
        switch shape {
        case 0:for i in 0..<x {out.append(CloneSpot(p:SIMD3(lattice(x,i,x),0,0),s:1/Double(x)))}
        case 1:
            let m=max(x,y)
            for j in 0..<y {for i in 0..<x {out.append(CloneSpot(p:SIMD3(lattice(x,i,m),-lattice(y,j,m),0),s:1/Double(m)))}}
        case 2:
            let m=max(x,y,z),fit=0.70
            again=1/Double(m)
            for k in 0..<z {for j in 0..<y {for i in 0..<x {
                out.append(CloneSpot(p:SIMD3(lattice(x,i,m),-lattice(y,j,m),lattice(z,k,m))*fit,s:0.9*fit/Double(m)))
            }}}
        case 3:
            let m=Double(max(x,y,z,w)),fit=0.46*m/max(1,m-1)
            for l in 0..<w {for k in 0..<z {for j in 0..<y {for i in 0..<x {
                fall(SIMD4(lattice(x,i,Int(m)),lattice(y,j,Int(m)),lattice(z,k,Int(m)),lattice(w,l,Int(m)))*fit,0.60/m)
            }}}}
        case 4:
            let half=sin(.pi/Double(max(2,x))),s=x==1 ? 0.5:half/(1+half)
            for i in 0..<x {
                let a=tau*Double(i)/Double(x)
                out.append(CloneSpot(p:SIMD3(-sin(a),cos(a),0)*(1-s),s:s,q:turn(a,0,0,1)))
            }
        case 5:
            let row=1/Double(2*y+1),s=row*min(1,2*sin(.pi/Double(max(2,x))))
            for k in 1...y {
                for i in 0..<(x*k) {
                    let a=tau*(Double(i)+0.5*Double(k%2))/Double(x*k)
                    out.append(CloneSpot(p:SIMD3(-sin(a),cos(a),0)*2*row*Double(k),s:s,q:turn(a,0,0,1)))
                }
            }
        case 6:
            let r=0.72,s=x==1 ? 0.6:min(0.34,1.68*r/Double(x).squareRoot())
            for i in 0..<x {
                let h=x==1 ? 0:1-2*(Double(i)+0.5)/Double(x),a=Double(i)*2.399963,flat=max(0,1-h*h).squareRoot()
                let n=SIMD3(flat*sin(a),h,flat*cos(a))
                out.append(CloneSpot(p:x==1 ? SIMD3():n*r,s:s,q:turn(atan2(n.x,n.z),0,1,0)*turn(-asin(clamp(h,-1,1)),1,0,0)))
            }
        case 7:
            let r=0.52,rise=1.7/Double(x),arc=tau*r*Double(z)/Double(x)
            let s=clamp((rise*rise+arc*arc).squareRoot()*0.52,0.04,0.28)
            for j in 0..<y {for i in 0..<x {
                let u=(Double(i)+0.5)/Double(x),a=tau*(u*Double(z)+Double(j)/Double(y))
                out.append(CloneSpot(p:SIMD3(r*sin(a),1.7*(u-0.5),r*cos(a)),s:s,q:turn(a,0,1,0)))
            }}
        case 8:
            let r=0.68,tube=y==1 ? 0:0.25,s=min(0.30,.pi*r/Double(x),y==1 ? 1:1.25 * .pi*tube/Double(y))
            for i in 0..<x {
                let a=tau*Double(i)/Double(x),q=turn(a,0,0,1)
                for j in 0..<y {
                    let b=tau*Double(j)/Double(y)
                    out.append(CloneSpot(p:q.act(SIMD3(0,r+tube*cos(b),tube*sin(b))),s:s,q:q*turn(b - .pi/2,1,0,0)))
                }
            }
        case 9:
            let fit=x<3 ? 1.0:x==3 ? 0.70:0.62
            again=1.0/3
            for c in 0..<81 {
                let v=[c%3-1,c/3%3-1,c/9%3-1,c/27-1]
                if v[x...].contains(where:{$0 != 0}) || v.prefix(x).filter({$0==0}).count>(x==1 ? 0:1) {continue}
                let p=SIMD4(Double(v[0]),Double(v[1]),Double(v[2]),Double(v[3]))*2/3*fit
                if x==4 {fall(p,0.9*fit/3)}else{out.append(CloneSpot(p:SIMD3(p.x,p.y,p.z),s:0.96*fit/3))}
            }
        case 10:
            again=0.5
            if x==2 {
                for i in 0..<3 {let a=tau*Double(i)/3;out.append(CloneSpot(p:SIMD3(-sin(a),cos(a),0)*0.5-SIMD3(0,0.06,0),s:0.42))}
            }else if x==3 {
                out.append(CloneSpot(p:SIMD3(0,0.5,0),s:0.36))
                for i in 0..<3 {let a=tau*Double(i)/3;out.append(CloneSpot(p:SIMD3(sin(a)*0.9428,-0.3333,cos(a)*0.9428)*0.5,s:0.36))}
            }else{
                // The five corners of a simplex are all the same distance apart.
                let k=5.0.squareRoot()
                for v in [SIMD4(1,1,1,-1/k),SIMD4(1,-1,-1,-1/k),SIMD4(-1,1,-1,-1/k),SIMD4(-1,-1,1,-1/k),SIMD4(0,0,0,4/k)] {fall(v*k/4*0.55,0.30)}
            }
        default:
            again=1.0/3
            let s=x<4 ? 0.33:0.26
            for c in 0...(2*x) {
                var p=SIMD4<Double>()
                if c>0 {p[(c-1)/2]=(c%2==0 ? -1:1)*2/3}
                if x==4 {fall(p,s)}else{out.append(CloneSpot(p:SIMD3(p.x,p.y,p.z),s:s))}
            }
        }
        if middle && !centered {out.append(CloneSpot(p:SIMD3(),s:out.map(\.s).max() ?? 0.5))}
        let first=out.first?.s ?? 1
        // A fourth dimension uses the turn itself. The rest turn as a whole.
        let through=shape==3 || (shape>=9 && x==4)
        let upright=shape==2 || shape==6 || shape==7 || shape>=9 && x==3
        let spun=through ? still:turn(angle,0,upright ? 1:0,upright ? 0:1)
        let laid=shape==0 ? (plane==0 ? still:plane==1 ? turn(.pi/2,0,0,1):turn(.pi/2,0,1,0))
            :(plane==0 ? still:plane==1 ? turn(-.pi/2,1,0,0):turn(.pi/2,0,1,0))
        let q=laid*spun,count=Double(max(1,out.count))
        for i in out.indices {
            out[i].p=q.act(out[i].p)*gap*spread
            // A row keeps its copies level whichever way it runs.
            out[i].q=shape==0 ? spun:q*out[i].q
            out[i].s*=size
            out[i].hue=Double(i)/count
        }
        return (out,again.map{$0/max(1e-6,first)} ?? 1)
    }
}

// MARK: Notes to copies
struct CloneBuild {
    var cards=[CloneCard](),view=SIMD4<Float>(3.4,0,0,1)
    // Steps left out because the whole would pass the limit.
    var dropped=0
}
private func glide(_ x:Double)->Double {let u=clamp(x,0,1);return u*u*(3-2*u)}
extension FXUnit {
    // 0 is the plain picture, 1 the finished structure. It swings a little past.
    func unfold(_ h:FXHit,_ t:Double)->Double {
        guard t>=h.t else{return 0}
        let age=t-h.t,x=min(1,age/0.5*0.94+0.06)-1
        let open=1+2.4*x*x*x+1.4*x*x
        return max(0,open)*(1-glide((age-max(h.d,0.12))/max(0.04,track.setting("release"))))
    }
    // What is nested in what: the base first, then the pads as they were struck.
    func nest(_ hits:[FXHit],_ t:Double)->[(level:CloneLevel,open:Double,going:Bool,force:Double)] {
        let rig=track.clonePads
        var keys=[Int:(start:Double,open:Double,going:Bool,hit:FXHit)]()
        for h in hits where h.t<=t {
            let open=unfold(h,t)
            if open<=0 {continue}
            // A key struck again keeps its place and whichever is further open.
            let going=t>h.t+max(h.d,0.12)
            if let k=keys[h.key] {
                keys[h.key]=(min(k.start,h.t),max(k.open,open),k.going && going,k.hit.t>h.t ? k.hit:h)
            }else{keys[h.key]=(h.t,open,going,h)}
        }
        guard !keys.isEmpty else{return []}
        let most=keys.values.map(\.open).max()!,all=keys.values.allSatisfy(\.going)
        var out=rig.base.map{(level:$0,open:most,going:all,force:1.0)}
        for (_,k) in keys.sorted(by:{($0.value.start,$0.key)<($1.value.start,$1.key)}) {
            for l in rig.chain(k.hit.j) {out.append((l,k.open,k.going,0.7+0.3*k.hit.v))}
        }
        return out
    }
    func build(_ hits:[FXHit],_ t:Double,_ clock:Double)->CloneBuild {
        var out=CloneBuild()
        let lane=track.animated(t),spread=lane.height*lane.value(t),pace=lane.drive
        let levels=nest(hits,t),whole=min(1,hits.map{unfold($0,t)}.max() ?? 0)
        let view=clamp(Int(track.setting("view")),0,3),surface=track.setting("face")>0,solid=track.setting("blend")==0
        // Every depth is a step of its own.
        var steps=levels.flatMap{l in Array(repeating:l,count:l.level.depth).enumerated().map{(at:l,last:$0.offset==l.level.depth-1)}}
        // Past the limit, let go of what is closing first and then the finest.
        while steps.reduce(1.0,{$0*Double($1.at.level.step)})>Double(cloneLimit) {
            steps.remove(at:steps.lastIndex{$0.at.going} ?? steps.count-1);out.dropped+=1
        }
        // A strike pushes the structure apart for a moment.
        let kick=hits.filter{$0.t<=t}.map{$0.v*exp(-5*(t-$0.t))}.max() ?? 0
        let eye=3.4,push=(1+0.10*kick)*(view==3 ? 2.3:view==1 ? 0.95:1)
        let yaw=[0.75*sin(tau*clock*pace/16+0.7),tau*clock*pace/32,0,tau*clock*pace/48][view]
        let frame=turn(whole*[0.42,0.42,0,0.2][view],1,0,0)*turn(whole*(view==1 || view==3 ? remainder(yaw,tau):yaw),0,1,0)
        var nodes=[(p:SIMD3<Double>(),s:1.0,q:frame,gain:1.0,hue:0.0)]
        var share=1.0
        for (l,last) in steps {
            let (spots,again)=l.level.spots(tau*l.level.spin*clock*pace/16+(l.level.spin == 0 ? 0:0.15*kick),spread*l.force)
            let open=l.open,near=min(1,open),dim=pow(1/Double(spots.count),1-near*near)
            // Struck together, all copies start as the one picture.
            let kids=spots.map{(p:$0.p*open,s:pow(max(1e-3,$0.s*(last ? 1:again)),open),q:simd_slerp(still,$0.q,near),hue:$0.hue)}
            var next=[(p:SIMD3<Double>,s:Double,q:simd_quatd,gain:Double,hue:Double)]()
            next.reserveCapacity(nodes.count*kids.count)
            for n in nodes {for k in kids {
                next.append((n.p+n.q.act(k.p)*n.s,n.s*k.s,n.q*k.q,n.gain*dim,n.hue+k.hue*share))
            }}
            nodes=next;share*=0.35
        }
        let size=1+(lane.width-1)*whole,color=lane.gap*0.7,grow=1+(push-1)*whole
        out.cards.reserveCapacity(nodes.count)
        for n in nodes {
            let p=n.p*grow,s=n.s*size*(1+(grow-1)*(view==3 ? 1:0)),ahead=eye-p.z
            guard ahead>0.12,s>1e-4 else{continue}
            // The far side is dimmer, a copy at the eye fades, and small copies
            // are lifted because thin lines wash out as they shrink.
            let air=exp(-0.62*max(0,-p.z))*glide((ahead-0.15)/0.7),lift=min(1.5,pow(1/max(0.001,min(1,s)),0.14))
            let gain=n.gain*(1+(air*lift-1)*whole)
            let q=n.q.vector
            out.cards.append(CloneCard(place:SIMD4(Float(p.x),Float(p.y),Float(p.z),Float(s)),
                                       turn:SIMD4(Float(q.x),Float(q.y),Float(q.z),Float(q.w)),
                                       look:SIMD4(Float(gain),Float(color*n.hue*whole),surface ? 1:0,solid ? Float(n.gain*whole):0)))
        }
        // Near copies cover far ones, so the far ones go first.
        if solid {out.cards.sort{$0.place.z<$1.place.z}}
        out.view=SIMD4(Float(eye),Float(whole),0,track.setting("cut")==0 ? 1:0)
        return out
    }
}
extension CloneRig {
    // Copies a chain makes under the base, for the counter in the window.
    func copies(_ c:Int)->(shown:Int,full:Double) {
        let steps=(base+(c<0 ? []:chain(c))).flatMap{Array(repeating:$0.step,count:$0.depth)}
        let full=steps.reduce(1.0){$0*Double($1)}
        var kept=steps
        while kept.reduce(1.0,{$0*Double($1)})>Double(cloneLimit) {kept.removeLast()}
        return (kept.reduce(1,*),full)
    }
}

extension Project {
    // Eight bars of Helix. Shapes first, then chords that nest them, then a
    // mute that chops the last bar and takes everything away.
    static func cloneDemo()->Project {
        var p=Project.helixDemo().forEditing()
        p.name="Hall of Copies";p.version=5
        let host=p.tracks.firstIndex{$0.instrument==helixID}!,end=p.length
        p.tracks[host].name="Helix"
        func part(_ kind:Int,_ notes:[(Int,Double,Double)]) {
            let r=p.insertEffect(kind,on:host)
            p.tracks[r].midi?.notes=notes.filter{$0.1<end}.map{Pitch(pitch:60+$0.0,start:$0.1,duration:min($0.2,end-$0.1),velocity:0.95)}
        }
        part(clonesFX,[(4,2,6),(2,4,4),(6,8,8),(4,12,4),(1,16,4),(11,18,2),(3,20,4),(9,24,6),(4,28,2)])
        part(muteFX,[(5,14,2),(0,23.5,0.5),(1,29,3)])
        return p
    }
}

// MARK: The rig in the device window
extension PluginView {
    static let rigHeight=222.0
    private func pick(_ c:Int) {chain=c;level=0;needsDisplay=true}
    private func setLevels(_ levels:[CloneLevel],_ name:String?=nil) {
        let c=chain
        change{$0.setChain(c,levels,name)}
    }
    private func stepper(_ r:R,_ label:String,_ value:String,_ help:String,_ add:@escaping(Int)->Void) {
        text(label,r.midX,r.minY-8,9.5,soft,.semibold,0.5,false,r.width)
        box(r,ground,6);outline(r,border,6)
        for (j,sign) in ["−","+"].enumerated() {
            let b=R(x:j==0 ? r.minX:r.midX,y:r.minY,width:r.width/2,height:r.height)
            if hot(b) {box(b,white,6,0.07)}
            text(sign,j==0 ? r.minX+10:r.maxX-10,r.midY,12,hot(b) ? white:dim,.semibold,0.5)
            press(b,help+(j==0 ? " · Fewer":" · More")){add(j==0 ? -1:1)}
        }
        text(value,r.midX,r.midY,12.5,white,.bold,0.5,true)
    }
    // The base and the twelve pads, the levels of the one in hand, and what
    // the level in hand is made of.
    func rigDeck(_ y:Double) {
        let t=track,c=tones[t.color],rig=t.clonePads,x=14.0,w=bounds.width-28
        let levels=rig.chain(chain)
        level=clamp(level,0,max(0,levels.count-1))
        box(R(x:x-4,y:y,width:w+8,height:Self.rigHeight-8),0x101218,8,0.72);outline(R(x:x-4,y:y,width:w+8,height:Self.rigHeight-8),border,8)
        // Which chain.
        text("Edit",x+6,y+19,10.5,dim,.semibold)
        chip(R(x:x+36,y:y+8,width:48,height:22),"Base","Levels that are there under every pad",chain<0,c){self.pick(-1)}
        for j in 0..<12 {
            let label=desk.typing?.label(for:t.padKey(j)) ?? String(helixKeys[j]).uppercased()
            chip(R(x:x+92+Double(j)*31,y:y+8,width:28,height:22),label,"Edit what this pad builds: "+rig.names[j],chain==j,helixColors[j]){self.pick(j)}
        }
        let count=rig.copies(chain)
        text(count.full>Double(cloneLimit) ? "\(count.shown) copies · finest left out":"\(count.shown) "+(count.shown==1 ? "copy":"copies"),x+w-104,y+19,10.5,count.full>Double(cloneLimit) ? tones[1]:soft,.medium,1,true)
        let load=R(x:x+w-96,y:y+8,width:92,height:22)
        chip(load,"Mix from  ⌄","Take the base, the pads or one structure from any preset"){self.mixMenu(P(x:load.minX,y:load.maxY))}
        // Its levels, outermost first.
        let room=w-12-34-92,each=min(128,room/Double(max(1,levels.count)))
        for (k,l) in levels.enumerated() {
            chip(R(x:x+6+each*Double(k),y:y+38,width:each-5,height:24),(k==0 ? "":"› ")+l.title,k==0 ? "The outermost level · Click to edit it":"Inside every copy of the level before it",k==level,c,each<90 ? 10:11){self.level=k}
        }
        if levels.isEmpty {text(chain<0 ? "Nothing under the pads. Add a level to put every pad inside it.":"This pad adds nothing to the base.",x+10,y+50,11,dim,.medium)}
        let plus=R(x:x+w-130,y:y+38,width:30,height:24)
        chip(plus,"＋","Nest another level inside",false,c,13) {
            guard levels.count<cloneLevels else{self.desk.message("A chain holds \(cloneLevels) levels · Hold more pads to nest further");return}
            var next=levels;next.append(CloneLevel(4,[6]));self.level=next.count-1;self.setLevels(next)
        }
        for (j,(name,help)) in [("‹","Move this level outwards"),("›","Move this level inwards"),("×","Remove this level")].enumerated() {
            chip(R(x:x+w-96+Double(j)*31,y:y+38,width:29,height:24),name,help) {
                guard levels.indices.contains(self.level) else{return}
                var next=levels
                if j==2 {next.remove(at:self.level)}else{
                    let to=self.level+(j==0 ? -1:1)
                    guard next.indices.contains(to) else{return}
                    next.swapAt(self.level,to);self.level=to
                }
                self.setLevels(next)
            }
        }
        if levels.indices.contains(level) {
            let l=levels[level],k=level,ch=chain,shape=cloneShapes[l.shape],step=(w-8)/12
            for (j,s) in cloneShapes.enumerated() {
                chip(R(x:x+4+step*Double(j),y:y+70,width:step-3,height:22),s.name,s.help,j==l.shape,c,10) {
                    guard j != l.shape else{return}
                    self.change{$0.reshape(ch,k){$0=$0.turned(into:j)}}
                }
            }
            var left=x+6
            for n in shape.counts {
                stepper(R(x:left,y:y+114,width:62,height:24),n.name,"\(l[keyPath:n.path])",n.name+" of the "+shape.name.lowercased()) {d in
                    // Big numbers move in bigger steps, and Shift goes further.
                    let by=(l[keyPath:n.path]>=40 ? 4:l[keyPath:n.path]>=16 ? 2:1)*(self.shift ? 4:1)
                    self.change{$0.reshape(ch,k){$0[keyPath:n.path]=clamp($0[keyPath:n.path]+d*by,n.range.lowerBound,n.range.upperBound)}}
                }
                left+=66
            }
            stepper(R(x:left,y:y+114,width:62,height:24),"Depth","\(l.depth)","How often the shape repeats inside itself. 2 or more is a fractal") {d in
                self.change{$0.reshape(ch,k){$0.depth=clamp($0.depth+d,1,6)}}
            }
            let ways:[String]=l.shape==0 ? ["Across","Up","Deep"]:["Front","Floor","Side"]
            for (j,name) in ways.enumerated() {
                chip(R(x:x+6+Double(j)*54,y:y+148,width:51,height:22),name,l.shape==0 ? "Which way the row runs":"Which way the shape lies",l.plane==j,c,10.5) {
                    self.change{$0.reshape(ch,k){$0.plane=j}}
                }
            }
            chip(R(x:x+174,y:y+148,width:62,height:22),"Middle","Add a copy in the middle",l.middle,c,10.5){self.change{$0.reshape(ch,k){$0.middle.toggle()}}}
            for (j,(name,help)) in [("Spacing","How far this level's copies stand apart"),("Size","Size of everything inside this level"),("Turn","How fast this level turns. The middle stands still")].enumerated() {
                dial(.clone(id,ch,k,j),P(x:x+w-196+Double(j)*76,y:y+126),18,name,help,c,10.5)
            }
        }
        // How the copies look, for the whole effect.
        text("Look",x+6,y+192,10.5,dim,.semibold)
        let looks=[("face",cloneFaces,["Every copy faces you","Copies lie on the structure and turn with it"]),
                   ("cut",cloneCuts,["Soft round copies","The whole square picture"]),
                   ("blend",cloneBlends,["Near copies cover far ones","Copies shine through each other"])]
        for (i,o) in looks.enumerated() {for (j,name) in o.1.enumerated() {
            let on=(t.setting(o.0)>0 ? 1:0)==j
            chip(R(x:x+52+Double(i)*136+Double(j)*63,y:y+181,width:60,height:22),name,o.2[j],on,c,10.5){self.change{$0.set(o.0,j==0 ? nil:1)}}
        }}
    }
    private func mixMenu(_ at:P) {
        let all=cloneBanks,rig=track.clonePads
        // One structure, onto whatever is being edited.
        func singles(_ name:String)->MenuItem {
            let bank=all.first{$0.0==name}!.1
            return MenuItem(name,children:bank.pads.enumerated().map{j,p in
                MenuItem(p.name ?? bank.names[j]){self.level=0;self.setLevels(p.levels,p.name)}
            })
        }
        let bases=[MenuItem("None",on:rig.base.isEmpty){self.mix(base:[])},.line]+all.filter{!$0.1.base.isEmpty}.map{name,bank in
            MenuItem(name,on:rig.base==bank.base){self.mix(base:bank.base)}
        }
        desk.showMenu([MenuItem("Take from a preset"),
            MenuItem("All Pads",art:.symbol("square.grid.3x3.fill"),children:all.map{name,bank in MenuItem(name,on:rig.pads==bank.pads){self.mix(pads:bank)}}),
            MenuItem("Base",art:.symbol("square.3.layers.3d.bottom.filled"),children:bases),
            MenuItem(chain<0 ? "One Structure for the Base":"One Structure for This Pad",art:.symbol("square.dashed"),children:[singles("Worlds"),singles("Fractals")])],nil,self,at)
    }
    func mix(pads bank:CloneRig?=nil,base:[CloneLevel]?=nil) {
        change{t in
            var q=t.clonePads
            if let bank {q.pads=bank.pads}
            if let base {q.base=base}
            t.rig=q==CloneRig.standard ? nil:q
        }
        level=0
    }
}
extension Track {
    // Any set of pads, and half the time something simple to put them in.
    mutating func scatterRig() {
        var q=cloneBanks.randomElement()!.1
        let frames:[CloneLevel]=[CloneLevel(4,[5],spin:0.3),CloneLevel(4,[8],spin:0.2),CloneLevel(1,[3,3]),CloneLevel(2,[2,2,2]),CloneLevel(6,[8],spin:0.3),CloneLevel(0,[3]),CloneLevel(3,spin:0.3)]
        q.base=Bool.random() ? []:[frames.randomElement()!]
        rig=q==CloneRig.standard ? nil:q
    }
}

// MARK: Checks
private func sheet(_ images:[CGImage],_ columns:Int,_ file:String)throws {
    let n=images[0].width,rows=(images.count+columns-1)/columns
    let c=CGContext(data:nil,width:columns*n,height:rows*n,bitsPerComponent:8,bytesPerRow:columns*n*4,space:rgbSpace,bitmapInfo:flags)!
    for (i,im) in images.enumerated() {c.draw(im,in:CGRect(x:i%columns*n,y:(rows-1-i/columns)*n,width:n,height:n))}
    try png(c.makeImage()!,file)
}
extension Project {
    static func cloneStudy(_ host:Int,_ preset:Int,_ notes:[Pitch])->Project {
        var p=(host==loomID ? Project.loomDemo():host==rosetteID ? .rosetteDemo():host==helixID ? .helixDemo():host==latticeID ? .latticeDemo():.beat(1)).forEditing()
        p.version=5;p.bars=16
        var r=p.tracks.firstIndex{$0.instrument==host} ?? 0
        if host<helixID {r=0;p.tracks[0].instrument=host}
        let lane=p.insertEffect(clonesFX,on:r)
        let f=clonePresets[preset]
        p.tracks[lane].device=DeviceState(values:f.values,extra:f.extra.isEmpty ? nil:f.extra,rig:f.rig)
        p.tracks[lane].midi?.notes=notes
        return p
    }
}
// Contact sheets: the pads of every preset, chords, the way a structure opens,
// and every instrument.
func cloneSheets()throws {
    let args=CommandLine.arguments,only=args.firstIndex(of:"--clone-sheets").flatMap{args.count>$0+1 ? args[$0+1]:nil}
    func on(_ s:String)->Bool {only==nil || only!.hasPrefix("--") || only!.split(separator:",").contains(Substring(s))}
    func note(_ k:Int,_ t:Double=1,_ d:Double=8)->Pitch {Pitch(pitch:60+k,start:t,duration:d,velocity:1)}
    if on("presets") {
        for i in clonePresets.indices {
            let list=(0..<12).map{j in autoreleasepool{Scene(.cloneStudy(helixID,i,[note(j)])).render(3.5,size:360)}}
            try sheet(list,6,"build/clones-\(clonePresets[i].name).png")
        }
    }
    if on("motion") {
        let list=[[4],[2],[4,2],[6,4,0]].flatMap{chord in
            [0.02,0.12,0.25,0.4,1,5,8.1,8.3].map{Scene(.cloneStudy(helixID,0,chord.map{note($0)})).render(1+$0,size:240)}
        }
        try sheet(list,8,"build/clones-motion.png")
    }
    if on("hosts") {
        let list=instruments.indices.filter{$0 != riftID}.flatMap{host in [2,4].map{Scene(.cloneStudy(host,0,[note($0,0.5)])).render(1.9,size:300)}}
        try sheet(list,6,"build/clones-hosts.png")
    }
}

private func bytes(_ im:CGImage)->[UInt8] {
    let c=CGContext(data:nil,width:im.width,height:im.height,bitsPerComponent:8,bytesPerRow:im.width*4,space:rgbSpace,bitmapInfo:flags)!
    c.draw(im,in:CGRect(x:0,y:0,width:im.width,height:im.height))
    return Array(UnsafeRawBufferPointer(start:c.data!,count:im.width*4*im.height))
}
func cloneChecks()throws {
    func check(_ ok:Bool,_ what:String)throws {if !ok {throw Problem("Clones: "+what)};print("ok  "+what);fflush(stdout)}
    func far(_ a:[UInt8],_ b:[UInt8])->Double {Double(zip(a,b).reduce(0){$0+abs(Int($1.0)-Int($1.1))})/Double(a.count)}
    func note(_ k:Int,_ t:Double=1,_ d:Double=2,_ v:Double=1)->Pitch {Pitch(pitch:60+k,start:t,duration:d,velocity:v)}
    let empty=FXInput(live:[],midi:[:],pads:[:],clock:nil,audition:false)
    func unit(_ notes:[Pitch],_ preset:Int=0)->FXUnit {
        let p=Project.cloneStudy(helixID,preset,notes);return FXUnit(p,p.tracks.firstIndex{$0.fx==clonesFX}!)
    }
    func build(_ notes:[Pitch],_ t:Double,_ preset:Int=0)->CloneBuild {let u=unit(notes,preset);return u.build(u.hits(t,empty),t,t)}
    // Geometry: the counter agrees with the shape at both ends of every range,
    // copies never share a place, and everything stays in the ball it is given.
    var wrong=[String]()
    for j in cloneShapes.indices {for end in 0..<3 {for middle in [false,true] {
        var l=CloneLevel(j,middle:middle)
        if end<2 {for c in cloneShapes[j].counts {l[keyPath:c.path]=end==0 ? c.range.lowerBound:c.range.upperBound}}
        let s=l.spots(0.3,1).list
        let reach=s.map{simd_length($0.p)}.max() ?? 0
        var seen=Set<SIMD3<Int>>();for q in s {seen.insert(SIMD3(Int((q.p.x*1e4).rounded()),Int((q.p.y*1e4).rounded()),Int((q.p.z*1e4).rounded())))}
        if s.count != l.step || reach>1.45 || seen.count != s.count || !s.allSatisfy({$0.s>0 && $0.s<=1}) || !l.valid {wrong.append("\(l.title) \(s.count)/\(l.step) reach \(reach) places \(seen.count)")}
    }}}
    try check(wrong.isEmpty,"every shape places what it counts"+(wrong.isEmpty ? "":" · \(wrong)"))
    // Presets.
    for (i,f) in clonePresets.enumerated() {
        let p=Project.cloneStudy(helixID,i,(0..<12).map{note($0)})
        try p.validate()
        guard try JSONDecoder().decode(Project.self,from:JSONEncoder().encode(p))==p else{throw Problem("Clones: \(f.name) does not save")}
        guard Set((f.rig ?? .standard).names).count==13 else{throw Problem("Clones: \(f.name) has two pads with one name")}
        for j in 0..<12 where build([note(j)],2.9,i).cards.isEmpty || build([note(j)],2.9,i).dropped>0 {throw Problem("Clones: \(f.name) pad \(j) is empty or too large")}
    }
    try check(true,"all \(clonePresets.count) presets are whole, save and load")
    var broken=Project.cloneStudy(helixID,1,[]);broken.tracks[broken.tracks.count-1].rig?.pads.removeLast()
    try check((try? broken.validate())==nil,"a damaged rig is refused")
    // Chords nest.
    let ring=build([note(4)],2.9).cards.count,cube=build([note(2)],2.9).cards.count
    let both=build([note(4),note(2,1.5,1.5)],2.9),swapped=build([note(2),note(4,1.5,1.5)],2.9)
    try check(ring==8 && cube==27 && both.cards.count==216 && swapped.cards.count==216,"two pads multiply")
    func far(_ a:CloneBuild,_ b:CloneBuild)->Double {zip(a.cards,b.cards).reduce(0){$0+Double(simd_length($1.0.place-$1.1.place))}/Double(a.cards.count)}
    try check(far(both,swapped)>0.05,"the first pad struck is the outer one")
    var high=note(4,1.5,1.5);high.pitch+=12
    try check(build([note(4),high],2.9).cards.count==64,"the same pad an octave up nests inside itself")
    try check(build([note(4)],2.9,2).cards.count==36,"the base holds what a pad builds")
    let full=build((0..<12).map{note($0)},2.9)
    try check(full.cards.count<=cloneLimit && full.cards.count>500 && full.dropped>0,"twelve pads at once stay under the limit, \(full.cards.count) copies")
    // Motion.
    let start=Project.cloneStudy(helixID,0,[note(2)]);var without=start;without.tracks[without.tracks.count-1].mute=true
    let s=Scene(start),plain=Scene(without),n=240
    try check(bytes(s.render(0.9,size:n))==bytes(plain.render(0.9,size:n)) && bytes(s.render(4.2,size:n))==bytes(plain.render(4.2,size:n)),"nothing changes before a note or after its tail")
    let open=[1.001,1.1,1.5].map{far(bytes(s.render($0,size:n)),bytes(plain.render($0,size:n)))}
    try check(open[0]>0.15 && open[0]<open[2],"a structure opens out of the single picture on its first frame")
    let once=bytes(s.render(2.3,size:n));_=s.render(1.2,size:n)
    try check(once==bytes(s.render(2.3,size:n)),"a moment always draws the same")
    // Copies that take over from one another never leave the stage empty.
    let hand=Scene(.cloneStudy(helixID,0,[note(4,1,1),note(6,2,1)]))
    let light=stride(from:1.8,to:2.6,by:0.05).map{t in bytes(hand.render(t,size:120)).reduce(0){$0+Int($1)}}
    try check(light.min()!*3>light.max()!,"one structure hands over to the next")
    // Speed at the size of a movie.
    for (name,notes) in [("64 copies",[note(10)]),("400 copies",[note(9)]),("\(full.cards.count) copies",(0..<12).map{note($0)})] {
        let q=Scene(.cloneStudy(helixID,0,notes));_=q.render(2,size:1080)
        let begin=ProcessInfo.processInfo.systemUptime
        for i in 0..<20 {autoreleasepool{_=q.render(2+Double(i)*0.02,size:1080)}}
        print("    1080 with \(name): \(Int((ProcessInfo.processInfo.systemUptime-begin)*50)) ms")
    }
}

// The device windows of Clones and Mute, driven by real events.
func clonesUI(_ e:Editor,_ capture:(String)throws->Void)throws {
    func check(_ ok:Bool,_ what:String)throws {if !ok {throw Problem("Clones window: "+what)};print("ok  "+what)}
    func paint(_ v:NSView) {let rep=v.bitmapImageRepForCachingDisplay(in:v.bounds)!;v.cacheDisplay(in:v.bounds,to:rep)}
    func shot(_ v:Desk,_ name:String)throws {
        v.printing=true;defer{v.printing=false}
        let rep=v.bitmapImageRepForCachingDisplay(in:v.bounds)!;v.cacheDisplay(in:v.bounds,to:rep)
        try png(rep.cgImage!,"build/\(name).png")
    }
    PresetStore.memory=[:]
    e.replace(.cloneDemo())
    let host=e.p.tracks.firstIndex{$0.instrument==helixID}!,r=e.p.rack(host)[0],mute=e.p.rack(host)[1]
    e.selectLane(r);e.seek(13.4);try capture("Clones")
    e.openPlugin(r)
    guard let view=e.plugins[e.p.tracks[r].midi!.id]?.view else{throw Problem("No Clones window")}
    paint(view)
    func click(_ help:String)throws {
        guard let z=view.zones.last(where:{$0.help==help}) ?? view.zones.last(where:{$0.help.contains(help)}) else{throw Problem("No control: "+help)}
        let at=view.convert(P(x:z.rect.midX,y:z.rect.midY),to:nil)
        for type in [NSEvent.EventType.leftMouseDown,.leftMouseUp] {
            let ev=NSEvent.mouseEvent(with:type,location:at,modifierFlags:[],timestamp:0,windowNumber:view.window!.windowNumber,context:nil,eventNumber:0,clickCount:1,pressure:1)!
            type == .leftMouseDown ? view.mouseDown(with:ev):view.mouseUp(with:ev)
        }
        paint(view)
    }
    func rig()->CloneRig {e.p.tracks[r].clonePads}
    try check(view.bounds.height==PluginView.size(e.p.tracks[r]).height && view.bounds.height>600,"the window has room for the rig")
    let before=e.p
    try click("Edit what this pad builds: Ring");try check(view.chain==4,"a key picks its pad")
    try click("Copies of the ring · More");try check(rig().pads[4].levels[0].x==9 && rig().names[4]=="Ring 9","the stepper adds a copy and the pad says so")
    try click("Nest another level");try check(rig().pads[4].levels.count==2 && view.level==1,"a level can be nested")
    try click("A block of copies");try check(rig().pads[4].levels[1].shape==2 && rig().names[4]=="Ring 9 › Cube 3","and turned into another shape")
    try click("How often the shape repeats inside itself. 2 or more is a fractal · More");try check(rig().pads[4].levels[1].depth==2,"depth makes a fractal")
    try click("Move this level outwards");try check(rig().pads[4].levels.map(\.shape)==[2,4] && view.level==0,"levels can trade places")
    try click("Which way the shape lies");try click("Add a copy in the middle");try check(rig().pads[4].levels[0].middle,"a shape can keep its middle")
    let knob=Knob.clone(view.id,4,0,2);e.setAmount(knob,-0.5);e.sync();try check(e.amount(knob) == -0.5 && rig().pads[4].levels[0].spin == -0.5,"dials reach a level")
    try click("Levels that are there under every pad");try click("Nest another level");try check(rig().base.count==1,"the base holds levels too")
    try e.p.validate()
    try shot(view,"PluginClonesEdit")
    try click("Goes all the way round");try click("Copies lie on the structure");try click("The whole square picture");try click("Copies shine through")
    try check(["view","face","cut","blend"].allSatisfy{e.p.tracks[r].setting($0)==1},"the switches reach the effect")
    while e.p != before && !e.history.isEmpty {e.restore()}
    try check(e.p==before,"every step can be undone")
    try click("Next preset");try check(e.p.tracks[r].rig==CloneRig.worlds && view.track.effectNames[0]=="Cubes","a preset gives the pads new jobs")
    view.mix(pads:.fractals,base:CloneRig.radial.base);try check(rig().pads==CloneRig.fractals.pads && rig().base.count==1,"pads and base can come from different presets")
    for _ in 0..<20 {view.scatter();try e.p.validate()}
    try check(true,"Surprise me always gives something valid")
    e.p.tracks[r].rig = .worlds;e.sync();e.seek(4);try shot(view,"PluginClones")
    // Any other effect in the slot brings the window back to its usual size.
    e.swapEffect(r,echoFX);paint(view);try check(view.bounds.height==404 && e.p.tracks[r].rig==nil,"replacing the effect lets go of the rig")
    e.restore()
    e.openPlugin(mute);e.seek(31)
    let other=e.plugins[e.p.tracks[mute].midi!.id]!.view
    paint(other);guard let z=other.zones.last(where:{$0.help.contains("go quiet")}) else{throw Problem("No sound switch")}
    z.action(z.rect.origin,true);try check(e.p.tracks[mute].silences,"Mute has a sound switch")
    try shot(other,"PluginMute")
    for panel in e.plugins.values {panel.close()}
    e.shelf=1;e.redraw();try capture("ClonesShelf");e.shelf=0
    e.saved=e.p
    print("Clones and Mute windows passed")
}
