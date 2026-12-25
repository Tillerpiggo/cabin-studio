import Foundation

extension Project {
    // Far larger than any demo: many tracks, a long song, dense notes, stacks,
    // automation and effects. Work that does not scale shows up here first.
    // The benchmark keeps to the first `kinds` instruments, so that its numbers
    // stay comparable when the program gets new ones.
    static func giant(tracks count:Int=48,bars:Int=160,notes:Int=1000,effects:Int=16,kinds:Int=instruments.count)->Project {
        var p=Project.beat().forEditing(),state=UInt64(7)
        func roll(_ n:Int)->Int {
            state=state &* 6364136223846793005 &+ 1442695040888963407
            return Int(state>>33)%n
        }
        p.name="Giant";p.tempo=128;p.bars=bars;p.version=5;p.looping=false
        let sections=max(1,bars/8),kinds=(0..<kinds).filter{$0 != riftID && $0 != masqueID}
        for k in 0..<count {
            let i=kinds[k%kinds.count],pads=i>=helixID
            // Each track plays in about half of the eight-bar sections.
            let on=(0..<sections).filter{($0+k)%2==0 || roll(5)==0},each=max(1,notes/max(1,on.count))
            var list=[Pitch]()
            for s in on {
                for j in 0..<each {
                    let start=Double(s*32)+Double(j)*32/Double(each)
                    let d=[0.25,0.5,0.5,1,2][roll(5)]
                    list.append(Pitch(pitch:pads ? 60+roll(12):40+roll(44),start:(start*4).rounded()/4,duration:min(d,Double(bars*4)-start),velocity:0.4+Double(roll(60))/100))
                }
            }
            var t=Track(name:instruments[i]+" \(k+1)",color:k%tones.count,instrument:i,volume:0.6,midi:Part(notes:list.sorted{$0.start<$1.start},sound:pads ? -1:nil))
            if k%3==0 {t.envelope=Dictionary(uniqueKeysWithValues:(0..<64).map{($0*bars*16/64,0.4+Double(roll(120))/100)})}
            if k%4==0 {t.curves=["Weight":Dictionary(uniqueKeysWithValues:(0..<64).map{($0*bars*16/64,0.5+Double(roll(100))/100)})]}
            p.tracks.append(t)
        }
        for k in 0..<min(effects,count) {
            let lane=p.insertEffect([echoFX,symmetryFX,reverbFX,clonesFX,lightFX,motionFX,distortFX,tunnelFX][k%8],on:3+k)
            p.tracks[lane].midi?.notes=(0..<bars/2).map{Pitch(pitch:60+roll(12),start:Double($0*8+k%4),duration:3,velocity:0.9)}
        }
        // Eight tracks to a stack, by the names they started with.
        let tops=p.tracks.indices.filter{$0>=3 && !p.tracks[$0].isFX}
        for (g,k) in stride(from:0,to:tops.count,by:8).enumerated() {
            p.makeStack(tops[k..<min(k+8,tops.count)].map{.lane($0)},name:"Stack \(g+1)")
        }
        p.markers=(0..<sections).map{Marker(beat:Double($0*32),name:"Part \($0+1)")}
        return p
    }
}
