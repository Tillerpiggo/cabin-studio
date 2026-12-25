import simd

// Contraption: Balls that land on the beat.
extension Staging {
    static let contraption=Staging(id:contraptionID,name:"Contraption",family:"Metal · Brass machine",note:"Balls that land on the beat",
        pads:["Kick drum","Snare","Hat","Tom","Bar 1","Bar 2","Bar 3","Bell","Gong","String","Whistle","Gears","Off"],
        looks:["One","Two","Three"],lookHints:["","",""],
        dials:["Size","Glow","Speed","Spread"],hints:["","","","","Brightness"],
        color:0,tail:4,set:Diorama.contraption,demo:Project.contraptionDemo)
}
extension Diorama {
    static func contraption(_ c:Cue)->Diorama? {
        var s=Diorama()
        s.floor=0
        return s
    }
}
extension Project {
    static func contraptionDemo()->Project {staged(contraptionID,120,8,[(0,0,1,1),(1,1,1,1)])}
}
