import AppKit
import Metal
import simd

// Chroma draws nothing of its own. Its notes color what other tracks draw: the
// ones that were chosen for it, or the whole stage.
let chromaID=24
// These change the pictures of others. They take no effects themselves, and
// join a project instead of taking the place of a track.
let overlays:Set<Int>=[riftID,masqueID,chromaID]
let chromaNames=["Color 1","Color 2","Color 3","Color 4","Color 5","Color 6","Color 7","Color 8","Color 9","Color 10","Color 11","Color 12","Off"]
let chromaDials=["Strength","Detail","Motion","Spread","Mix"]
let chromaHints=["How hard a note colors","How fine the color is","How fast the color moves","How far it reaches","Blend with the untouched picture"]
extension Track {
    var chromaPresets:[DevicePreset] {[]}
}
extension PluginView {
    // The rows under the knobs. Each is 22 high, 27 from the next.
    func chromaOptions(_ x:Double,_ y:Double,_ w:Double) {}
}
extension Project {
    static func chromaDemo()->Project {
        var p=Project.latticeDemo().forEditing()
        p.name="Chroma";p.tracks.append(.visual(chromaID))
        return p
    }
}
