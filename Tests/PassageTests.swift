import AppKit
import Metal

func checkPassage() throws {
    setvbuf(stdout,nil,_IOLBF,0)
    guard TunnelEngine.shared != nil else{throw Problem("Passage shader not ready")}
    let args=CommandLine.arguments,parts=["logic","looks","smooth","stills","speed"],chosen=parts.filter{args.contains("--"+$0)}
    func on(_ part:String)->Bool {chosen.isEmpty || chosen.contains(part)}
    func need(_ ok:Bool,_ what:String)throws {if !ok {throw Problem("Passage: "+what)}}
    let demo=Project.passageDemo().forEditing()
    try demo.validate()
    let scene=Scene(demo),lane=demo.tracks[3].midi!.id
    func pixels(_ s:Scene,_ t:Double,_ midi:[UUID:[Pitch]]=[:],size:Int=240)->[UInt8] {Array(s.render(t,size:size,midi:midi).dataProvider!.data! as Data)}
    func apart(_ a:SIMD4<Double>,_ b:SIMD4<Double>)->Double {let d=a-b;return (d*d).sum().squareRoot()}
    func with(_ notes:[(Int,Double)],_ body:(inout Project)->Void={_ in})->Scene {
        var q=demo;q.tracks[3].midi?.notes=notes.map{Pitch(pitch:60+$0.0,start:$0.1,duration:0.5,velocity:1)}
        body(&q);return Scene(q)
    }
    if on("logic") {
        try need(scene.visualOnly && scene.notes.isEmpty && scene.synthNotes([]).isEmpty,"must stay silent")
        for i in 0..<12 {try need(demo.tracks[3].effect(60+i)==i,"pad \(i) is on the wrong key")}
        let first=pixels(scene,21.3);_=pixels(scene,2)
        try need(first==pixels(scene,21.3),"a frame must not depend on the one before")

        // Landing: done on the note, underway before it, at rest until then.
        let two=[(0,0.0),(3,8.0)]
        let lands=with(two){$0.looping=false},starts=with(two){$0.looping=false;$0.tracks[3].set("start",1)}
        func shape(_ s:Scene,_ t:Double)->SIMD4<Double> {s.passageLook(t,[:],[:])![0]}
        try need(shape(lands,5.9)==only(0) && shape(lands,8)==only(3),"must land on the note")
        try need(abs(shape(lands,7)[3]-0.5)<1e-9,"must be halfway one beat before a two-beat landing")
        try need(shape(starts,8)==only(0) && abs(shape(starts,9)[3]-0.5)<1e-9 && shape(starts,10)==only(3),"must start on the note")
        try need(shape(lands,40)==only(3),"a choice must stay")
        // An interrupted morph leaves from where it was, in both modes.
        for start in [0.0,1] {
            let busy=with([(0,0.0),(1,4.0),(2,4.5),(3,5.25),(0,5.5),(2,9.0),(1,9.1)]){$0.tracks[3].set("start",start);$0.tracks[3].set("morph",4)}
            var worst=0.0,before=busy.passageLook(0,[:],[:])![0]
            for i in 1...12800 {let now=busy.passageLook(Double(i)/200,[:],[:])![0];worst=max(worst,apart(before,now));before=now;try need(abs(now.sum()-1)<1e-9 && now.min() > -1e-9,"a blend must stay a blend")}
            print(start==0 ? "Landing":"Starting","largest step in 1/200 beat",worst);try need(worst<0.13,"a morph jumped")
        }
        let chord=with([(0,0.0),(3,0.0)]);try need(apart(shape(chord,4),SIMD4(0.5,0,0,0.5))<1e-9,"two shapes together must share")

        // Pads: answer in a frame, stay when let go, and hand over to notes.
        func touch(_ j:Int,_ age:Double,idle:Bool,freed:Double?=nil)->Touch {Touch(lane:lane,id:UUID(),pitch:60+j,velocity:1,age:age,idle:idle,freed:freed)}
        var live=with([(0,0.0),(1,16.0)]);live.audition=true
        let rest=pixels(live,4),frame=demo.tempo/3600
        for j in 0..<12 {
            live.touches=[touch(j,frame,idle:true)];let d=change(rest,pixels(live,4))
            live.touches=[touch(j,50,idle:true)];let look=live.passageLook(4,[:],[:])!
            print(String(format:"%-10@ first frame %.2f",passageNames[j] as NSString,d))
            try need(d>0.05,"\(passageNames[j]) must show at once");try need(look[j/4]==only(j%4),"\(passageNames[j]) must stay")
        }
        live.audition=false;live.touches=[touch(3,3,idle:false)]
        try need(shape(live,8)==only(3) && shape(live,13)==only(3),"a live choice must hold")
        live.touches=[touch(3,11,idle:false)];try need(shape(live,16)==only(1),"the next written note must take over")
        live.touches=[touch(3,11,idle:true,freed:1)];try need(shape(live,8)==only(0),"play must hand back to the notes")

        for bars in [1,3,16] {
            for speed in [0.0,0.3,1,1.37] {
                var q=demo;q.bars=bars;q.tracks[3].drive=speed
                q.tracks[3].midi?.notes.removeAll{$0.start>=Double(bars*4)}
                if bars==16 {q.tracks[3].curves=["Bounce":[8:0.4,40:1.8,200:1]]}
                let s=Scene(q),jump=change(pixels(s,q.length-0.0005),pixels(s,0.0005))
                // A note on beat one lights the tunnel at once, so compare without waves.
                func picture(_ t:Double)->[UInt8] {
                    var v=s.passageView(t,[:],[:])!;v.pulses=[]
                    let c=Take.still(240){TunnelEngine.shared!.encode($0,v,nil,$1)}!;return Array(UnsafeRawBufferPointer(start:c.data!,count:240*c.bytesPerRow))
                }
                // The seam may move the picture no more than the same step does just after it.
                let seam=change(picture(q.length-0.0005),picture(0.0005)),step=change(picture(0.0005),picture(0.0015))
                print("Loop of \(bars) bars at speed \(speed): seam",seam,"ordinary step",step,"with the hit",jump);try need(seam<step*1.5+0.15,"the loop does not meet")
            }
        }
        let serial=try JSONEncoder().encode(demo)
        try serial.write(to:URL(fileURLWithPath:"build/Passage.cabin"))
        try need(try JSONDecoder().decode(Project.self,from:serial)==demo,"must save and load")
        var kit=Project.beat();for r in 0..<3 {kit.tracks[r].instrument=passageID}
        let drums=Scene(kit.forEditing());try need(change(pixels(drums,0.2),pixels(drums,1.2))>1,"drum lanes must play it")
    }
    if on("looks") {
        // All 64 mixes: lit, not washed out, and each unlike the others.
        var small=[[UInt8]]()
        let sheet=CGContext(data:nil,width:8*240,height:8*240,bitsPerComponent:8,bytesPerRow:0,space:rgbSpace,bitmapInfo:flags)!
        for i in 0..<64 {
            let s=with([(i/16,0.0),(4+(i/4)%4,0.0),(8+i%4,0.0)]),image=s.render(5.3,size:240),px=Array(image.dataProvider!.data! as Data)
            let light=stride(from:0,to:px.count,by:4).map{(Double(px[$0])+Double(px[$0+1])+Double(px[$0+2]))/765}
            let mean=light.reduce(0,+)/Double(light.count),spread=(light.reduce(0){$0+($1-mean)*($1-mean)}/Double(light.count)).squareRoot()
            let name=[passageNames[i/16],passageNames[4+(i/4)%4],passageNames[8+i%4]].joined(separator:" ")
            try need(mean>0.05 && mean<0.8 && spread>0.05,"\(name) is too flat: mean \(mean), spread \(spread)")
            small.append(px)
            sheet.draw(image,in:CGRect(x:i%8*240,y:(7-i/8)*240,width:240,height:240))
        }
        try png(sheet.makeImage()!,"build/PassageLooks.png")
        var closest=1e9,pair=(0,0)
        for i in 0..<64 {for j in i+1..<64 {let d=change(small[i],small[j]);if d<closest {closest=d;pair=(i,j)}}}
        print("64 looks. The closest two differ by",closest,"levels:",pair);try need(closest>4,"two looks are the same")
    }
    if on("smooth") {
        var before=pixels(scene,0,size:120),last=0.0,worst=0.0,at=0.0
        let hits=demo.tracks[3].midi!.notes.map(\.start)
        for i in 1...1920 {
            let t=Double(i)/30,now=pixels(scene,t,size:120),d=change(before,now)
            if !hits.contains(where:{t-$0>=0 && t-$0<0.12}) && last>0 && d/(last+1)>worst {worst=d/(last+1);at=t}
            last=d;before=now
        }
        print("Largest sudden step away from a hit",worst,"at beat",at)
        guard worst<2.2 else{throw Problem("Passage jumps at beat \(at)")}
    }
    if on("stills") {
        for (j,t) in [0.4,3.1,7.2,11,13.6,17,19.3,23,26.4,30.6,33,38,41.4,45,49,51.4,55,59,62.5].enumerated() {try png(scene.render(t,size:1080),"build/Passage\(j).png")}
        for color in tones.indices {var q=demo;q.tracks[3].color=color;try png(Scene(q).render(11,size:480),"build/PassageTone\(color).png")}
        var mixed=Project.beat();mixed.tracks.append(Track(name:"Passage",color:4,instrument:passageID,volume:1,midi:demo.tracks[3].midi))
        try png(Scene(mixed).render(1.2,size:720),"build/PassageMixed.png")
    }
    if on("speed") {
        for n in [480,720,960,1080] {
            _=scene.render(1,size:n)
            measure("Passage \(n)",192){i in _=scene.render(Double(i)/192*64,size:n)}
        }
    }
    if args.contains("--movie") {try Movie().write(scene,nil,to:URL(fileURLWithPath:"build/Passage.mp4")){_ in}}
    print("Passage checks passed")
}
