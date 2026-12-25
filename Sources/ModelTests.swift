import AppKit
import Metal
import simd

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
