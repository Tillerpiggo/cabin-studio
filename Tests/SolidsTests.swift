import AppKit

private func strip(_ images:[CGImage],_ columns:Int,_ file:String)throws {
    let n=images[0].width,rows=(images.count+columns-1)/columns,c=CGContext(data:nil,width:columns*n,height:rows*n,bitsPerComponent:8,bytesPerRow:columns*n*4,space:rgbSpace,bitmapInfo:flags)!
    for (i,im) in images.enumerated() {c.draw(im,in:CGRect(x:i%columns*n,y:(rows-1-i/columns)*n,width:n,height:n))}
    try png(c.makeImage()!,file)
}
private func held(_ id:Int,_ keys:[Int],_ color:Int=4,_ look:Int=0,start:Double=1,long:Double=8,_ change:(inout Track)->Void={_ in})->Scene {
    var p=(id==solidsID ? Project.solidsDemo():Project.popDemo()).forEditing()
    let r=p.tracks.firstIndex{$0.instrument==id}!
    p.tracks[r].midi?.regions=nil
    p.tracks[r].midi?.notes=keys.map{Pitch(pitch:60+$0,start:start,duration:long,velocity:1)}
    p.tracks[r].color=color;p.tracks[r].helixMode=look==0 ? nil:look;change(&p.tracks[r])
    return Scene(p)
}
// Every shape in every look, how it moves, and how chords share the stage.
func solidsSheets()throws {
    let args=CommandLine.arguments,at=args.firstIndex(of:"--solids-sheets")!+1,only=at<args.count ? args[at]:nil
    for (id,name) in [(solidsID,"solids"),(popID,"pop")] where only==nil || only==name {
        var images=[CGImage]()
        for look in 0..<3 {for j in 0..<12 {images.append(held(id,[j],[4,0,5][look],look).render(3.4,size:480))}}
        try strip(images,6,"build/\(name)-looks.png")
        images=[]
        for j in 0..<12 {let s=held(id,[j],long:2);for t in [0.06,0.2,0.5,1.25,2.0,2.3,2.8] {images.append(s.render(1+t,size:200))}}
        try strip(images,14,"build/\(name)-motion.png")
        images=[]
        for (keys,change) in [([0,3],{_ in}),([2,5,8],{_ in}),([1,4,9,11],{_ in}),(Array(0..<12),{_ in}),([2,3],{$0.gap=2}),([10],{$0.width=1.8}),([0],{$0.height=2}),([5],{$0.width=0.5})] as [([Int],(inout Track)->Void)] {
            images.append(held(id,keys,0,0,change).render(3.4,size:480))
        }
        try strip(images,4,"build/\(name)-chords.png")
        let demo=Scene(id==solidsID ? Project.solidsDemo():.popDemo())
        try strip((0..<32).map{demo.render(Double($0)+0.6,size:240)},8,"build/\(name)-demo.png")
    }
    if only==nil || only=="stills" {
        for (k,j) in [1,7,10,3].enumerated() {try png(held(solidsID,[j],[4,0,3,1][k],[0,0,1,2][k]).render(3.7,size:1080),"build/solids-still\(k).png")}
        try png(Scene(.hyperspace()).render(20.6,size:1080),"build/hyperspace-still.png")
    }
    if only==nil || only=="hyperspace" {
        let demo=Scene(.hyperspace())
        try strip((0..<64).map{demo.render(Double($0)+0.6,size:240)},8,"build/hyperspace-demo.png")
    }
}
