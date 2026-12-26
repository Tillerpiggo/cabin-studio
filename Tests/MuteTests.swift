import Foundation

func muteChecks()throws {
    func check(_ ok:Bool,_ what:String)throws {if !ok {throw Problem("Mute: "+what)};print("ok  "+what);fflush(stdout)}
    func pixels(_ s:Scene,_ t:Double,_ n:Int=240,_ midi:[UUID:[Pitch]]=[:])->[UInt8] {Array(s.render(t,size:n,midi:midi).dataProvider!.data! as Data)}
    func note(_ k:Int,_ t:Double,_ d:Double,_ v:Double=0.3)->Pitch {Pitch(pitch:60+k,start:t,duration:d,velocity:v)}
    // Gone means gone: the stage is what it would be without the instrument.
    for host in [0,1,helixID,latticeID,rosetteID,loomID] {
        var p=(host==loomID ? Project.loomDemo():host==rosetteID ? .rosetteDemo():host==helixID ? .helixDemo():host==latticeID ? .latticeDemo():.beat(1)).forEditing()
        if host<helixID {p.tracks[0].instrument=host}
        let r=p.tracks.firstIndex{$0.instrument==host}!
        var q=p;q.version=5;let lane=q.insertEffect(muteFX,on:r);q.tracks[lane].midi?.notes=[note(0,1,1)]
        var gone=p;gone.tracks[r].mute=true
        let s=Scene(q),a=Scene(p),b=Scene(gone)
        // A muted track that was alone gives way to the empty night sky. An
        // effect must not light the stage up, so there it leaves black.
        let black=pixels(a,1).indices.map{UInt8($0%4==3 ? 255:0)}
        func without(_ t:Double)->[UInt8] {host<helixID ? pixels(b,t):black}
        let left=change(pixels(s,1.5),without(1.5)),first=change(pixels(s,1),without(1))
        try check(left<0.6 && first<0.6 && pixels(s,0.999)==pixels(a,0.999) && pixels(s,2)==pixels(a,2),
                  "\(instruments[host]) is gone from the first frame to the last, and back at once · \(left)")
    }
    var p=Project.helixDemo().forEditing();p.version=5
    let r=p.tracks.firstIndex{$0.instrument==helixID}!,lane=p.insertEffect(muteFX,on:r)
    func light(_ q:Project,_ t:Double)->Int {pixels(Scene(q),t,120).enumerated().reduce(0){$0+($1.offset%4==3 ? 0:Int($1.element))}}
    p.tracks[lane].midi?.notes=[note(1,1,4)]
    let open=[1.02,1.5,2,2.5,3.1].map{light(p,$0)}
    p.tracks[lane].mute=true
    let fade=zip(open,[1.02,1.5,2,2.5,3.1]).map{Double($0)/Double(light(p,$1))}
    p.tracks[lane].mute=false
    try check(zip(fade,fade.dropFirst()).allSatisfy{$0>$1} && fade.last==0,"Fade out falls to nothing over half a bar \(fade)")
    for k in [1,7,8,9,10,11] {p.tracks[lane].midi?.notes=[note(k,1,4)];if light(p,3.2) != 0 {throw Problem("Mute: \(mutePads[k]) leaves something behind")}}
    p.tracks[lane].midi?.notes=[note(2,1,4)];try check(light(p,1.01)<light(p,2.5) && light(p,3.1)>0,"Fade in comes back over the note")
    p.tracks[lane].midi?.notes=[note(5,1,2)];try check(light(p,1.1)==0 && light(p,1.35)>0 && light(p,1.6)==0,"Chop cuts on the strike and in time")

    // By hand, while the song is stopped. A key that is down is as long as it
    // is old, and lets go when it is lifted.
    p.tracks[lane].midi?.notes=[]
    var still=Scene(p);still.audition=true
    func press(_ age:Double,_ length:Double)->[UInt8] {pixels(still,1.5,120,[p.tracks[lane].midi!.id:[note(0,1.5-age,length)]])}
    let open2=pixels(still,1.5,120)
    try check([0.001,0.1,2].allSatisfy{press($0,$0).enumerated().allSatisfy{$0.offset%4==3 || $0.element==0}} && press(0.5,0.4)==open2,"a pad held by hand hides it until it is lifted")

    // Sound. Run the mixer by hand and measure every quarter beat.
    func hear(_ q:Project,_ beats:Double=8,_ live:((UnsafeMutableRawPointer,Double)->Void)?=nil)->(power:[Double],raw:[Float]) {
        let m=newMixer()!;defer{freeMixer(m)}
        Scene(q).configure(m);transport(m,0,true)
        let n=Int(60/q.tempo*48000/4)
        var out=[Double](),raw=[Float](),l=[Float](repeating:0,count:n),rr=l
        for i in 0..<Int(beats*4) {live?(m,Double(i)/4);audioBlock(m,&l,&rr,Int32(n));out.append(l.reduce(0){$0+Double($1*$1)});raw+=l}
        return (out,raw)
    }
    var song=Project(name:"Mute test").forEditing();song.version=5;song.tempo=120;song.bars=2
    song.tracks.append(Track(name:"Pad",color:0,instrument:2,volume:1,midi:Part(notes:[Pitch(pitch:57,start:0,duration:8,velocity:0.9)],sound:2)))
    let pad=3,cut=song.insertEffect(muteFX,on:pad)
    let clean=hear(song)
    song.tracks[cut].midi?.notes=[note(0,2,2)]
    try check(hear(song).raw==clean.raw,"without the switch the sound is untouched, sample for sample")
    song.tracks[cut].set("sound",1)
    let silent=hear(song)
    try check(silent.power[8..<16].allSatisfy{$0<1e-3*clean.power[10]} && silent.power[7]>0.8*clean.power[7] && silent.power[17]>0.8*clean.power[17],"Vanish silences the note it covers and nothing else")
    try check(silent.raw.prefix(47000)==clean.raw.prefix(47000),"the sound before it is untouched")
    song.tracks[cut].midi?.notes=[note(1,2,4)]
    let slope=hear(song).power
    try check(slope[9]>slope[12] && slope[12]>slope[15] && slope[17]<1e-3*clean.power[17],"Fade out takes the sound with it")
    song.tracks[cut].midi?.notes=[note(0,7,2)]
    try check(hear(song,12).power[33]<1e-3*clean.power[1],"a mute that rings over the loop point holds at the start")
    song.tracks[cut].midi?.notes=[]
    let hand=hear(song){m,b in liveGate(m,Int32(pad),b>=2 && b<4 ? 0:1)}
    try check(hand.power[9]<1e-3*clean.power[9] && hand.power[20]>0.5*clean.power[20],"a pad held by hand mutes the sound too")
    // Switched off in the middle of a note, the sound swells back in 2 ms.
    song.tracks[cut].midi?.notes=[note(0,0,8)]
    var freed=song;freed.tracks[cut].mute=true
    let back=hear(song){m,b in if b==2 {Scene(freed).configure(m)}}.raw,step=48000
    let bare=hear(freed).raw
    try check(abs(back[step])<0.02*max(0.001,abs(bare[step]))+1e-4 && back[(step+200)..<(step+2000)].elementsEqual(bare[(step+200)..<(step+2000)],by:{abs($0-$1)<2e-3}),"switching Mute off mid-note does not click")
    song.tracks[cut].midi?.notes=[]
    let id=song.tracks[cut].midi!.id
    let held=Scene(song).liveGates(2,FXInput(live:[],midi:[id:[note(0,1.9,0.1)]],pads:[:],clock:nil,audition:true),false)
    try check(held==[pad:0],"the editor sends what is held")
    // Drums, and a long song.
    var kit=Project.beat(1).forEditing();kit.version=5
    let kick=kit.insertEffect(muteFX,on:0);kit.tracks[kick].set("sound",1);kit.tracks[kick].midi?.notes=[note(0,0,4)]
    var other=Project.beat(1).forEditing();other.tracks[0].mute=true
    let a=hear(kit,4).power.reduce(0,+),b=hear(other,4).power.reduce(0,+)
    try check(abs(a-b)<1e-3*b,"a muted drum leaves the rest of the kit")
    var long=song;long.bars=512
    long.tracks[cut].midi?.notes=(0..<2000).map{note(5,Double($0),0.9)}
    let begin=ProcessInfo.processInfo.systemUptime,curve=Scene(long).muteGates(),points=curve.count
    print("    \(points) points for 2000 chops in \(Int((ProcessInfo.processInfo.systemUptime-begin)*1000)) ms")
    // Through the encoder and back.
    song.tracks[cut].midi?.notes=[note(0,2,2)]
    let film=URL(fileURLWithPath:"build/Muted.mp4")
    try Movie().write(Scene(song),nil,to:film,size:240,fps:30){_ in}
    let sound=try Clip(film)
    func loud(_ a:Double,_ b:Double)->Float {sound.samples[Int(a*sound.rate)*2..<Int(b*sound.rate)*2].reduce(0){max($0,abs($1))}}
    try check(loud(1.05,1.95)<0.01*loud(0.8,0.95) && loud(2.05,2.2)>0.4*loud(0.8,0.95),"an exported movie is silent there too")
    // The quick walk must agree with asking for each beat on its own.
    let idle=FXInput(live:[],midi:[:],pads:[:],clock:nil,audition:false)
    for (tail,gate) in [(0.0,0),(1.5,0),(0.5,1),(0.5,2)] {
        song.tracks[cut].set("release",tail);song.tracks[cut].set("gate",Double(gate))
        song.tracks[cut].midi?.notes=[note(0,0.5,0.5),note(1,1,3),note(5,2,1.5),note(3,3.9,0.2),note(7,6.5,2)]
        let u=FXUnit(song,cut)
        try check(Scene(song).muteGates().allSatisfy{$0.gain==Float(u.loudness(u.hits($0.t,idle),$0.t))},"the curve matches every beat with tail \(tail) and gate \(gate)")
    }
}
