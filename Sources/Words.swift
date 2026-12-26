import AppKit
import simd

// Text shows words. They belong to a MIDI block, which holds a phrase, and each
// note in it takes the next word. The pitch chooses one of twelve styles, so the
// height of a note says how its word looks and moves.
//
// WordLines.swift gives the words to the notes, WordLooks.swift lays the letters
// out at one moment and WordType.swift draws them. Everything is a pure function
// of the notes and the beat.
let textID=25
let textNames=["Slam","Type","Tall","Slice","Neon","Rows","Ring","Wall","Window","Block","Title","Collage","Off"]
let textDials=["Size","Weight","Motion","Spacing"]
let textHints=["How large the words are","How heavy the letters are","How far and how fast words move. At 0 they stand still","Room between letters and lines","Brightness"]
// Where the words of a phrase go: one at a time, or all of them in places that
// are kept from the start, so nothing jumps when a word arrives.
enum WordLayout:Int,Codable,CaseIterable {
    case one,line,stack,scatter
    var title:String {["One word","Line","Stack","Scatter"][rawValue]}
}
// What somebody changed about a pad. The rest stays as the style came.
struct WordStyle:Codable,Equatable {
    var font:String?,color:Int?,size:Double?,layout:WordLayout?
    var plain:Bool {self==WordStyle()}
}
struct WordLook:Equatable {
    var face:String,ink:Int,edge:Int,other:Int,size=1.0,layout=WordLayout.one,caps=true,track=0.0
    // The tallest a capital gets in a line of text.
    var most=0.5
    // Letters on scraps of paper, which are all as wide as each other.
    var scraps=false
    // Whether the face and the colour are somebody's choice.
    var own=false,recolor=false
}
let wordLooks=[
    WordLook(face:"SF Compressed Black",ink:0xffffff,edge:0xff3347,other:0xffffff),
    WordLook(face:"AmericanTypewriter",ink:0xf5ecd8,edge:0xff7a2e,other:0xf5ecd8,layout:.line,caps:false,most:0.26),
    WordLook(face:"DINCondensed-Bold",ink:0xd8ff3e,edge:0xd8ff3e,other:0xffffff,track:0.03),
    WordLook(face:"SF Expanded Black",ink:0xffffff,edge:0xff2450,other:0x17c8ff,track:0.01),
    WordLook(face:"SF Rounded Heavy",ink:0xff5fd2,edge:0x3a5bff,other:0xffffff,size:0.74,track:0.06),
    WordLook(face:"AvenirNextCondensed-HeavyItalic",ink:0xff6b1a,edge:0xff6b1a,other:0xfff3e0,track:0.0),
    WordLook(face:"Futura-Bold",ink:0x3ff0c0,edge:0x3ff0c0,other:0xffffff,track:0.03),
    WordLook(face:"Futura-CondensedExtraBold",ink:0xf7efe2,edge:0xff3b2f,other:0xff3b2f,layout:.stack),
    WordLook(face:"GillSans-UltraBold",ink:0x3d45ff,edge:0xff5a3c,other:0xffc400,track:0.02),
    WordLook(face:"Superclarendon-Black",ink:0xffc928,edge:0xe2265f,other:0xffffff,track:0.05),
    WordLook(face:"Didot",ink:0xf4e6c8,edge:0xc9a86a,other:0xffffff,size:0.92,layout:.line,track:0.22,most:0.175),
    WordLook(face:"Impact",ink:0xe5322d,edge:0x16161a,other:0xf2e8d5,scraps:true)]

