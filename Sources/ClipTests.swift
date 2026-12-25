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
        let columns=KeySheet.count/2,aspect=KeyFrame(look,look.lane.action(keys[0])!).aspect,sizes=[72,48,33]
        let wide=sizes.reduce(0){$0+columns*(Int(Double($1)*aspect)+3)+16}
        let c=CGContext(data:nil,width:wide,height:keys.count*75,bitsPerComponent:8,bytesPerRow:0,space:rgbSpace,bitmapInfo:flags)!
        c.setFillColor(rgb(0x30343c));c.fill(R(x:0,y:0,width:c.width,height:c.height))
        c.interpolationQuality = .high
        var cost=0.0,worst=0.0
        for (y,key) in keys.enumerated() {
            guard let action=look.lane.action(key) else{continue}
            let begin=ProcessInfo.processInfo.systemUptime
            guard let painter=KeyPainter(KeyScene(look,action)),painter.paint(KeySheet.count),let sheet=painter.sheet.image else{throw Problem("No clip for \(name)")}
            let took=(ProcessInfo.processInfo.systemUptime-begin)*1000;cost+=took;worst=max(worst,took)
            for x in 0..<columns {
                let im=sheet.cropping(to:painter.sheet.place(x*2).insetBy(dx:2,dy:2))!
                var left=0
                for n in sizes {
                    let across=Int(Double(n)*aspect)
                    c.draw(im,in:R(x:left+x*(across+3),y:(keys.count-1-y)*75+(72-n)/2,width:across,height:n));left+=columns*(across+3)+16
                }
            }
        }
        try png(c.makeImage()!,"build/clips-"+name.replacingOccurrences(of:" ",with:"-")+".png")
        print(name,String(format:"%.1f ms a clip, worst %.1f",cost/Double(keys.count),worst));fflush(stdout)
    }
}
