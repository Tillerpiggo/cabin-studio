import AppKit
import simd

// Exhibit: any 3D model, one of the studio's or one from Blender, on a small
// set of its own. It stands there in calm light, and notes act on it.
extension Staging {
    static let exhibit=Staging(id:exhibitID,name:"Exhibit",family:"Metal · Your 3D models",note:"Any model, also from Blender",
        pads:["Pulse","Spin","Twist","Melt","Shatter","Ring","Crowd","Trail","Wire","Gold","Glass","Glow","Off"],
        looks:["Studio","Night","Neon"],
        lookHints:["Soft light from two sides","Moonlight and a wet floor","Two tubes of colored light in the dark"],
        dials:["Size","Force","Turning","Spread"],
        hints:["How large the model is","How hard notes act on it","How fast it turns on its own · At 0 it stands still","Room between copies and pieces","Brightness"],
        color:0,front:true,tail:3,
        presets:[],still:1.2,set:Diorama.exhibit,demo:Project.exhibitDemo)
}
extension Diorama {
    static func exhibit(_ c:Cue)->Diorama? {
        var s=Diorama()
        s.floor=0
        return s
    }
}
extension Project {
    static func exhibitDemo()->Project {staged(exhibitID,100,4,[(0,0,1,1),(1,2,1,1)])}
}
extension PluginView {
    func modelRow(_ x:Double,_ y:Double,_ w:Double) {}
}