// The second colour of a style next to another first one: as far round the wheel
// as it was, or white where only the new one has a hue.
private func beside(_ new:Int,_ ink:Int,_ edge:Int)->Int {
    func parts(_ c:Int)->(h:Double,s:Double,b:Double) {
        let r=Double(c>>16&255)/255,g=Double(c>>8&255)/255,b=Double(c&255)/255,top=max(r,g,b),d=top-min(r,g,b)
        let h:Double=d==0 ? 0:top==r ? (g-b)/d:top==g ? 2+(b-r)/d:4+(r-g)/d
        return (h/6,top==0 ? 0:d/top,top)
    }
    let a=parts(new),b=parts(ink),c=parts(edge)
    if a.s<0.35 {return edge}
    if b.s<0.35 {return 0xffffff}
    let h=(a.h+c.h-b.h+2)*6
    func light(_ n:Double)->Int {
        let k=(n+h).truncatingRemainder(dividingBy:6)
        return Int(c.b*(1-c.s*max(0,min(k,4-k,1)))*255+0.5)
    }
    return light(5)<<16|light(3)<<8|light(1)
}
extension Track {
    func wordLook(_ pad:Int)->WordLook {
        var look=wordLooks[clamp(pad,0,11)]
        guard let s=styles?[pad] else{return look}
        if let v=s.font {look.face=v;look.own=true}
        if let v=s.color {
            look.edge=look.edge==look.ink ? v:beside(v,look.ink,look.edge)
            look.ink=v;look.recolor=true
        }
        if let v=s.size {look.size*=clamp(v,0.1,3)}
        if let v=s.layout {look.layout=v}
        return look
    }
    // Presets set the dials, and what differs from how the styles come.
    var textPresets:[DevicePreset] {
        func each(_ style:(Int)->WordStyle)->[Int:WordStyle] {Dictionary(uniqueKeysWithValues:(0..<12).map{($0,style($0))})}
        let serif=["Didot","BodoniSvtyTwoITCTT-Bold","SF Serif Black"],hand=["MarkerFelt-Wide","Chalkduster","BrushScriptMT","AmericanTypewriter"]
        let neon=[0xff5fd2,0x17e0ff,0xb06bff,0x5dff9b],riso=[0xff4c61,0xffc83d,0x3f8cff,0xf7efe2]
        return [("Default",[1,1,1,1,1],[:]),
                ("Poster",[1,1.15,0.7,0.9,1],each{_ in WordStyle(layout:.stack)}),
                ("Film titles",[0.8,1,0.6,1.35,0.95],each{WordStyle(font:serif[$0%3],color:0xf4e6c8)}),
                ("Sing along",[1,1.1,0.8,1,1],each{_ in WordStyle(layout:.line)}),
                ("After dark",[0.9,0.9,1.2,1.1,1],each{WordStyle(font:"SF Rounded Heavy",color:neon[$0%4])}),
                ("Zine",[1,1.2,1.3,0.9,1],each{WordStyle(font:$0==11 ? nil:hand[$0%4],color:riso[$0%4],layout:.scatter)})].map{
            var d=device;d.values=$0.1;d.styles=$0.2.isEmpty ? nil:$0.2
            return DevicePreset(name:$0.0,state:d)
        }
    }
}

