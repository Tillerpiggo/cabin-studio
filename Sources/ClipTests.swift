import AppKit

// `--clip-sheets [instrument or effect names]`: every pad of each instrument, one
// row a key, one column a moment, large and at the size of a key.
func clipSheets()throws {
    let args=CommandLine.arguments,at=args.firstIndex(of:"--clip-sheets")!,only=args[(at+1)...].filter{!$0.hasPrefix("-")}
    var looks=[(String,KeyLook,[Int])]()
    for i in instruments.indices {
        var p=Project.beat().forEditing();p.tracks.append(.visual(i))
        let tr=p.tracks[3],keys=tr.visualFX ? (0..<12).map{tr.padKey($0)}:i==8 ? Array(stride(from:24,to:48,by:2)):Array(stride(from:48,to:84,by:3))
        looks.append((instruments[i],p.keyLook(3),keys))
    }
    for k in fxKinds.indices {
        for host in [helixID,2,rosetteID] {
            var p=Project.beat().forEditing();p.tracks.append(.visual(host));p.version=5
            let r=p.insertEffect(k,on:3)
            looks.append((fxKinds[k].name+" on "+instruments[host],p.keyLook(r),(0..<12).map{p.tracks[r].padKey($0)}))
        }
    }
    for (name,look,keys) in looks where only.isEmpty || only.contains(where:{name.lowercased().hasPrefix($0.lowercased())}) {
        let n=96,columns=14,begin=ProcessInfo.processInfo.systemUptime
        let c=CGContext(data:nil,width:columns*n+columns*52,height:keys.count*n,bitsPerComponent:8,bytesPerRow:0,space:rgbSpace,bitmapInfo:flags)!
        c.setFillColor(rgb(0x30343c));c.fill(R(x:0,y:0,width:c.width,height:c.height))
        c.interpolationQuality = .high
        for (y,key) in keys.enumerated() {
            guard let action=look.lane.action(key) else{continue}
            let s=KeyScene(look,action)
            for x in 0..<columns {
                let im=s.picture((Double(x)+0.5)*s.beats/Double(columns),n),top=(keys.count-1-y)*n
                c.draw(im,in:R(x:x*n,y:top,width:n-2,height:n-2))
                c.draw(im,in:R(x:columns*n+x*52+4,y:top+n/2-24,width:48,height:48))
            }
        }
        let file="build/clips-"+name.replacingOccurrences(of:" ",with:"-")+".png"
        try png(c.makeImage()!,file)
        print(name,String(format:"%.1f ms a frame",(ProcessInfo.processInfo.systemUptime-begin)*1000/Double(columns*keys.count)))
    }
}
