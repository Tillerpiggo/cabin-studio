import AppKit

// `--basics-check [OUT.png]`: Place and Color, pad by pad, and what they promise.
func basicsChecks()throws {
    setvbuf(stdout,nil,_IOLBF,0)
    func check(_ ok:Bool,_ what:String)throws {if !ok {throw Problem("Basics: "+what)};print("ok  "+what)}
    func pixels(_ s:Scene,_ t:Double,_ midi:[UUID:[Pitch]]=[:],size:Int=240)->[UInt8] {Array(s.render(t,size:size,midi:midi).dataProvider!.data! as Data)}
    func far(_ a:[UInt8],_ b:[UInt8])->Double {Double(zip(a,b).reduce(0){$0+abs(Int($1.0)-Int($1.1))})/Double(a.count)}
    var images=[CGImage]()
    let out=CommandLine.arguments.last{$0.hasSuffix(".png")}
    // One instrument that holds still, so that every change is the effect's.
    var plain=Project.staged(exhibitID,120,8,[]){$0.show("lotus");$0.drive=0}.forEditing()
    plain.version=5
    let host=plain.tracks.firstIndex{$0.instrument==exhibitID}!
    func with(_ kind:Int,_ notes:[Pitch],_ change:(inout Track)->Void={_ in})->(Scene,UUID,FXUnit) {
        var p=plain
        let r=p.insertEffect(kind,on:host)
        p.tracks[r].midi?.notes=notes;change(&p.tracks[r])
        return (Scene(p),p.tracks[r].midi!.id,FXUnit(p,r))
    }
    let input=FXInput(live:[],midi:[:],pads:[:],clock:nil,audition:false),bare=pixels(Scene(plain),9)
    for (kind,name) in [(placeFX,"Place"),(colorFX,"Color")] {
        try check(pixels(with(kind,[]).0,9)==bare,name+" at rest changes nothing")
        var seen=[(String,[UInt8])]()
        for j in 0..<12 {
            let n=Pitch(pitch:60+j,start:8,duration:4,velocity:1),written=with(kind,[n]).0,quiet=with(kind,[])
            // A spin and a flip are seen on their way.
            let t=kind==placeFX && j==9 ? 8.5:8.75,a=pixels(written,t),b=pixels(quiet.0,t,[quiet.1:[n]])
            guard far(a,b)<0.02 else{throw Problem("\(name) \(fxKinds[kind].actions[j]) depends on how it is played")}
            guard far(a,pixels(Scene(plain),t))>0.8 else{throw Problem("\(name) \(fxKinds[kind].actions[j]) hardly shows")}
            if let twin=seen.first(where:{far($0.1,a)<0.4}) {throw Problem("\(name) \(fxKinds[kind].actions[j]) looks like \(twin.0)")}
            seen.append((fxKinds[kind].actions[j],a))
            if out != nil {images.append(written.render(t,size:320))}
            // After its note everything is as it was.
            guard far(pixels(written,15),pixels(Scene(plain),15))<0.02 else{throw Problem("\(name) \(fxKinds[kind].actions[j]) does not come back")}
        }
        print("ok  \(name) has twelve different answers, the same live as written, and comes back from each")
    }
    // The dials of Place work without a note, and say where the layer is.
    let corner=with(placeFX,[]){$0.height=1.5;$0.width=1.5;$0.drive=0.5}
    try check(corner.2.sounding(1,input) && !with(placeFX,[]).2.sounding(1,input),"Place works from its dials alone, and is off in the middle")
    let small=pixels(corner.0,9,size:240)
    func mass(_ a:[UInt8],_ x:Range<Int>,_ y:Range<Int>)->Int {y.reduce(0){sum,j in sum+x.reduce(0){$0+Int(a[(j*240+$1)*4+1])}}}
    try check(mass(small,120..<240,0..<120)>8*max(1,mass(small,0..<120,120..<240)),"Across and Up go to the right and to the top")
    // Over a border that repeats, a note scrolls whole pictures.
    for (edges,lap) in [(1,1.0),(2,2.0)] {
        let u=with(placeFX,[Pitch(pitch:61,start:0,duration:7,velocity:1)]){$0.set("edges",Double(edges))}.2
        let end=u.stand(15.9,input).x/2
        try check(abs(end/lap-(end/lap).rounded())<0.01 && end>=3.4,"\(placeEdges[edges]) scrolls \(Int(end.rounded())) pictures and stops where it began")
        var last=0.0,worst=0.0
        for k in 0...600 {let x=u.stand(Double(k)*0.025,input).x;worst=max(worst,abs(x-last));if x<last-1e-6 {throw Problem("Basics: a scroll went back")};last=x}
        try check(worst<0.06,"and never jumps")
    }
    // Automation moves it: Across from left to right over the song.
    var drawn=plain;let r=drawn.insertEffect(placeFX,on:host)
    drawn.tracks[r].envelope=[0:0,128:2];try drawn.validate()
    let u=FXUnit(drawn,r)
    try check(u.stand(0,input).x < -1.1 && abs(u.stand(16,input).x)<0.05 && u.stand(31.99,input).x>1.1,"a drawn curve carries it across the stage")
    // All sources of Color, and its rainbow in motion.
    for from in 0..<colorSources.count {
        let s=with(colorFX,[Pitch(pitch:71,start:8,duration:4,velocity:1)]){$0.set("from",Double(from));$0.gap=0.5}.0
        guard far(pixels(s,9),bare)>1,pixels(s,9)==pixels(s,9) else{throw Problem("Basics: Color from \(colorSources[from]) does nothing")}
        if out != nil {images.append(s.render(9,size:320))}
    }
    print("ok  Color works from light, rings, across and hue")
    if let out {
        // The palettes on pictures with more in them.
        for (demo,at) in [(Project.helixDemo(),17.2),(.solidsDemo(),9.4),(.gladeDemo(),20.0)] {
            for j in [0,1,4,9,10,11,2,3] {
                var p=demo.forEditing();p.version=5
                let host=p.tracks.firstIndex{$0.instrument>=helixID && $0.fx==nil}!,r=p.insertEffect(colorFX,on:host)
                p.tracks[r].midi?.notes=[Pitch(pitch:60+j,start:at-2,duration:4,velocity:1)]
                images.append(Scene(p).render(at,size:320))
            }
        }
        images.append(corner.0.render(9,size:320))
        images.append(with(placeFX,[Pitch(pitch:61,start:8,duration:4,velocity:1)]){$0.set("edges",1);$0.drive=0.7}.0.render(9,size:320))
        images.append(with(placeFX,[Pitch(pitch:62,start:8,duration:4,velocity:1)]){$0.set("edges",2);$0.drive=0.7;$0.gap=1.2}.0.render(9.3,size:320))
        images.append(Scene(plain).render(9,size:320))
        try contact(images,8,out)
    }
    print("basics checks passed")
}