extension Scene {
    // The words on stage at beat t, or nil when no Text lane is on.
    func wordPage(_ t:Double,_ midi:[UUID:[Pitch]],_ pads:[Int:[Pitch]])->WordPage? {
        // The track that is higher up in the list stands in front.
        let lanes=cast.once("words"){() -> [(Player,WordLines)] in
            let all=cast.playing(textID)
            guard all.count>1 else{return all.map{($0,WordLines.of($0,lap))}}
            let places=Dictionary(project.shown.enumerated().map{($1,$0)},uniquingKeysWith:{a,_ in a})
            return all.sorted{places[$0.row] ?? 0>places[$1.row] ?? 0}.map{($0,WordLines.of($0,lap))}
        }
        guard !lanes.isEmpty else{return nil}
        var page=WordPage()
        page.paper=(cast.playing(rosetteID)+cast.playing(loomID)).contains{($0.track.helixMode ?? 0)==0 && $0.track.volume>0}
        for (player,lines) in lanes {
            let lane=player.at(t),size=lane.height*player.value(t)
            guard lane.volume>0.001,size>0.01 else{continue}
            func show(_ w:WordLines.Showing,_ beat:Double) {
                let s=w.said,look=lane.wordLook(s.pad)
                var c=WordCue(text:look.caps ? s.text.uppercased():s.text,part:s.part,kind:s.pad,look:look,age:w.age,beat:beat)
                if look.caps && c.text.count != s.text.count {c.part=0..<c.text.count}
                c.seat=s.seat(look,lane.gap,size);c.gone=w.gone;c.span=s.until-s.start
                c.older=w.older;c.born=w.born;c.last=w.last
                c.velocity=s.note.velocity;c.seed=s.seed
                c.weight=lane.width;c.motion=lane.drive;c.gap=lane.gap;c.level=lane.volume;c.paper=page.paper
                var painter=WordPainter(c)
                painter.paint()
                page.marks+=painter.marks
            }
            let played=((lane.midi.flatMap{midi[$0.id]} ?? [])+(pads[player.row] ?? [])).sorted{$0.start<$1.start}
            // While stopped, hands on the pads replace what is written.
            if !(audition && !played.isEmpty) {
                for s in lines.near(t,lap) where !played.contains(where:{$0.id==s.said.note.id}) {show(s,t)}
            }
            for s in lines.live(played,t,placed,lane,audition) {show(s,audition ? s.age:t)}
        }
        return page
    }
}

private let wordColors:[(String,Int)]=[("White",0xffffff),("Cream",0xf4e6c8),("Yellow",0xffc928),("Orange",0xff6b1a),("Red",0xff3b2f),("Pink",0xff5fd2),
    ("Violet",0x9a6bff),("Blue",0x3d45ff),("Sky",0x17c8ff),("Mint",0x3ff0c0),("Lime",0xd8ff3e),("Black",0x101116)]
