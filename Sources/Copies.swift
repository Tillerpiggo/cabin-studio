import Foundation

// The ways to duplicate a track, as one row for its menus.
extension Editor {
    func duplicateMenu(_ r:Int)->MenuItem {
        MenuItem(p.tracks[r].isFX ? "Duplicate Effect":"Duplicate Track",shortcut:"⌘D"){self.duplicateTrack(r)}
    }
}
