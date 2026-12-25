import simd

// Carapace: A chrome beetle on a road of light.
extension Staging {
    static let carapace=Staging(id:carapaceID,name:"Carapace",family:"Metal · Night road",note:"A chrome beetle on a road of light",
        pads:["Thump","Bar","Left","Right","Jump","Hoop","Spikes","Pillars","Tentacles","Flare","Shift","Boss","Off"],
        looks:["One","Two","Three"],lookHints:["","",""],
        dials:["Size","Glow","Speed","Spread"],hints:["","","","","Brightness"],
        color:0,tail:4,set:Diorama.carapace,demo:Project.carapaceDemo)
}
extension Diorama {
    static func carapace(_ c:Cue)->Diorama? {
        var s=Diorama()
        s.floor=0
        return s
    }
}
extension Project {
    static func carapaceDemo()->Project {staged(carapaceID,120,8,[(0,0,1,1),(1,1,1,1)])}
}
