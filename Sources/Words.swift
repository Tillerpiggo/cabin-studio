import AppKit
import Metal
import simd

// Text shows words. They belong to a MIDI block, which holds a phrase, and each
// note in it takes the next word. The pitch chooses one of twelve styles.
let textID=25
let textNames=["Style 1","Style 2","Style 3","Style 4","Style 5","Style 6","Style 7","Style 8","Style 9","Style 10","Style 11","Style 12","Off"]
let textDials=["Size","Weight","Motion","Spacing"]
let textHints=["How large the words are","How heavy the letters are","How fast words move","Room between letters and lines","Brightness"]
// How the words of one pad look.
struct WordStyle:Codable,Equatable {
    var font:String?,color:Int?,size:Double?
}
extension Track {
    var textPresets:[DevicePreset] {[]}
}
extension PluginView {
    // The rows under the knobs. Each is 22 high, 27 from the next.
    func textOptions(_ x:Double,_ y:Double,_ w:Double) {}
}
extension Editor {
    // What a note says in the piano roll, or nil for the name of its pad.
    func word(_ r:Int,_ note:Pitch)->String? {nil}
    // Opens the words of a block for typing. True when this track has any.
    func editWords(_ r:Int,_ c:MIDIRegion)->Bool {false}
}
extension Project {
    static func textDemo()->Project {
        var p=Project.beat(0).forEditing()
        p.name="Text";p.tracks.append(.visual(textID))
        return p
    }
}
