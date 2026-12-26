import AppKit
import simd

// The twelve styles. Each is a typeface with a way to arrive, to live with the
// beat and to leave. A style draws one word in the seat it is given, so every
// style works alone, in a line, in a stack and scattered.

// Where a word goes on the stage: its middle, the room it may fill, its lean.
struct Seat {var x=0.0,y=0.0,w=1.84,h=1.3,turn=0.0,whole=true}

// One word at one moment.
struct WordCue {
    // Which characters of the word this note brings. The rest of its syllables
    // have their places kept.
    var text:String,part:Range<Int>
    var kind:Int,look:WordLook,seat=Seat()
    // Beats since it came, how far gone it is from 0 to 1, how long it stays, and
    // the beat of the song, which gives the pulse.
    var age:Double,gone=0.0,span=1.0,beat:Double
    // Beats since a newer word of its phrase came, or 0 for the newest.
    var older=0.0
    // Beats since the first syllable, and whether this one is the last so far.
    var born=0.0,last=true
    var velocity=0.9,seed=0
    var weight=1.0,motion=1.0,gap=1.0,level=1.0,paper=false
}

private func ease(_ x:Double)->Double {let u=clamp(x,0,1);return u*u*(3-2*u)}
private func out(_ x:Double,_ k:Double=3)->Double {1-pow(1-clamp(x,0,1),k)}
// Overshoots by a tenth and settles.
private func pop(_ x:Double)->Double {let u=clamp(x,0,1)-1;return 1+2.7*u*u*u+1.7*u*u}
// The same number between 0 and 1 for the same letter of the same word, always.
private func chance(_ a:Int,_ b:Int=0,_ c:Int=0)->Double {
    var h:UInt64=0x9e3779b97f4a7c15
    for v in [a,b,c] {
        h^=UInt64(bitPattern:Int64(v))
        h=h &* 0xbf58476d1ce4e5b9;h^=h>>29
        h=h &* 0x94d049bb133111eb;h^=h>>32
    }
    return Double(h>>11)/9007199254740992
}
// Where something goes: moves, turns and sizes, each within the one before.
struct Place {
    var m=matrix_identity_float3x3
    static let stage=Place()
    func at(_ x:Double,_ y:Double)->Place {
        var q=self;q.m[2]=m[0]*Float(x)+m[1]*Float(y)+m[2];return q
    }
    func sized(_ x:Double,_ y:Double)->Place {
        var q=self;q.m[0]=m[0]*Float(x);q.m[1]=m[1]*Float(y);return q
    }
    func turned(_ a:Double)->Place {
        if a==0 {return self}
        let c=Float(cos(a)),s=Float(sin(a))
        var q=self;q.m[0]=m[0]*c+m[1]*s;q.m[1]=m[1]*c-m[0]*s;return q
    }
}

struct WordPainter {
    let c:WordCue,word:TypeWord,track:Double,em:Double,grow:Float
    let middle:Double          // half the height of the letters, over the baseline
    private(set) var marks=[Mark]()

    init(_ c:WordCue) {
        self.c=c
        word=TypeCase.shared.word(c.text,c.look.face)
        track=max(-0.06,c.look.track+(c.gap-1)*0.12)
        em=min(c.seat.w/word.width(track),c.seat.h/word.tall)
        middle=word.foot+word.tall/2
        grow=Float(word.face.grow(c.weight))
    }
    // MARK: Colours
    // On a sheet of paper white words turn into dark ink, and light colours get as
    // deep as they have to. Window and Block stand out by themselves.
    func tone(_ hex:Int,_ alpha:Double=1)->SIMD4<Float> {
        var v=SIMD3(Float(hex>>16&255),Float(hex>>8&255),Float(hex&255))/255
        if c.paper,c.kind != 8,c.kind != 9 {
            let light=simd_dot(v,SIMD3(0.3,0.6,0.1)),vivid=v.max()-v.min()>0.4
            if vivid {v*=min(1,0.5/max(light,0.1))}
            else if light>0.45 {v=simd_mix(v*0.28,SIMD3(0.09,0.08,0.1),SIMD3(repeating:max(0,(light-0.6)*2.2)))}
        }
        return SIMD4(v,Float(clamp(alpha*c.level,0,1)))
    }
    var ink:SIMD4<Float> {tone(c.look.ink)}
    var edge:SIMD4<Float> {tone(c.look.edge)}

