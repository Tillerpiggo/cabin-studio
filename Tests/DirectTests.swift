import AppKit

// `--direct-check`: copies, removals, music moved in time and the playback
// rate, without a window.
func directChecks()throws {
    func check(_ ok:Bool,_ what:String)throws {if !ok {throw Problem("Direct: "+what)};print("ok  "+what)}
    let coder=JSONEncoder();coder.outputFormatting = .sortedKeys
    func bytes(_ p:Project)throws->Data {try coder.encode(p)}
    // Every id in a project: parts, notes and stacks.
    func ids(_ p:Project)->[UUID] {p.groups.map(\.id)+p.tracks.flatMap{t in [t.midi!.id]+t.midi!.notes.map(\.id)}}
    func sound(_ p:Project,_ what:String)throws {
        try p.validate()
        let all=ids(p),parts=Set(p.tracks.compactMap{$0.midi?.id})
        try check(Set(all).count==all.count && p.tracks.allSatisfy{$0.host==nil || parts.contains($0.host!)},what+": every id is new and every effect has its host")
    }
    var song=Project.stackedDemo().forEditing();song.version=5
    let rhythm=song.groups.first{$0.name=="Rhythm"}!.id,light=song.groups.first{$0.name=="Light"}!.id
    let echo=song.insertEffect(echoFX,on:3),mute=song.insertEffect(muteFX,on:3)
    song.tracks[echo].midi?.notes=[Pitch(pitch:60,start:4,duration:2,velocity:0.8)]
    song.tracks[echo].set("always",3);song.tracks[mute].setPoint("Weight",8,1.5)
    try song.validate()

    // MARK: files
    let old=try bytes(song)
    try check(!String(decoding:old,as:UTF8.self).contains("\"gone\"") && (try bytes(JSONDecoder().decode(Project.self,from:old)))==old,"a project without deleted drums saves the same bytes")
    let folder=URL(fileURLWithPath:CommandLine.arguments.firstIndex(of:"--files").flatMap{CommandLine.arguments.indices.contains($0+1) ? CommandLine.arguments[$0+1]:nil} ?? "/dev/null")
    for file in ((try? FileManager.default.contentsOfDirectory(at:folder,includingPropertiesForKeys:nil)) ?? []).filter({$0.pathExtension=="cabin"}) {
        let data=try Data(contentsOf:file),q=try JSONDecoder().decode(Project.self,from:data)
        try q.validate()
        let a=try JSONSerialization.data(withJSONObject:JSONSerialization.jsonObject(with:data),options:.sortedKeys)
        let b=try JSONSerialization.data(withJSONObject:JSONSerialization.jsonObject(with:bytes(q)),options:.sortedKeys)
        try check(a==b,"\(file.lastPathComponent) reads and saves without a change")
    }

    // MARK: copies
    var q=song
    let made=q.duplicate([.lane(3)])
    guard case .lane(let copy)=made[0] else{throw Problem("Direct: a track becomes a track")}
    try sound(q,"a copied track")
    let from=song.tracks[3],to=q.tracks[copy]
    let zero=UUID()
    func music(_ t:Track)->[Pitch] {t.midi!.notes.map{var n=$0;n.id=zero;return n}}
    try check(music(from)==music(to) && to.instrument==from.instrument && to.envelope==from.envelope && to.name != from.name,"the copy plays the same notes under a new name")
    try check(q.rack(copy).map{q.tracks[$0].fx}==[echoFX,muteFX] && q.tracks[q.rack(copy)[0]].setting("always")==3 && q.tracks[q.rack(copy)[1]].curves==song.tracks[mute].curves,"its effects come along in order, with their settings and curves")
    try check(q.rack(3)==[echo,mute] && q.children(light)==[.lane(3),.lane(copy),.lane(4)],"it stands right under the original, which keeps its own effects")
    q=song
    let two=q.duplicate([.lane(3),.lane(4)])
    try check(q.children(light)==[.lane(3),.lane(4)]+two,"copies of several tracks stay together after the last")
    q=song
    let drum=q.duplicate([.lane(0)])
    guard case .lane(let boom)=drum[0] else{throw Problem("Direct: a drum becomes a track")}
    try sound(q,"a copied drum")
    try check(q.tracks[boom].midi?.drum==nil && !q.tracks[boom].sounding && q.tracks[boom].midi!.notes.count==song.tracks[0].midi!.notes.count,"a copied drum is a silent track with the same hits")
    q=song
    let rack=q.duplicate([.lane(echo)])
    try sound(q,"a copied effect")
    try check(q.rack(3).map(Node.lane)==[.lane(echo)]+rack+[.lane(mute)],"a copied effect sits after its original")
    q=song
    q.makeStack([.stack(rhythm),.stack(light)],name:"All")
    let outer=q.groups.first{$0.name=="All"}!.id,before=q
    let twin=q.duplicate([.stack(outer)])
    try sound(q,"a copied stack of stacks")
    guard case .stack(let id)=twin[0] else{throw Problem("Direct: a stack becomes a stack")}
    try check(q.tracks.count==2*before.tracks.count && q.groups.count==2*before.groups.count && q.members(id).count==before.members(outer).count && q.group(id)?.name=="All 2" && q.children(nil)==[.stack(outer),.stack(id)],"with every track, effect and inner stack")

    // MARK: moves
    q=song
    q.place([.lane(4),.lane(0)],in:rhythm,before:.lane(1))
    try check(q.children(rhythm)==[.lane(4),.lane(0),.lane(1),.lane(2)] && q.children(light)==[.lane(3)],"rows move together, from two places")
    q=song
    q.place([.stack(rhythm)],in:rhythm,before:nil)
    try check(q==song,"a stack cannot go into itself")
    q.place([.stack(rhythm)],in:light,before:nil)
    try check(q.children(light)==[.lane(3),.lane(4),.stack(rhythm)] && q.children(nil)==[.stack(light)],"a stack can go into another")
    q=song
    q.rack([mute],on:4,before:nil)
    try check(q.rack(3)==[echo] && q.rack(4)==[mute],"an effect moves to another track");try q.validate()

    // MARK: removal
    q=song
    q.remove([.lane(3)])
    try q.validate()
    try check(q.tracks.count==song.tracks.count-3 && !q.tracks.contains{$0.isFX} && q.children(light)==[.lane(3)],"a track leaves with its effects")
    q.remove([.stack(light)])
    try check(q.tracks.count==3 && q.group(light)==nil && q.groups.count==1,"a stack leaves with its tracks")
    q=song
    q.remove([.stack(rhythm)])
    try q.validate()
    try check(q.tracks.count==song.tracks.count && q.shown.first==3 && q.children(nil)==[.stack(light)] && q.drumsMissing && (0..<3).allSatisfy{!q.enabled($0) && q.tracks[$0].midi!.notes.isEmpty},"deleted drum lanes are empty and out of the list")
    try check(Scene(q).notes.isEmpty && Scene(q).events.count==3 && Scene(q).events.allSatisfy(\.isEmpty),"and out of the sound")
    var hush=song;for r in 0..<3 {hush.tracks[r].mute=true}
    func frame(_ p:Project,_ t:Double)->Data {Scene(p).render(t,size:240).dataProvider!.data! as Data}
    try check(frame(q,5)==frame(hush,5) && frame(q,17.3)==frame(hush,17.3),"and out of the picture")
    // The flag alone is enough, whatever a file still has on such a lane.
    var loud=song,quiet=song;loud.tracks[0].gone=true;quiet.tracks[0].mute=true
    try check(loud.heard()==quiet.heard() && !loud.heard()[0] && loud.tracks.indices.allSatisfy{loud.enabled($0)==loud.heard()[$0]},"a deleted lane is not heard, even with hits on it")
    try check(frame(loud,5)==frame(quiet,5) && frame(loud,5) != frame(song,5),"nor seen")
    let back=try JSONDecoder().decode(Project.self,from:bytes(q))
    try check(back==q,"they stay away in a saved file")
    q.addDrums()
    try q.validate()
    try check(!q.drumsMissing && q.children(nil)==[.lane(0),.lane(1),.lane(2),.stack(light)] && q.tracks[0].name=="Kick" && q.tracks[0].kitVoice==0,"the drum tracks come back empty, on top")
    q=Project.beat().forEditing()
    q.remove([.lane(0),.lane(1),.lane(2)])
    try check(q.shown==[3] && q.tracks[3].midi!.notes.isEmpty,"the last track to go leaves an empty one");try q.validate()
    var bad=song;bad.tracks[4].gone=true
    try check((try? bad.validate())==nil,"only the drums can be hidden")

    // MARK: time
    func lane(_ notes:[(Int,Double,Double)],bars:Int=2,loop:Bool=true)->Project {
        var p=Project(name:"Warp",bars:bars,looping:loop).forEditing();p.version=5
        p.tracks.append(Track(name:"Keys",color:1,instrument:2,midi:Part(notes:notes.map{Pitch(pitch:$0.0,start:$0.1,duration:$0.2,velocity:0.8)})))
        return p
    }
    func heard(_ p:Project,_ r:Int=3)->[String] {p.tracks[r].midi!.notes.sorted{($0.start,$0.pitch)<($1.start,$1.pitch)}.map{String(format:"%d@%.2f+%.2f",$0.pitch,$0.start,$0.duration)}}
    let riff=lane([(60,0,0.5),(62,1,0.25),(64,3.5,0.5),(65,6,1)])
    func warped(_ p:Project,_ kind:Warp.Kind)->[String] {var q=p;q.warp(3,kind);try? q.validate();return heard(q)}
    try check(warped(riff,.later(1))==["60@1.00+0.50","62@2.00+0.25","64@4.50+0.50","65@7.00+1.00"],"a beat later")
    try check(warped(riff,.later(4))==["65@2.00+1.00","60@4.00+0.50","62@5.00+0.25","64@7.50+0.50"],"a bar later comes round in a loop")
    var line=riff;line.looping=false
    try check(warped(line,.later(4))==["60@4.00+0.50","62@5.00+0.25","64@7.50+0.50"],"and falls off the end of a song that does not loop")
    try check(warped(riff,.half)==["60@0.00+1.00","62@2.00+0.50","64@7.00+1.00"],"half time")
    try check(warped(riff,.double)==["60@0.00+0.25","62@0.50+0.12","64@1.75+0.25","65@3.00+0.50","60@4.00+0.25","62@4.50+0.12","64@5.75+0.25","65@7.00+0.50"],"double time plays twice")
    try check(warped(riff,.reversed)==["65@1.00+1.00","64@4.00+0.50","62@6.75+0.25","60@7.50+0.50"],"backwards")
    var steps=lane((0..<16).map{(36,Double($0)/4,0.1)},bars:1);steps.tracks[3].midi?.notes.removeLast(12)
    try check(warped(steps,.reversed)==["36@3.00+0.10","36@3.25+0.10","36@3.50+0.10","36@3.75+0.10"],"short hits stay on the grid when they turn round")
    // A curve must read the same as the original at the beat it was taken from.
    var curved=riff;curved.tracks[3].envelope=[0:0.2,8:1.8,20:0.4,30:1]
    curved.tracks[3].curves=["Weight":[4:0.5,28:1.5]]
    for kind in [Warp.Kind.later(1),.later(5),.half,.double,.reversed] {
        var q=curved;q.warp(3,kind);try q.validate()
        let w=Warp(kind:kind,a:0,b:8,length:8,wraps:true)
        let off=q.tracks[3].envelope.keys.map{abs(q.tracks[3].value(Double($0)/4)-curved.tracks[3].value(w.source(Double($0)/4)))}.max()!
        let mid=stride(from:0.6,to:7.4,by:0.37).filter{t in !w.seams.contains{abs($0-t)<0.3}}.map{abs(q.tracks[3].value($0)-curved.tracks[3].value(w.source($0)))}.max()!
        try check(off<1e-9 && mid<0.12,"the curve follows \(kind)")
    }
    let many=Dictionary(uniqueKeysWithValues:(0..<4000).map{($0*2,Double($0%7)/4)}),ramp=Ramp(many)
    var plain=Track(name:"A",color:0);plain.envelope=many
    try check([0,0.3,17.77,900.125,1999.5,2047].allSatisfy{abs(ramp.at($0)-plain.value($0))<1e-12},"the quick curve reads like the slow one")

    // MARK: pitch and pads
    var t=riff.tracks[3]
    try check(t.canShift(12) && !t.canShift(64),"octaves need room")
    t.mapPitch{$0+12};try check(t.midi!.notes.map(\.pitch)==[72,74,76,77],"octave up")
    t.mirrorPitch();try check(t.midi!.notes.map(\.pitch)==[77,75,73,72],"mirrored")
    var pad=Track.visual(helixID);pad.midi?.notes=[60,65,71].map{Pitch(pitch:$0,start:0,duration:1,velocity:1)}
    pad.movePads{$0+1};try check(pad.midi!.notes.map(\.pitch)==[61,66,60],"the next pads stay in their octave")
    var kit=Track.visual(rosetteID);kit.midi?.notes=[36,56].map{Pitch(pitch:$0,start:0,duration:1,velocity:1)}
    kit.movePads{11-$0};try check(kit.midi!.notes.map(\.pitch)==[56,36],"drum pads mirror on the drum keys")

    // MARK: copies for the eye
    q=song
    guard case .lane(let ghost)=q.duplicate([.lane(3)])[0] else{throw Problem("Direct: a track becomes a track")}
    let still=frame(q,5)
    q.dress(ghost,clonesFX,1);try q.validate()
    let clones=q.rack(ghost).last!
    try check(q.tracks[clones].fx==clonesFX && q.tracks[clones].rig == .worlds && q.tracks[ghost].midi?.sound == -1 && frame(q,5) != still,"a copy with an effect shows it at once and makes no sound")
    let rift=q.tracks.count
    q.tracks.append(.visual(riftID));q.dress(rift,echoFX,0)
    try check(q.rack(rift).isEmpty,"Rift takes none")

    // MARK: stretch
    q=riff
    try check(q.stretch([3],slower:true) && q.bars==4 && heard(q)==["60@0.00+1.00","62@2.00+0.50","64@7.00+1.00","65@12.00+2.00"],"half speed makes the song longer")
    try check(q.stretch([3],slower:false) && heard(q)==heard(riff),"double speed takes it back")
    q=riff
    q.tracks[3].midi?.regions=[MIDIRegion(start:0,cycle:4,length:8)];q.tracks[3].midi?.notes.removeLast()
    try check(q.stretch([3],slower:true) && q.tracks[3].midi!.regions==[MIDIRegion(start:0,cycle:8,length:16)] && q.bars==4,"loops stay loops");try q.validate()
    q=riff
    let pair=Set(q.tracks[3].midi!.notes[1...2].map(\.id))
    try check(q.stretch(notes:pair,on:3,slower:true) && heard(q)==["60@0.00+0.50","62@1.00+0.50","64@6.00+1.00","65@6.00+1.00"],"chosen notes stretch from the first")
    q=lane([(60,0,1),(62,2,1)],bars:4);q.tracks[3].midi?.regions=[MIDIRegion(start:0,cycle:4,length:16)]
    try check(q.stretch(notes:Set(q.tracks[3].midi!.notes.map(\.id)),on:3,slower:true) && q.tracks[3].midi!.regions==[MIDIRegion(start:0,cycle:16,length:16)],"a loop is written out when its notes would land in the repeats");try q.validate()
    try check(heard(q)==["60@0.00+2.00","60@4.00+1.00","62@4.00+2.00","62@6.00+1.00","60@8.00+1.00","62@10.00+1.00","60@12.00+1.00","62@14.00+1.00"],"  and the repeats play on")
    var rush=riff;rush.score=true;rush.bars=159
    try check(!rush.stretch(notes:pair,on:3,slower:true) || rush.length>600,"a score keeps its length")
    q=lane([(60,0,1),(62,4,1),(64,12,1)],bars:4)
    let rows=q.tracks.map{$0.midi!.phrases(q.length)}
    try check(rows[3].map(\.start)==[0,12],"two regions")
    var r2=q
    let moved=r2.stretch(regions:[RegionKey(3,rows[3][0])],rows,slower:true)
    try check(moved==nil && r2==q,"a region never grows over another")
    r2=q
    let both=r2.stretch(regions:Set(rows[3].map{RegionKey(3,$0)}),rows,slower:true)
    try check(both?.map(\.clip.start).sorted()==[0,24] && r2.bars==8 && heard(r2)==["60@0.00+2.00","62@8.00+2.00","64@24.00+2.00"],"regions stretch together");try r2.validate()

    // MARK: sections
    q=lane([(60,0,1),(62,5,1),(64,9,1)],bars:4)
    q.tracks[3].envelope=[0:0.5,16:1.5,32:0.5]
    let flat=q
    try check(q.copySection(4,8,to:12) && heard(q)==["60@0.00+1.00","62@5.00+1.00","64@9.00+1.00","62@13.00+1.00"],"a section plays again");try q.validate()
    try check([0.0,0.5,1.5,2.75,3.75].allSatisfy{abs(q.tracks[3].value(12+$0)-flat.tracks[3].value(4+$0))<1e-9 && abs(q.tracks[3].value(7+$0)-flat.tracks[3].value(7+$0))<1e-9},"with its curve, and the rest of the curve stays")
    try check(q.copySection(4,8,to:8) && heard(q).filter{$0.hasPrefix("64")}.isEmpty,"what was there gives way")
    q=flat;try check(q.copySection(12,16,to:16) && q.bars==5,"the song grows for it")
    q=lane([(60,0,1)],bars:4);q.tracks[3].midi?.regions=[MIDIRegion(start:0,cycle:4,length:16)]
    try check(q.copySection(0,2,to:6),"copying over a loop");try q.validate()
    try check(heard(q)==["60@0.00+1.00","60@4.00+1.00","60@6.00+1.00","60@8.00+1.00","60@12.00+1.00"],"writes the loop out first")

    // MARK: preview speed
    // Hits, notes of every sound and an audio file, all on beats that fall on a
    // sample, so that a slower mix can be compared sample by sample.
    var tune=Project(name:"Speed",tempo:120,bars:4).forEditing();tune.version=5;tune.backing=0.5
    for r in 0..<3 {
        for i in 0..<8 {
            let hit=Pitch(pitch:drumRoots[r]+i%3-1,start:Double(i)+Double(r)/4,duration:i%2==0 ? 0.25:0.1,velocity:0.7)
            tune.tracks[r].midi?.notes.append(hit)
        }
    }
    for sound in 0..<4 {
        let notes=(0..<4).map{i in Pitch(pitch:52+i*5+sound,start:Double(i*2),duration:1.5,velocity:0.5)}
        var part=Part(notes:notes);part.sound=sound
        tune.tracks.append(Track(name:"\(sound)",color:0,instrument:2,midi:part))
    }
    var tone=[Float]()
    for i in 0..<240000 {let v=Float(0.3*sin(tau*440*Double(i)/48000));tone+=[v,v]}
    typealias Mix=UnsafeMutableRawPointer
    func mix(_ p:Project,_ rate:Double?,_ frames:Int,_ set:(Mix)->Void={_ in},visit:(Int,Mix)->Void={_,_ in})->[Float] {
        let m=newMixer()!;defer{freeMixer(m)}
        Scene(p).configure(m);soundtrack(m,tone,240000,48000)
        if let rate {mixSpeed(m,rate)}
        transport(m,0,true);set(m)
        var out=[Float](),l=[Float](repeating:0,count:480),r=l
        while out.count<frames {audioBlock(m,&l,&r,480);out+=l;visit(out.count,m)}
        return out
    }
    let full=mix(tune,nil,96000)
    try check(full.map(abs).max()!>0.3 && full==mix(tune,1,96000),"normal speed changes nothing")
    for k in [2,4] {
        let slow=mix(tune,1/Double(k),96000*k)
        var off:Float=0;for i in 0..<96000 {off=max(off,abs(slow[i*k]-full[i]))}
        try check(off<0.002,"at 1/\(k) speed every \(k==2 ? "second":"fourth") sample is the song as it was, off by \(off)")
    }
    var bare=tune;for r in bare.tracks.indices {bare.tracks[r].mute=true}
    func pitch(_ x:[Float])->Int {
        var n=0;for i in 1..<x.count where x[i-1]<=0 && x[i]>0 {n+=1}
        return n*48000/x.count
    }
    let heights=speeds.map{pitch(mix(bare,$0,96000))}
    try check(zip(heights,[440,220,110]).allSatisfy{abs($0-$1)<=1},"the audio file drops an octave for each half: \(heights) Hz")
    let turn=mix(bare,1,96000,visit:{n,m in if let s=[24000:0.5,48000:0.25,72000:1][n] {mixSpeed(m,s)}})
    var leap:Float=0,most:Float=0
    for i in 1..<turn.count {leap=max(leap,abs(turn[i]-turn[i-1]));most=max(most,abs(turn[i]))}
    try check(most>0.1 && leap<most*0.06,"changing speed while it plays does not click")
    var beats=[Double]()
    for s in speeds {_=mix(tune,s,48000,visit:{n,m in if n==48000 {beats.append(positionOf(m))}})}
    try check(zip(beats,[2,1,0.5]).allSatisfy{abs($0-$1)<0.001},"a second is 2 beats, then 1, then a half")
    var hush2=bare;hush2.backing=0
    func ticks(_ x:[Float])->[Int] {
        var out=[Int](),quiet=9999
        for (i,v) in x.enumerated() {if abs(v)>0.02 {if quiet>4800 {out.append(i)};quiet=0}else{quiet+=1}}
        return out
    }
    let clicks=speeds.map{s in mix(hush2,s,96000,{setClick($0,true)})},counts=clicks.map{ticks($0).count}
    try check(counts==[4,2,1] && clicks[0][0..<4000]==clicks[1][0..<4000],"the metronome slows with it and keeps its pitch: \(counts)")
    var waited=[Double]()
    _=mix(tune,0.5,144000,{leadIn($0,2)},visit:{n,m in if n==95520 || n==144000 {waited.append(positionOf(m))}})
    try check(waited[0]==0 && abs(waited[1]-1)<0.02,"the countdown takes twice as long")
    func tap(_ m:Mix) {transport(m,0,false);keyBass(m,1,440,0.5,1,1)}
    let idle=mix(hush2,nil,24000,tap),slowIdle=mix(hush2,0.25,24000,tap)
    try check(idle==slowIdle && idle.map(abs).max()!>0.05,"a key sounds as always while the song is stopped")
    print("Copies, removals, warps, sections and playback speed passed")
}

