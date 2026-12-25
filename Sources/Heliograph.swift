import simd

// Heliograph: Mirrors that catch single beams.
extension Staging {
    static let heliograph=Staging(id:heliographID,name:"Heliograph",family:"Metal · Mirrors and beams",note:"Mirrors that catch single beams",
        pads:["Beam","Fan","Path","Wave","Rise","Sphere","Helix","Scatter","Turn","Pulse","Chase","Bloom","Off"],
        looks:["One","Two","Three"],lookHints:["","",""],
        dials:["Size","Glow","Speed","Spread"],hints:["","","","","Brightness"],
        color:0,tail:4,set:Diorama.heliograph,demo:Project.heliographDemo)
}
extension Diorama {
    static func heliograph(_ c:Cue)->Diorama? {
        var s=Diorama()
        s.floor=0
        return s
    }
}
extension Project {
    static func heliographDemo()->Project {staged(heliographID,120,8,[(0,0,1,1),(1,1,1,1)])}
}
