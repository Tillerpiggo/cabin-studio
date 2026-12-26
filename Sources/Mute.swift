import Foundation

// Mute takes an instrument off the stage while a note is held. Vanish, the
// first pad, does it between two frames. The rest fade, chop or eat the
// picture away. The Sound switch silences the instrument by the same amount.
//
// Every pad is an amount from 0, untouched, to 1, gone. The picture and the
// sound read the same amounts, so they always leave together.
let muteFX=9
let mutePads=["Vanish","Fade out","Fade in","Dip","Chop 1/4","Chop 1/8","Chop 1/16","Dissolve","Iris","Wipe","Shrink","Embers","Off"]
private func ease(_ x:Double)->Double {let u=clamp(x,0,1);return u*u*(3-2*u)}

extension Track {
    // A Mute that takes the sound along with the picture.
    var silences:Bool {fx==muteFX && setting("sound")>0}
}
extension FXUnit {
    // How far gone each pad has taken the instrument at beat t.
    func absence(_ hits:[FXHit],_ t:Double)->[Double] {
        let lane=dials.at(t),depth=clamp(lane.height*dials.value(t),0,1)
        // The Fade knob is in bars. The tail is how long coming back takes.
        let fade=max(0.02,lane.width*4),back=track.setting("release")
        var out=[Double](repeating:0,count:12)
        for h in hits where h.t<=t {
            let age=t-h.t,held=min(age,h.d)
            var a:Double
            switch h.j {
            case 0:a=1
            case 2:a=1-ease(held/fade)
            case 3:a=0.35+0.5*h.v
            case 4,5,6:
                // Silent first, so the strike itself is what cuts.
                let half=[0.5,0.25,0.125][h.j-4]
                a=Int(floor(held/half+1e-6))%2==0 ? 1:0
            default:a=ease(held/fade)
            }
            if age>=h.d-1e-9 {a*=back>0.01 ? 1-ease((age-h.d)/back):0}
            out[h.j]=max(out[h.j],a*depth)
        }
        return out
    }
    // How much of the sound is left.
    func loudness(_ hits:[FXHit],_ t:Double)->Double {
        let left=absence(hits,t).reduce(1){$0*(1-$1)}
        return 1-dials.at(t).volume*(1-left)
    }
}
extension Scene {
    // The lanes that sound and the mutes that silence them.
    private var silencers:[(row:Int,units:[FXUnit])] {
        cast.once("silencers") {
            guard project.tracks.contains(where:{$0.silences}) else{return []}
            return inserts.sorted{$0.key<$1.key}.compactMap{r,all in
                let units=all.filter{$0.track.silences}
                return units.isEmpty || !project.tracks[r].sounding ? nil:(r,units)
            }
        }
    }
    // The written mutes as a curve for the mixer, for playback and movies.
    func muteGates()->[Gate] {
        guard project.tracks.contains(where:{$0.silences}) else{return []}
        let still=FXInput(live:[],midi:[:],pads:[:],clock:nil,audition:false),end=project.length
        var out=[Gate]()
        for (r,units) in silencers {
            var times:Set<Double>=[0,end]
            // 1/32 beat inside anything that moves. An edge takes 4 ms at 120 BPM.
            func grid(_ a:Double,_ b:Double) {
                let lo=Int(ceil(max(0,a)*32)),hi=Int(floor(min(end,b)*32))
                if lo<=hi {for k in lo...hi {times.insert(Double(k)/32)}}
            }
            for u in units {
                let tr=u.track,tail=tr.setting("release"),bent=tr.curves != nil || !tr.envelope.isEmpty
                let always=Int(tr.setting("always"))
                if (1...12).contains(always) && ((5...7).contains(always) || bent) {grid(0,end)}
                for n in u.notes {
                    for lap in u.looping ? [0,-end]:[0] {
                        let a=n.t+lap,b=a+min(n.d,2*end)
                        for t in [a-0.008,a,b-1e-4,b+0.008] where t>0 && t<end {times.insert(t)}
                        if bent || (n.j != 0 && n.j != 3) {grid(a,b)}
                        if tail>0.01 {grid(b,b+tail)}
                    }
                }
            }
            // Walk forward with only the notes that still count, so a long song
            // costs one pass.
            var ahead=units.map{u in
                (u.looping ? [-end,0,end]:[0]).flatMap{lap in u.notes.map{n in var h=n;h.t+=lap;return h}}.sorted{$0.t>$1.t}
            }
            var live=units.map{$0.played(0,still,true)}
            let curve=times.sorted().map{t in
                var gain=1.0
                for (i,u) in units.enumerated() {
                    let tail=u.track.setting("release")
                    live[i].removeAll{$0.t+$0.d+tail<t-0.01}
                    while let h=ahead[i].last,h.t<=t {live[i].append(h);ahead[i].removeLast()}
                    gain*=u.loudness(live[i],t)
                }
                return Gate(t:t,gain:Float(gain),lane:Int32(r))
            }
            // Only corners matter.
            for (i,g) in curve.enumerated() where i==0 || i==curve.count-1 || curve[i-1].gain != g.gain || curve[i+1].gain != g.gain {out.append(g)}
        }
        return out
    }
    // Hands on the pads. While the song plays, the written part is already in
    // the mixer, so only what is held right now counts here.
    func liveGates(_ t:Double,_ input:FXInput,_ playing:Bool)->[Int:Double] {
        var out=[Int:Double]()
        for (r,units) in silencers {
            out[r]=units.reduce(1.0){$0*$1.loudness($1.played(t,input,!playing),t)}
        }
        return out
    }
}
extension Editor {
    // Sends the mixer what the player is muting, sixty times a second.
    func tickGates() {
        guard gated || scene.project.tracks.contains(where:{$0.silences}) else{return}
        let next=scene.liveGates(pos,FXInput(live:[],midi:liveParts(),pads:flashes(),clock:nil,audition: !playing),playing)
        for r in p.tracks.indices {liveGate(audio.mixer,Int32(r),Float(next[r] ?? 1))}
        gated=next.values.contains{$0<1}
    }
}
