import AppKit

// One night sky behind every lit button. The clouds are computed once, at one
// pixel per point, and a button is a window onto them: where it sits decides
// what shows through. Finished patches are kept, so drawing one is one copy.
enum Galaxy {
    // `lit` is for the few primary actions, `on` for whatever is switched on or
    // selected. Each has a brighter copy under the pointer and a darker one held down.
    enum Weight:Int {case lit,on}
    enum Touch:Int {case still,hover,press}
    // The sky repeats after this many points in both directions.
    static let span=384
    struct Cloud {
        var r=0.0,g=0.0,b=0.0
        // Relative luminance, as contrast is measured.
        var light:Double {
            func line(_ v:Double)->Double {v<=0.04045 ? v/12.92:pow((v+0.055)/1.055,2.4)}
            return 0.2126*line(r)+0.7152*line(g)+0.0722*line(b)
        }
    }
    private static let dice:[Double]={
        var seed:UInt64=0x9e3779b97f4a7c15
        return (0..<4096).map{_ in
            seed ^= seed<<13;seed ^= seed>>7;seed ^= seed<<17
            return Double(seed>>40)/Double(1<<24)
        }
    }()
    private static func roll(_ i:Int,_ j:Int,_ salt:Int)->Double {dice[(i&*73&+j&*1021&+salt&*337&+(i&*j&*7))&4095]}
    private static let leans:[(Double,Double)]=(0..<16).map{(cos(Double($0)*tau/16),sin(Double($0)*tau/16))}
    // Gradient noise that wraps after `n` cells, so the sky has no seams.
    private static func noise(_ x:Double,_ y:Double,_ n:Int,_ salt:Int)->Double {
        let fx=x.rounded(.down),fy=y.rounded(.down)
        let u=x-fx,v=y-fy,s=u*u*u*(u*(u*6-15)+10),t=v*v*v*(v*(v*6-15)+10)
        func wrap(_ i:Int)->Int {let m=i%n;return m<0 ? m+n:m}
        let a=wrap(Int(fx)),b=wrap(a+1),c=wrap(Int(fy)),d=wrap(c+1)
        func lean(_ i:Int,_ j:Int,_ x:Double,_ y:Double)->Double {
            let g=leans[Int(roll(i,j,salt)*16)&15]
            return g.0*x+g.1*y
        }
        let p=lean(a,c,u,v),q=lean(b,c,u-1,v),r=lean(a,d,u,v-1),w=lean(b,d,u-1,v-1)
        let top=p+(q-p)*s,low=r+(w-r)*s
        return top+(low-top)*t
    }
    private static func cloud(_ x:Double,_ y:Double,_ cells:Int,_ octaves:Int,_ salt:Int)->Double {
        var sum=0.0,gain=1.0,n=cells
        for k in 0..<octaves {
            sum+=gain*noise(x*Double(n),y*Double(n),n,salt+k*17)
            gain*=0.55;n*=2
        }
        return sum
    }
    private static func ease(_ a:Double,_ b:Double,_ x:Double)->Double {
        let t=clamp((x-a)/(b-a),0,1);return t*t*(3-2*t)
    }
    // Deep indigo, then blue, violet, rose and teal gas with dark lanes in it.
    static func color(_ u:Double,_ v:Double)->Cloud {
        let wx=cloud(u,v,5,3,11),wy=cloud(u,v,5,3,29)
        let x=u+wx*0.08,y=v+wy*0.08
        let gas=ease(-0.42,0.55,cloud(x,y,8,5,47))
        let lane=ease(0,0.24,abs(cloud(x,y,7,4,83)))
        let wisp=pow(1-min(1,abs(cloud(x+wy*0.02,y-wx*0.02,11,4,131))*3.2),3)*gas
        let warm=ease(0.00,0.34,cloud(u+wy*0.04,v-wx*0.04,5,3,101)),cool=ease(0.00,0.34,cloud(u-wx*0.04,v+wy*0.04,5,3,151))
        let violet=ease(-0.25,0.25,cloud(u,v,6,2,197)),lit=gas*(0.50+0.50*lane)
        var c=Cloud(r:0.118,g:0.102,b:0.262)
        func add(_ r:Double,_ g:Double,_ b:Double,_ k:Double){c.r+=r*k;c.g+=g*k;c.b+=b*k}
        let plain=(1-0.85*warm)*(1-0.85*cool)
        add(0.06,0.17,0.36,lit*plain*(1-0.7*violet))
        add(0.22,0.13,0.36,lit*plain*violet)
        add(0.40,0.11,0.24,lit*warm*(1-0.5*cool))
        add(-0.03,0.28,0.29,lit*cool*(1-0.85*warm))
        add(0.16,0.15,0.20,wisp*(0.35+0.65*lane)*0.8)
        return c
    }
    // White text needs a dark enough sky. Bright gas bends towards a ceiling
    // instead of passing it.
    static func bent(_ c:Cloud,_ ceiling:Double)->Cloud {
        let l=c.light
        guard l>ceiling*0.35 else{return c}
        let low=ceiling*0.35,room=ceiling-low,aim=low+room*(1-exp(-(l-low)/room))
        let k=pow(aim/l,1/2.2)
        return Cloud(r:c.r*k,g:c.g*k,b:c.b*k)
    }
    static let sky:CGImage={
        let n=span
        var data=[UInt8](repeating:255,count:n*n*4)
        _=dice;_=leans
        data.withUnsafeMutableBufferPointer{p in
            let base=p.baseAddress!
            DispatchQueue.concurrentPerform(iterations:n){j in
                for i in 0..<n {
                    let c=bent(color(Double(i)/Double(n),Double(j)/Double(n)),0.078),q=base+(j*n+i)*4
                    q[0]=UInt8(clamp(c.b,0,1)*255);q[1]=UInt8(clamp(c.g,0,1)*255);q[2]=UInt8(clamp(c.r,0,1)*255)
                }
            }
        }
        return data.withUnsafeMutableBytes{CGContext(data:$0.baseAddress,width:n,height:n,bitsPerComponent:8,bytesPerRow:n*4,space:rgbSpace,bitmapInfo:flags)!.makeImage()!}
    }()
    // A few tiny stars, in the sky's own places.
    private static func stars(_ area:R,_ visit:(P,Double,Double,Int)->Void) {
        let cell=16.0,n=span/16
        for j in Int(floor(area.minY/cell))...Int(floor(area.maxY/cell)) {
            for i in Int(floor(area.minX/cell))...Int(floor(area.maxX/cell)) {
                let a=((i%n)+n)%n,b=((j%n)+n)%n
                guard roll(a,b,211)<0.42 else{continue}
                let big=roll(a,b,223),at=P(x:(Double(i)+0.1+0.8*roll(a,b,227))*cell,y:(Double(j)+0.1+0.8*roll(a,b,229))*cell)
                visit(at,0.32+0.36*big*big,0.28+0.56*big,[0xffffff,0xcfe0ff,0xffe3ef,0xd6fff5][Int(roll(a,b,233)*4)&3])
            }
        }
    }
    private struct Key:Hashable {let w:Int,h:Int,x:Int,y:Int,radius:Int,look:Int,tint:Int}
    // At most 24 MB of them. A window full of lit buttons needs about two.
    private static var patches=[Key:CGImage](),held=0
    // Whether the mouse button is down. The tests say so themselves.
    static var pressed:Bool?
    static var down:Bool {pressed ?? (NSEvent.pressedMouseButtons & 1==1)}
    // `seed` pins the patch of something that scrolls. Otherwise its place decides.
    static func draw(_ r:R,_ radius:Double=6,_ weight:Weight = .on,_ touch:Touch = .still,_ tint:Int?=nil,seed:Int?=nil) {
        guard r.width>1,r.height>1 else{return}
        func wrap(_ v:Double)->Int {let m=Int(v.rounded())%span;return m<0 ? m+span:m}
        let x=wrap(seed.map{Double($0*149+31)} ?? r.minX+156),y=wrap(seed.map{Double($0*89+17)} ?? r.minY+168)
        let key=Key(w:Int((r.width*2).rounded()),h:Int((r.height*2).rounded()),x:x,y:y,radius:Int(radius*2),look:weight.rawValue*3+touch.rawValue,tint:tint ?? -1)
        if patches[key]==nil {
            let bytes=key.w*key.h*4
            if held+bytes>24<<20 {patches.removeAll(keepingCapacity:true);held=0}
            held+=bytes
            patches[key]=paint(r.width,r.height,P(x:Double(x),y:Double(y)),radius,weight,touch,tint,2)
        }
        if let image=patches[key] {picture(image,r)}
    }
    static func paint(_ w:Double,_ h:Double,_ origin:P,_ radius:Double,_ weight:Weight,_ touch:Touch,_ tint:Int?,_ scale:Double)->CGImage? {
        let pw=Int((w*scale).rounded()),ph=Int((h*scale).rounded())
        guard pw>0,ph>0,let ctx=CGContext(data:nil,width:pw,height:ph,bitsPerComponent:8,bytesPerRow:pw*4,space:rgbSpace,bitmapInfo:flags) else{return nil}
        ctx.scaleBy(x:Double(pw)/w,y:Double(ph)/h)
        let area=R(x:0,y:0,width:w,height:h),n=Double(span),round=min(radius,w/2,h/2)
        ctx.addPath(CGPath(roundedRect:area,cornerWidth:round,cornerHeight:round,transform:nil));ctx.clip()
        ctx.interpolationQuality = .high
        var y = -origin.y
        while y<h {
            var x = -origin.x
            while x<w {ctx.draw(sky,in:R(x:x,y:y,width:n,height:n));x+=n}
            y+=n
        }
        if let tint {ctx.setBlendMode(.color);ctx.setFillColor(rgb(mix(tint,0x8f93a8,0.30),0.60));ctx.fill(area)}
        // `on` sits back a little so a row of them does not shout.
        if weight == .on {ctx.setBlendMode(.normal);ctx.setFillColor(rgb(0x1b1936,0.30));ctx.fill(area)}
        let lift=(weight == .lit ? 0.055:0)+(touch == .hover ? 0.05:0)
        if lift>0 {ctx.setBlendMode(.plusLighter);ctx.setFillColor(CGColor(colorSpace:rgbSpace,components:[lift*0.86,lift*0.86,lift*1.35,1])!);ctx.fill(area)}
        ctx.setBlendMode(.normal)
        stars(R(x:origin.x,y:origin.y,width:w,height:h)){at,size,alpha,color in
            let p=P(x:at.x-origin.x,y:at.y-origin.y)
            // Whole ones only, and none in the band where the words are.
            guard w>34,p.x>4,p.x<w-4,p.y>2.5,p.y<h-2.5,abs(p.y-h/2)>min(8.5,h*0.27) else{return}
            if size>0.58 {ctx.setFillColor(rgb(color,0.14));ctx.fillEllipse(in:R(x:p.x-size*2.4,y:p.y-size*2.4,width:size*4.8,height:size*4.8))}
            ctx.setFillColor(rgb(color,alpha));ctx.fillEllipse(in:R(x:p.x-size,y:p.y-size,width:size*2,height:size*2))
        }
        if touch == .press {ctx.setFillColor(rgb(0x05040f,0.36));ctx.fill(area)}
        else {
            // Light falls from above.
            let shine=CGGradient(colorsSpace:rgbSpace,colors:[rgb(0xffffff,weight == .lit ? 0.085:0.045),rgb(0xffffff,0)] as CFArray,locations:[0,1])!
            ctx.drawLinearGradient(shine,start:P(x:0,y:h),end:P(x:0,y:h*0.4),options:[])
        }
        let line=1.0,inner=area.insetBy(dx:line/2,dy:line/2),corner=max(0,round-line/2)
        ctx.addPath(CGPath(roundedRect:inner,cornerWidth:min(corner,inner.width/2),cornerHeight:min(corner,inner.height/2),transform:nil))
        ctx.setLineWidth(line);ctx.replacePathWithStrokedPath();ctx.clip()
        let rim=rgb(tint ?? 0xc9c8ff),strong=(weight == .lit ? 0.58:0.36)*(touch == .hover ? 1.35:touch == .press ? 0.55:1)
        let edge=CGGradient(colorsSpace:rgbSpace,colors:[rim.copy(alpha:strong)!,rim.copy(alpha:strong*0.36)!] as CFArray,locations:[0,1])!
        ctx.drawLinearGradient(edge,start:P(x:0,y:h),end:.zero,options:[])
        return ctx.makeImage()
    }
}
// As the background of an icon: the galaxy instead of a flat color.
let starlit = -1
extension Board {
    // A lit button. It brightens under the pointer and deepens while it is held.
    func glow(_ r:R,_ radius:Double=6,_ weight:Galaxy.Weight = .on,_ tint:Int?=nil,seed:Int?=nil) {
        Galaxy.draw(r,radius,weight,hot(r) ? (Galaxy.down ? .press:.hover):.still,tint,seed:seed)
    }
    // The same for the quiet ones.
    func sheen(_ r:R,_ radius:Double,_ light:Double=0.07) {
        guard hot(r) else{return}
        if Galaxy.down {box(r,ground,radius,0.42)}else{box(r,white,radius,light)}
    }
}