    // MARK: Places
    // The pulse of the song, 1 on the beat.
    var kick:Double {exp(-(c.beat-floor(c.beat))*5)*c.motion}
    // The plane of the word has its middle at 0 and is measured in ems.
    func plane(_ x:Double,_ y:Double,lean:Double=0,dx:Double=0,dy:Double=0)->Place {
        Place.stage.at(c.seat.x+dx,c.seat.y+dy).turned(c.seat.turn+lean).sized(x,y)
    }
    func pen(_ i:Int)->Double {word.letters[i].x+track*Double(i)-word.left-word.width(track)/2}
    func half(_ i:Int)->Double {let b=word.letters[i].shape.box;return b.z>b.x ? Double(b.x+b.z)/2:word.letters[i].wide/2}
    // The letters this note brings, in the order they are read.
    var mine:[(i:Int,k:Int)] {
        word.letters.indices.filter{c.part.contains(word.letters[$0].at) && !word.letters[$0].shape.empty}.map{($0,word.letters[$0].at-c.part.lowerBound)}
    }
    // The same with the syllables before it.
    var soFar:[Int] {word.letters.indices.filter{word.letters[$0].at<c.part.upperBound && !word.letters[$0].shape.empty}}
    // A letter in its place, turned and scaled around its own middle.
    func spot(_ m:Place,_ i:Int,_ x:Double=1,_ y:Double=1,lean:Double=0,dx:Double=0,dy:Double=0)->Place {
        let h=half(i)
        return m.at(pen(i)+h+dx,dy).turned(lean).sized(x,y).at(-h,-middle)
    }
    mutating func add(_ i:Int,_ place:Place,_ ink:SIMD4<Float>,line:Double=0,_ change:(inout Mark)->Void={_ in}) {
        guard ink.w>0.002 else{return}
        var k=Mark(shape:word.letters[i].shape,m:place.m,ink:ink)
        k.grow=grow;k.line=Float(line)
        change(&k);marks.append(k)
    }
    mutating func shape(_ s:Outline,_ place:Place,_ ink:SIMD4<Float>,_ change:(inout Mark)->Void={_ in}) {
        guard ink.w>0.002 else{return}
        var k=Mark(shape:s,m:place.m,ink:ink)
        change(&k);marks.append(k)
    }