// The pad whose style a device window shows: the one picked there or played last.
var shownPads=[UUID:Int]()
extension PluginView {
    // The rows under the knobs. Each is 22 high, 27 from the next.
    func textOptions(_ x:Double,_ y:Double,_ w:Double) {
        let t=track,c=tones[t.color],pad=clamp(shownPads[id] ?? 0,0,11),look=t.wordLook(pad),own=t.styles?[pad] ?? WordStyle()
        func put(_ change:@escaping(inout WordStyle)->Void)->Action {
            {self.change{t in
                var s=t.styles?[pad] ?? WordStyle(),all=t.styles ?? [:]
                change(&s);all[pad]=s.plain ? nil:s
                t.styles=all.isEmpty ? nil:all
            }}
        }
        func menu(_ from:Double,_ to:Double,_ row:Double,_ label:String,_ help:String,_ on:Bool,_ items:[MenuItem]) {
            let r=R(x:x+58+(w-58)*from,y:y+row*27,width:(w-58)*(to-from)-4,height:22)
            chip(r,label+"  ⌄",help,on,c){self.desk.showMenu(items,nil,self,P(x:r.minX,y:r.maxY))}
        }
        text("Style",x,y+11,10.5,dim,.semibold);text("Look",x,y+38,10.5,dim,.semibold)
        menu(0,0.45,0,textNames[pad],"The style to change · Playing a pad picks its style",false,textNames.prefix(12).enumerated().map{j,n in
            MenuItem(n,t.styles?[j]==nil ? nil:"Changed",on:j==pad){shownPads[self.id]=j;self.needsDisplay=true}
        }+[.line,MenuItem("Reset "+textNames[pad],enabled:!own.plain,put{$0=WordStyle()}),MenuItem("Reset All Styles",enabled:t.styles != nil){self.change{$0.styles=nil}}])
        let face=pad==11 && own.font==nil ? "Cuttings":typefaces.first{$0.name==look.face}?.title ?? look.face
        let faces=typefaces.map{f in MenuItem(f.title,on:own.font==f.name,put{$0.font=f.name})}
        menu(0.45,1,0,face,"The typeface of this style",own.font != nil,[MenuItem("As It Comes",on:own.font==nil,put{$0.font=nil}),.line]+faces)
        let color=wordColors.first{$0.1==own.color}?.0 ?? "Color",size=own.size ?? 1
        let paints=wordColors.map{n in MenuItem(n.0,art:.color(n.1),on:own.color==n.1,put{$0.color=n.1})}
        menu(0,0.34,1,color,"The color of this style",own.color != nil,[MenuItem("As It Comes",on:own.color==nil,put{$0.color=nil}),.line]+paints)
        menu(0.34,0.6,1,"\(Int((size*100).rounded()))%","The size of this style",own.size != nil,[0.4,0.6,0.8,1,1.25,1.5].map{v in
            MenuItem("\(Int((v*100).rounded()))%",on:abs(size-v)<0.001,put{$0.size=v==1 ? nil:v})
        })
        menu(0.6,1,1,look.layout.title,"One word at a time, or the words of a block together",own.layout != nil,WordLayout.allCases.map{l in
            MenuItem(l.title,on:look.layout==l,put{$0.layout=l==wordLooks[pad].layout ? nil:l})
        })
    }
}
extension Project {
    // Sixteen bars, a line for every two. The second lane runs behind the letters
    // that Window cuts out of its sheet.
    static func textDemo()->Project {
        var p=Project()
        p.name="Word of Mouth";p.tempo=104;p.bars=16;p.version=2
        for r in 0..<3 {p.tracks[r].mute=true}
        typealias Line=(words:String,start:Double,length:Double,notes:[(pad:Int,at:Double,long:Double)])
        func lane(_ name:String,_ lines:[Line])->Track {
            var t=Track.visual(textID);t.name=name
            t.midi?.notes=lines.flatMap{l in l.notes.map{Pitch(pitch:60+$0.pad,start:l.start+$0.at,duration:$0.long,velocity:0.95)}}
            t.midi?.regions=lines.map{l in var c=MIDIRegion(start:l.start,cycle:l.length,length:l.length);c.words=l.words;return c}
            return t
        }
        p.tracks.append(lane("Words",[
            ("hey night let's make some noise",0,8,[(0,0,1),(0,1,1.5),(0,2.5,0.5),(0,3,0.5),(0,3.5,0.5),(3,4,4)]),
            ("every quiet word I ever kept",8,8,[(1,0,1),(1,1,1),(1,2,1),(1,3,0.5),(1,3.5,0.5),(1,4,4)]),
            ("stacks up higher than the rooftops now",16,8,[(7,0,1),(7,1,1),(7,2,1),(7,3,0.5),(7,3.5,0.5),(7,4,2),(7,6,2)]),
            ("round we go again",24,8,[(6,0,3),(0,3,0.5),(0,3.5,0.5),(5,4,4)]),
            ("glow and hum",32,8,[(4,0,3.5),(0,3.5,0.5),(4,4,4)]),
            ("cut paste re|peat bigger",40,8,[(11,0,1),(11,1,1),(11,2,0.5),(11,2.5,1.5),(9,4,4)]),
            ("taller wider louder",48,8,[(2,0,3),(8,3,3),(0,6,2)]),
            ("and then the lights come down",56,8,[(10,0,1),(10,1,1),(10,2,0.5),(10,2.5,1.5),(10,4,1),(10,5,3)])]))
        p.tracks.append(lane("Behind",[("wider",48,8,[(5,2.5,3.5)])]))
        p.tracks[4].styles=[5:WordStyle(color:0x17c8ff)];p.tracks[4].color=2
        p.makeStack([.lane(0),.lane(1),.lane(2)],name:"Drum kit")
        p.place(.lane(4),in:nil,at:0);p.place(.lane(3),in:nil,at:0)
        return p
    }
}
