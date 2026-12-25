import AppKit
import Metal
import simd

// A neutral set for looking at one model: a dark floor, two softboxes and a
// warm key light. The camera stands back far enough to see all of it.
extension Diorama {
    static func bench(_ m:Model,turn:Float=0,tilt:Float=0.28,pose:Float=0,light on:Float=1,shine:V3 = .zero,night:Bool=false,near:Float=1)->Diorama {
        var s=Diorama()
        let size=max(m.extent.y,simd_length(SIMD2(m.extent.x,m.extent.z))*0.9),base=m.center.y-m.extent.y,k=1/max(0.001,size)
        let q=spin(turn),c=q.act(V3(m.center.x,0,m.center.z))
        var p=Prop(at:V3(-c.x,-base,-c.z)*k,size:k,turn:q)
        p.glow=V4(shine,on);p.move.x=pose
        s.sets=[Set(model:m,props:[p])]
        let tall=m.extent.y*k
        s.aim=V3(0,tall*0.98,0);s.angle=30
        s.eye=s.aim+V3(0,sin(tilt),cos(tilt))*4.6/near
        s.floor=0;s.mirror=0.5;s.groundRough=0.22;s.ground=night ? light(0x05070c):light(0x101318);s.edge=9
        s.middle=V3(0,tall,0);s.reach=2.4;s.focus=simd_length(s.eye-s.aim)
        s.cards=[Card(way:V3(-0.8,0.5,0.5),half:SIMD2(0.45,0.8),color:light(0xbcd4ff,night ? 0.6:2.6),soft:0.12),Card(way:V3(0.9,0.25,-0.5),half:SIMD2(0.18,1.0),color:light(0xffd9b0,night ? 0.7:4),soft:0.08),
                 Card(way:V3(0.05,1,-0.1),up:V3(0,0,1),half:SIMD2(0.8,0.5),color:light(0xe8f0ff,night ? 0.25:1.4),soft:0.2)]
        if night {s.sun=light(0x7fa0ff,0.5);s.top=light(0x10182c);s.horizon=light(0x0c1220);s.bottom=light(0x04060a)}
        else{s.sun=light(0xfff0dd,2.3);s.top=light(0x39465c);s.horizon=light(0x222a36);s.bottom=light(0x0b0d11)}
        s.haze=s.horizon
        return s
    }
}
func still(_ s:Diorama,_ n:Int)->CGImage? {
    guard let engine=Backlot.engine else{return nil}
    return Take.still(n){engine.encode($0,s,nil,$1)}?.makeImage()
}
func contact(_ images:[CGImage],_ columns:Int,_ file:String)throws {
    let n=images[0].width,rows=(images.count+columns-1)/columns,c=CGContext(data:nil,width:columns*n,height:rows*n,bitsPerComponent:8,bytesPerRow:columns*n*4,space:rgbSpace,bitmapInfo:flags)!
    for (i,im) in images.enumerated() {c.draw(im,in:CGRect(x:i%columns*n,y:(rows-1-i/columns)*n,width:n,height:n))}
    try png(c.makeImage()!,file)
}
// `--model-look FILE.prop OUT.png [size=N] [views=4] [night] [poses]`: how a
// model looks from all sides, or through its motion.
func lookAtModels()throws {
    let args=Array(CommandLine.arguments[(CommandLine.arguments.firstIndex(of:"--model-look")!+1)...])
    func option(_ name:String)->Double? {args.first{$0.hasPrefix(name+"=")}.flatMap{Double($0.dropFirst(name.count+1))}}
    let files=args.filter{$0.hasSuffix(".prop")},out=args.first{$0.hasSuffix(".png")} ?? "build/model.png",size=Int(option("size") ?? 512),views=Int(option("views") ?? 4)
    var images=[CGImage]()
    for f in files {
        let m=try Model(ModelFile(Data(contentsOf:URL(fileURLWithPath:f)))),night=args.contains("night")
        print(m.head.name,m.head.corners,"points",m.head.indices/3,"faces",m.head.poses,"poses",m.head.materials.map(\.name).joined(separator:", "),"size",m.extent*2)
        for i in 0..<views {
            let u=Float(i)/Float(views)
            images.append(still(.bench(m,turn:args.contains("poses") ? 0.5:0.5+u*Float.pi*2,tilt:Float(option("tilt") ?? 0.28),pose:args.contains("poses") ? u:Float(option("pose") ?? 0),light:Float(option("light") ?? 1),shine:args.first{$0.hasPrefix("glow=")}.map{light(Int($0.dropFirst(5),radix:16) ?? 0,Float(option("bright") ?? 3))} ?? .zero,night:night,near:Float(option("near") ?? 1)),size)!)
        }
    }
    try contact(images,min(images.count,Int(option("columns") ?? Double(views))),out)
}

// `--model-finish FILE.prop…`: works out what every model needs once, so that
// the studio does not have to, and says how light its lighter versions are.
func finishModels()throws {
    for f in CommandLine.arguments.filter({$0.hasSuffix(".prop")}) {
        let url=URL(fileURLWithPath:f),start=Date(),file=try Model.finished(ModelFile(Data(contentsOf:url)))
        try file.data().write(to:url)
        print(file.head.name,"faces",([file.head.parts]+(file.head.steps ?? []).map(\.parts)).map{String($0.reduce(0){$0+$1.count}/3)}.joined(separator:" "),
              "off by",(file.head.steps ?? []).map{String(format:"%.4f",$0.error/file.head.extent.max()!)}.joined(separator:" "),String(format:"%.2f s",-start.timeIntervalSinceNow))
    }
}