    // MARK: The styles
    mutating func paint() {
        guard c.level>0.002,!word.letters.isEmpty else{return}
        switch c.kind {
        case 0:slam()
        case 1:type()
        case 2:tall()
        case 3:slice()
        case 4:neon()
        case 5:rows()
        case 6:ring()
        case 7:wall()
        case 8:window()
        case 9:block()
        case 10:title()
        default:collage()
        }
    }
    // Hits the stage from the front, shakes, and leaves two rings of itself.
    private mutating func slam() {
        let m=c.motion,a=c.age,force=(0.5+0.5*c.velocity)*m,n=Double(c.seed)
        let lean=(chance(c.seed,1)-0.5)*0.15*min(1,m),shake=0.05*force*exp(-a*7)
        let stretch=clamp(0.52*c.seat.h/(em*word.tall),1,1.9)*(1-ease(c.gone))
        let pulse=a>0.6 ? 0.025*kick:0
        let big=1+0.75*force*exp(-a*13)+0.010*m*min(a,8)+pulse
        let base=plane(em*big,em*big*stretch,lean:lean,dx:shake*sin(a*61+n),dy:shake*cos(a*47+n*2))
        if a<1.1 && m>0 {
            let u=out(a/1.1),left=pow(1-a/1.1,1.6)
            for j in [2.0,1] {
                let s=em*big*(1+0.34*u*j*force),ghost=plane(s,s*stretch,lean:lean)
                for l in mine {add(l.i,spot(ghost,l.i),tone(c.look.edge,left*(j==1 ? 0.9:0.5)),line:0.007)}
            }
        }
        for l in mine {add(l.i,spot(base,l.i),ink)}
    }
    // One key after another, each a little off, with a block for a cursor.
    private mutating func type() {
        let n=Double(max(1,c.part.count)),pace=min(0.12,0.6*c.span/n)/max(0.25,c.motion)
        let shown=c.gone>0 ? Int(ceil(n*(1-c.gone*1.15))):Int(floor(c.age/pace))+1
        let base=plane(em,em)
        var end = -word.width(track)/2
        for l in mine {
            if l.k==0 {end=pen(l.i)+Double(word.letters[l.i].shape.box.x)-0.04}
            guard l.k<shown else{continue}
            let since=max(0,c.age-Double(l.k)*pace),lean=(chance(c.seed,l.k,3)-0.5)*0.05,up=(chance(c.seed,l.k)-0.5)*0.035
            end=pen(l.i)+Double(word.letters[l.i].shape.box.z)
            add(l.i,spot(base,l.i,lean:lean,dy:up),ink){$0.grow+=Float(0.03*exp(-since*14))}
        }
        // It waits after the newest letter and blinks in time.
        let busy=c.age<n*pace+0.25 || c.gone>0,lit=c.beat-floor(c.beat)<0.5
        if c.older==0,c.gone<1,busy || lit {
            shape(.block,base.at(end+0.09+max(0,track)*0.5,-middle-0.09).sized(0.46,word.tall+0.18),edge)
        }
    }
    // Letters grow to the full height of the stage. Strokes keep their weight.
    private mutating func tall() {
        let m=c.motion,seat=c.seat,full=seat.whole ? 1.8:seat.h
        let wide=min(seat.w/word.width(track),full/word.tall*1.15),letters=mine,down=c.seed%2==1
        let n=Double(max(1,letters.count-1)),base=Place.stage.at(seat.x,seat.y).turned(seat.turn),cap=Float(word.tall)
        for l in letters {
            let k=Double(l.k),late=k*min(0.07,0.45*c.span/n),age=c.age-late
            guard age>=0 || m==0 else{continue}
            let up=m==0 ? 1:pop(age/0.32)
            // A wave runs through the letters, once every two beats.
            let sway=0.5-0.5*cos((c.beat/2-k/(n+1))*tau),calm=ease((age-0.3)/0.5)
            let wave=1-0.42*min(1.2,m)*sway*calm,shut=1-0.94*ease(c.gone*1.5-0.5*k/(n+1))
            let h=full*(0.07+0.93*up)*wave*shut
            let slim=Self.slanted(word.letters[l.i],c.text)
            let y=slim ? h/word.tall:min(wide*1.1,h/word.tall),extra=slim ? 0:max(0,h/y-word.tall)
            let foot=down ? full/2-h:-full/2
            add(l.i,base.at(wide*pen(l.i),foot).sized(wide,y).at(0,-word.foot),ink){$0.tall=Float(extra);$0.cap=cap}
        }
    }
    // Slanted strokes would break where a letter stretches, so those letters
    // stretch as a whole.
    private static func slanted(_ l:TypeWord.Letter,_ text:String)->Bool {
        let ch=text[text.index(text.startIndex,offsetBy:min(l.at,text.count-1))]
        return "AKMNVWXYZ4/7%".contains(ch) || !ch.isASCII
    }
    // Strips slide in from both sides and lock. Every beat knocks some loose.
    private mutating func slice() {
        let m=c.motion,count=9,a=c.age,beat=Int(floor(c.beat)),frac=c.beat-floor(c.beat),size=c.seat.w/1.84
        let stretch=clamp(0.56*c.seat.h/(em*word.tall),1,3),low=word.foot-0.22,step=(word.tall+0.42)/Double(count)
        func offset(_ k:Int)->Double {
            let side=k%2==0 ? 1.0:-1.0,late=chance(c.seed,k)*0.10
            var x=m>0 ? side*2.6*(1-out((a-late)/0.42,4)):0
            if a>0.55,chance(k,beat)>0.55 {x+=(chance(c.seed,k,beat)-0.5)*0.22*m*exp(-frac*7)}
            return x-side*2.8*pow(clamp(c.gone*1.25-late*2,0,1),3)
        }
        let slide=(0..<count).map(offset),split=(0.011+0.05*m*exp(-a*3)+0.02*kick)*size
        for copy in [1,2,0] {
            let color=copy==0 ? ink:tone(copy==1 ? c.look.edge:c.look.other,0.95)
            for k in 0..<count {
                let apart=copy==0 ? 0:split*(1+chance(k,copy))*(copy==1 ? -1:1)
                let base=plane(em,em*stretch,dx:slide[k]*size+apart)
                let part=SIMD4<Float>(-1e4,Float(low+step*Double(k)),1e4,Float(low+step*Double(k+1)))
                for l in mine {add(l.i,spot(base,l.i),color){$0.part=part}}
            }
        }
    }
    // The word so far as one outline, for what reaches from it into the open. New
    // letters come in at `fresh` of their size.
    private func joined(_ size:Double,_ fresh:Double=1)->Outline {
        var lines=[SIMD4<Float>]()
        for i in soFar {
            let x=Float(pen(i)),y=Float(-middle),all=word.letters[i].shape.cut(Float(size)).all
            if fresh==1 || word.letters[i].at<c.part.lowerBound {lines+=all.map{$0+SIMD4(x,y,x,y)}}
            else{
                let k=Float(fresh),h=Float(half(i)),m=Float(middle)
                lines+=all.map{SIMD4(x+h+($0.x-h)*k,($0.y-m)*k,x+h+($0.z-h)*k,($0.w-m)*k)}
            }
        }
        return Outline(lines)
    }
    // Lines travel outward from the word like rings on water.
    private mutating func neon() {
        let m=c.motion,a=c.age,s=em*(1+0.02*kick),fade=1-ease(c.gone),own=grow,base=plane(s,s)
        if c.last {
            let gap=(c.seat.whole ? 0.088:0.05)*(0.6+0.4*c.gap)/s,room=(c.seat.whole ? 1.7:c.seat.h*0.6+0.12)/s
            let reach=max(gap*0.5,room*out(c.born/1.8,3)*(0.5+0.5*c.velocity)*(1+0.5*c.gone))
            // One ring further with every beat, quickest on the beat itself.
            let step=(floor(c.born)+out(c.born-floor(c.born),2))*min(1,m),far=edge
            shape(joined(50),base,tone(c.look.ink,fade)){
                $0.kind = .rings;$0.edge=far;$0.line=0.0115;$0.grow=own
                $0.more=SIMD4(Float(step-floor(step)),Float(gap),Float(reach),0)
            }
        }
        let light=tone(c.look.other,min(1,a*12)*(1-ease(c.gone*1.6)))
        for l in mine {add(l.i,spot(base,l.i),light)}
    }
    // The word over and over in rows that pass each other.
    private mutating func rows() {
        let m=c.motion,a=c.born,seat=c.seat,near=5
        guard seat.whole else{
            // In a phrase, outlines slip off the word and jump back on the beat.
            let open=(m==0 ? 1:pop(c.age/0.22))*(1-ease(c.gone)),slip=seat.h*0.085*(1+0.8*kick)*c.gap
            guard open>0.01 else{return}
            for r in [3.0,2,1] {
                let base=plane(em,em*open,dx:slip*r,dy:-slip*r)
                for l in mine {add(l.i,spot(base,l.i),tone(c.look.ink,1.1-0.27*r),line:0.0055)}
            }
            let base=plane(em,em*open),color=simd_mix(tone(c.look.other),ink,SIMD4(repeating:Float(ease(c.older/0.3))))
            for l in mine {add(l.i,spot(base,l.i),color)}
            return
        }
        let row=0.292,size=row*0.84/word.tall,step=(word.width(track)+0.30)*size
        // The bright row jumps on every beat.
        let bright=[0,-2,1,-1,2][Int(floor(a+1e-6))%5]
        let middle=Place.stage.at(seat.x,seat.y).turned(seat.turn-0.13)
        for r in -near...near {
            let off=Double(abs(r)),away=ease(c.gone*1.7-(Double(near)-off)*0.14)
            let open=m==0 ? 1-away:pop((c.age-off*0.045)/0.22)*(1-away)
            guard open>0.01 else{continue}
            let way=r%2==0 ? 1.0:-1.0,start=Double(r)*0.37*step+way*0.20*m*a
            let on=r==bright,color=on ? tone(c.look.other):ink,line=r%2 != 0 && !on ? 0.0065:0
            let copies=Int(ceil(1.45/step))+1,first=start-floor(start/step+0.5)*step
            for k in -copies...copies {
                let x=first+Double(k)*step
                if abs(x)>1.4+step/2 {continue}
                let base=middle.at(x,-Double(r)*row).sized(size,size*open)
                for l in mine {add(l.i,spot(base,l.i),color,line:line)}
            }
        }
    }
    // Type on three circles that turn against each other, a step on every beat.
    private mutating func ring() {
        let m=c.motion,a=c.born,seat=c.seat,gone=1-ease(c.gone)
        guard seat.whole else{
            // In a phrase, the letters ride on a wave.
            let stage=Place.stage.at(seat.x,seat.y).turned(seat.turn),high=0.17*seat.h*min(1.5,m),turn=c.beat*tau/4
            for l in mine {
                let grown=m==0 ? 1:pop((c.age-Double(l.k)*0.04)/0.2)
                guard grown>0.01 else{continue}
                let x=(pen(l.i)+half(l.i))*em,at=(seat.x+x)*4.2-turn,lean=atan(high*4.2*cos(at)),size=em*0.94*grown*gone
                var color=simd_mix(tone(c.look.other),ink,SIMD4(repeating:Float(ease(c.older/0.3))))
                color.w*=Float(gone)
                add(l.i,stage.at(x,high*sin(at)).turned(lean).sized(size,size).at(-half(l.i),-middle),color)
            }
            return
        }
        let step=(floor(a)+pop(a-floor(a)))*tau/24*m
        let rings=[(0.745,0.235),(0.47,0.165),(0.255,0.105)]
        for (q,(r,height)) in rings.enumerated() {
            let way=q%2==0 ? 1.0:-1.0,spread=1+0.9*way*pow(c.gone,2),radius=r*spread
            let round=tau*r,wide=word.width(track)+0.34+track,natural=wide*height/word.tall
            let times=max(1,Int((round/natural).rounded())),size=round/(wide*Double(times))*spread
            var color=q%2==0 ? ink:tone(c.look.other)
            color.w*=Float(gone)
            let total=Double(times*max(1,mine.count)),start=way*step+tau/4-(q==1 ? 0.4:0)
            for t in 0..<times {
                for (j,l) in mine.enumerated() {
                    let order=Double(t*mine.count+j)/total,grown=m==0 ? 1:pop((c.age-order*0.55-Double(q)*0.12)/0.2)
                    guard grown>0.01 else{continue}
                    let along=(Double(t)*wide+pen(l.i)+half(l.i))*size,angle=start-along/radius
                    let place=Place.stage.at(seat.x+cos(angle)*radius,seat.y+sin(angle)*radius).turned(angle-tau/4)
                    add(l.i,place.sized(size*grown,size*grown).at(-half(l.i),-middle),color)
                }
            }
        }
    }
    // A line of a poster. It rises into its slot, and cools once the next is up.
    private mutating func wall() {
        let up=c.motion==0 ? 1:out(c.age/0.34,4),room=c.seat.h*1.06
        let drop = -(1-up)*room+pow(c.gone,2)*room*1.05
        let base=plane(em,em,dy:drop),cool=ease(c.older/0.3)
        let tint=simd_mix(edge,ink,SIMD4(repeating:Float(c.seat.whole && c.older==0 ? 0:cool)))
        let from=Float((-room/2-drop)/em+middle),to=Float((room/2-drop)/em+middle)
        for l in mine {add(l.i,spot(base,l.i),tint){$0.part.y=from;$0.part.w=to}}
    }
    // A sheet of colour with the word cut out of it. What plays under it shows
    // through, and at the end the stage comes through the letters.
    private mutating func window() {
        // One sheet for the whole word, whoever brought the last syllable.
        guard c.last else{return}
        let m=c.motion,a=c.born,seat=c.seat,stretch=clamp(0.78*seat.h/(em*word.tall),1,3)
        let open=m==0 ? 1:max(0.01,pop(c.age/0.34)),first=c.part.lowerBound==0
        let slow=1+0.012*m*min(a,8)+0.03*kick*ease(a-0.5),s=(first ? open:1)*slow
        let sheet=tone(c.look.recolor ? c.look.ink:[c.look.ink,c.look.edge,c.look.other][c.seed%3]),own=grow
        guard seat.whole else{
            // In a phrase, every word has a card of its own.
            let k=open*(1-ease(c.gone)),wide=Float((seat.w/2+min(0.12,0.22*seat.h))/em),high=Float((seat.h/2+0.03)/em)
            guard k>0.01 else{return}
            shape(joined(em*540),plane(em*k,em*k),sheet){$0.kind = .hole;$0.grow=own;$0.part=SIMD4(-wide,-high,wide,high)}
            return
        }
        // It flies through the thickest part of a letter, not between two.
        let near=soFar.min{abs(pen($0)+half($0))<abs(pen($1)+half($1))}
        let fly=exp(5.2*pow(c.gone,2)),aim=c.gone>0 ? near.map{core(word.letters[$0].shape,$0)} ?? .zero:.zero
        let zoom=em*s*fly,x=aim.x*em*(1-fly)*s,y=aim.y*em*stretch*(1-fly)*s
        shape(joined(em*540*min(fly,4),first ? 1:open),plane(zoom,zoom*stretch,dx:x,dy:y),sheet){$0.kind = .hole;$0.grow=own}
    }
    // A point well inside a letter, in the plane of the word.
    private func core(_ s:Outline,_ i:Int)->SIMD2<Double> {
        let lines=s.cut(20).all
        var best=0.0,at=SIMD2(pen(i)+half(i),0.0)
        for gx in 1..<12 {
            for gy in 1..<12 {
                let p=SIMD2(s.box.x+(s.box.z-s.box.x)*Float(gx)/12,s.box.y+(s.box.w-s.box.y)*Float(gy)/12)
                var turns=0,d=Float.infinity
                for l in lines {
                    let a=SIMD2(l.x,l.y),ab=SIMD2(l.z,l.w)-a,ap=p-a
                    d=min(d,simd_length(ap-ab*simd_clamp(simd_dot(ap,ab)/simd_dot(ab,ab),0,1)))
                    let side=ab.x*ap.y-ab.y*ap.x
                    if (l.y<=p.y) != (l.w<=p.y) {turns+=l.y<=p.y ? (side>0 ? 1:0):(side<0 ? -1:0)}
                }
                if turns != 0,Double(d)>best {best=Double(d);at=SIMD2(pen(i)+Double(p.x),Double(p.y)-middle)}
            }
        }
        return at
    }
    // Solid letters that swing round their own upright.
    private mutating func block() {
        let m=c.motion,a=c.age,seat=c.seat,letters=mine,n=Double(max(1,letters.count-1))
        let stretch=clamp(0.55*seat.h/(em*word.tall),1,2.4),size=min(em*0.94,seat.h/word.tall),far=3.0
        let yaw=0.46*m*sin(c.beat*tau/8+0.7),nod = -0.24*m+0.06*m*sin(c.beat*tau/8)
        var solid=[(z:Double,i:Int,place:Place,eye:SIMD2<Double>,near:Double,lit:Double)]()
        let stage=Place.stage.at(seat.x,seat.y).turned(seat.turn),side=edge
        for l in letters {
            let late=Double(l.k)*min(0.07,0.4*c.span/n),up=m==0 ? 1:pop((a-late)/0.42)
            let own=(1-up)*1.9-ease(c.gone*1.6-0.6*Double(l.k)/(n+1))*1.75
            guard abs(own)<1.6 else{continue}
            // Turned in place, then with the word, then nodding.
            let spin=yaw+own,cy=cos(yaw),sy=sin(yaw),cs=cos(spin),ss=sin(spin),cn=cos(nod),sn=sin(nod)
            func room(_ p:SIMD3<Double>)->SIMD3<Double> {SIMD3(p.x,p.y*cn-p.z*sn,p.y*sn+p.z*cn)}
            let x=(pen(l.i)+half(l.i))*size,hub=room(SIMD3(x*cy,0,x*sy))
            let u=room(SIMD3(cs,0,ss))*size,v=room(SIMD3(0,1,0))*size*stretch,w=room(SIMD3(-ss,0,cs))
            // The front stands a little before the middle, so letters turn on
            // their middle and not on their face.
            let deep=0.5*size,o=hub-w*deep*0.5-u*half(l.i)-v*middle
            func column(_ p:SIMD3<Double>,_ one:Double)->SIMD3<Float> {SIMD3(Float(p.x),Float(p.y),Float(one+p.z/far))}
            let map=simd_float3x3(column(u,0),column(v,0),column(o,1))
            // The eye, seen from the letter.
            let eye=SIMD3(0,0,-far)-o,front=simd_dot(eye,w)
            guard front<0 else{continue}
            let e=SIMD2(simd_dot(eye,u)/simd_dot(u,u),simd_dot(eye,v)/simd_dot(v,v))
            solid.append((hub.z,l.i,Place(m:stage.m*map),e,deep / -front,0.72+0.28*cs*cn))
        }
        // The far ones first.
        for s in solid.sorted(by:{$0.z>$1.z}) {
            var face=ink*Float(s.lit)
            face.w=ink.w
            add(s.i,s.place,face){$0.kind = .solid;$0.edge=side;$0.more=SIMD4(Float(s.eye.x),Float(s.eye.y),Float(s.near),0)}
        }
    }
    // The opening of a film: letters come out of a blur and drift apart.
    private mutating func title() {
        let m=c.motion,letters=mine,wide=1+0.07*m*(1-exp(-c.age*0.45))
        let base=plane(em,em)
        for l in letters {
            let late=chance(c.seed,l.k,9)*min(0.55,c.span*0.35)*m,u=m==0 ? 1:clamp((c.age-late)/0.8,0,1)
            let gone=ease(c.gone*1.5-0.5*chance(c.seed,l.k,4)),soft=0.20*pow(1-u,2)+0.16*gone
            let x=(pen(l.i)+half(l.i))*(wide-1)
            var color=ink
            color.w*=Float(ease(u*1.4)*(1-gone))
            add(l.i,spot(base,l.i,dx:x),color){$0.soft=soft<0.006 ? 0:Float(soft)}
        }
        guard c.seat.whole else{return}
        // Alone on the stage it stands between two fine lines.
        let run=out(c.age/1.6,3)*(1-ease(c.gone))*0.5,y=word.tall*em*1.35
        for side in [-1.0,1] {
            shape(.block,Place.stage.at(c.seat.x-run,c.seat.y+side*y-0.0015).sized(run*2,0.003),tone(c.look.edge,0.9*ease(c.age*2)*(1-c.gone)))
        }
    }
    // Every letter from another magazine, on its own scrap of paper.
    private mutating func collage() {
        let m=c.motion,letters=mine.filter{word.letters[$0.i].at<c.text.count},all=Array(c.text),n=all.count
        // Long words take two rows, so that the scraps stay large.
        let two=n>6 && c.seat.whole,per=two ? (n+1)/2:n,rows=two ? 2:1,seat=c.seat
        let cell=min(seat.w/(Double(per)*0.98),seat.h/(Double(rows)*(seat.whole ? 1.22:1)))
        // Scraps are moved by hand, twice a beat.
        let pose=m==0 ? 0:Int(floor(c.beat*2+1e-6))
        for l in letters {
            let at=word.letters[l.i].at,row=at/per,col=at%per,count=row==rows-1 ? n-per*(rows-1):per
            let late=Double(l.k)*min(0.08,0.5*c.span/Double(max(1,n)))
            guard c.age>=late || m==0 else{continue}
            let s=c.seed*31+at,choice=Int(chance(s,1)*8)%8
            let paper=[0xf2e8d5,0x16161a,0xe5322d,0xf6c915,0xf7f4ec,0x2f6fe0,0xf2a7c3,0xd9d2c0][choice],type=[0x17151a,0xf6f1e4,0xfff6e6,0x17151a,0xd42a26,0xfdf6e3,0x231318,0x1f4fa8][choice]
            let faces=["Impact","Didot-Bold","AmericanTypewriter-Bold","Futura-CondensedExtraBold","Superclarendon-Black","HelveticaNeue-Bold","BodoniSvtyTwoITCTT-Bold","GillSans-UltraBold","Rockwell-Bold"]
            let face=c.look.own ? c.look.face:faces[Int(chance(s,2)*9)%9]
            let glyph=chance(s,3)<0.45 && !c.look.own ? String(all[at]).lowercased():String(all[at])
            let own=TypeCase.shared.word(glyph,face)
            guard let first=own.letters.first(where:{!$0.shape.empty}) else{continue}
            let hit=m==0 ? 0:1-out((c.age-late)/0.16,3)
            let tilt=(chance(s,5)-0.5)*0.30+(chance(s,6,pose)-0.5)*0.09*m+hit*0.5
            let fall=pow(c.gone,2)*(1.6+chance(s,7)),x=(Double(col)-Double(count-1)/2)*cell,y=(Double(rows-1)/2-Double(row))*cell*1.16
            let across=(chance(s,8,pose)-0.5)*0.03*m*cell,up=((chance(s,9)-0.5)*0.16+(chance(s,10,pose)-0.5)*0.03*m)*cell
            let big=cell*(1+0.9*hit),stage=Place.stage.at(seat.x,seat.y).turned(seat.turn)
            let lies=tilt+fall*(chance(s,11)-0.5)*2,place=stage.at(x+across,y+up-fall).turned(lies).sized(big,big)
            let shade=stage.at(x+across+0.018,y+up-fall-0.03).turned(lies).sized(big,big)
            let scrap=Self.scraps[Int(chance(s,12)*Double(Self.scraps.count))%Self.scraps.count]
            let tint=c.look.recolor && choice%2==0 ? c.look.ink:paper
            shape(scrap,shade,SIMD4(0,0,0,Float(0.55*c.level*(1-hit)))){$0.soft=0.05}
            shape(scrap,place,SIMD4(plain(tint),Float(c.level)))
            let size=min(0.80/max(0.2,own.high-own.low),0.78/max(0.2,own.right-own.left),1.3)
            let print=place.sized(size,size).at(-(own.left+own.right)/2,-(own.low+own.high)/2)
            var k=Mark(shape:first.shape,m:print.m,ink:SIMD4(plain(type),Float(c.level)))
            k.grow=Float(own.face.grow(c.weight));marks.append(k)
        }
    }
    private func plain(_ hex:Int)->SIMD3<Float> {SIMD3(Float(hex>>16&255),Float(hex>>8&255),Float(hex&255))/255}
    // Torn paper: a card whose edges wander.
    private static let scraps:[Outline]=(0..<10).map{q in
        var points=[SIMD2<Float>]()
        let w=0.44+0.05*chance(q,1),h=0.50+0.06*chance(q,2)
        for side in 0..<4 {
            for i in 0..<9 {
                let u=Double(i)/9*2-1,rough=side==q%4 ? 0.030:0.007,bump=(chance(q,side,i+20)-0.5)*2*rough
                let skew=(chance(q,side,3)-0.5)*0.10*u
                switch side {
                case 0:points.append(SIMD2(Float(u*w),Float(-h+bump+skew)))
                case 1:points.append(SIMD2(Float(w+bump+skew),Float(u*h)))
                case 2:points.append(SIMD2(Float(-u*w),Float(h+bump+skew)))
                default:points.append(SIMD2(Float(-w+bump+skew),Float(-u*h)))
                }
            }
        }
        return Outline(points.indices.map{i in let a=points[i],b=points[(i+1)%points.count];return SIMD4(a.x,a.y,b.x,b.y)})
    }
}