// `--copy-sheets`: every pad of the presets that a copy can come with, on three
// kinds of track, to choose the pad each copy holds down.
func copySheets()throws {
    func sheet(_ images:[CGImage],_ columns:Int,_ file:String)throws {
        let n=images[0].width,rows=(images.count+columns-1)/columns
        let c=CGContext(data:nil,width:columns*n,height:rows*n,bitsPerComponent:8,bytesPerRow:columns*n*4,space:rgbSpace,bitmapInfo:flags)!
        for (i,im) in images.enumerated() {c.draw(im,in:CGRect(x:i%columns*n,y:(rows-1-i/columns)*n,width:n,height:n))}
        try png(c.makeImage()!,file)
    }
    var glow=Project.stackedDemo().forEditing();for r in [0,1,2,4] {glow.tracks[r].mute=true}
    var helix=Project.helixDemo().forEditing();let h=helix.tracks.firstIndex{$0.instrument==helixID}!;for r in helix.tracks.indices where r != h {helix.tracks[r].mute=true}
    var solids=Project.solidsDemo().forEditing();let s=solids.tracks.firstIndex{$0.instrument==solidsID}!;for r in solids.tracks.indices where r != s {solids.tracks[r].mute=true}
    for (name,p,r) in [("orrery",glow,3),("helix",helix,h),("solids",solids,s)] {
        for kind in [clonesFX,motionFX,echoFX] {
            var list=[CGImage]()
            for preset in fxKinds[kind].presets.indices {for pad in 0..<12 {
                var q=p
                guard case .lane(let copy)=q.duplicate([.lane(r)])[0] else{continue}
                q.dress(copy,kind,preset,pad)
                list.append(autoreleasepool{Scene(q).render(5.3,size:170)})
            }}
            try sheet(list,12,"build/copy-\(fxKinds[kind].name)-\(name).png")
        }
    }
}
