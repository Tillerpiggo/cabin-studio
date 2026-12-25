import AppKit

// The levels of a Clones chain follow the rule for everything on screen: a
// click picks one, Delete takes it out, a drag moves it outwards or inwards,
// Option copies it and Command-D repeats it.
struct LevelDrag {let lane:UUID,chain:Int,base:[CloneLevel],from:Int,at:P,step:Double;var moved=false}
private let chainFull="A chain holds \(cloneLevels) levels · Hold more pads to nest further"

extension Editor {
    private func levels(_ id:UUID,_ chain:Int)->[CloneLevel] {
        lane(id).map{p.tracks[$0].fx==clonesFX ? p.tracks[$0].clonePads.chain(chain):[]} ?? []
    }
    func hasLevel(_ id:UUID,_ chain:Int,_ k:Int)->Bool {levels(id,chain).indices.contains(k)}
    func pressLevel(_ id:UUID,_ chain:Int,_ k:Int,_ pt:P,_ step:Double) {
        choose(.level(id,chain,k))
        direct.level=LevelDrag(lane:id,chain:chain,base:levels(id,chain),from:k,at:pt,step:step)
    }
    func dragLevel(_ pt:P) {
        guard let d=direct.level,let r=lane(d.lane),d.moved || hypot(pt.x-d.at.x,pt.y-d.at.y)>=4 else{return}
        direct.level?.moved=true
        var next=d.base,k=clamp(d.from+Int(((pt.x-d.at.x)/d.step).rounded()),0,d.base.count-1)
        if option && d.base.count>=cloneLevels {k=d.from;message(chainFull)}
        else{
            // A copy goes next to the level it is held over, also over its own.
            if option {if k>=d.from {k+=1}}else{next.remove(at:d.from)}
            next.insert(d.base[d.from],at:k)
            message((option ? "Copy ":"")+d.base[d.from].title+" · Level \(k+1) of \(next.count)")
        }
        guard levels(d.lane,d.chain) != next else{return}
        stepOnce();p.tracks[r].setChain(d.chain,next)
        picked = .level(d.lane,d.chain,k);sync()
    }
    // Changes the chain around one level and says which level is in hand then.
    private func editChain(_ id:UUID,_ chain:Int,_ k:Int,_ next:Int?,_ action:(inout [CloneLevel])->Void) {
        guard let r=lane(id),hasLevel(id,chain,k) else{return}
        var list=levels(id,chain)
        action(&list)
        edit{$0.tracks[r].setChain(chain,list)}
        choose(next.map{.level(id,chain,$0)} ?? .none)
    }
    func deleteLevel(_ id:UUID,_ chain:Int,_ k:Int) {
        guard hasLevel(id,chain,k) else{return}
        let title=levels(id,chain)[k].title
        editChain(id,chain,k,nil){$0.remove(at:k)}
        message("Deleted the level \(title) · ⌘Z to undo")
    }
    func repeatLevel(_ id:UUID,_ chain:Int,_ k:Int) {
        guard hasLevel(id,chain,k) else{return}
        guard levels(id,chain).count<cloneLevels else{message(chainFull);return}
        let title=levels(id,chain)[k].title
        editChain(id,chain,k,k+1){$0.insert($0[k],at:k)}
        message("Duplicated the level \(title) · ⌘Z to undo")
    }
    func shiftLevel(_ id:UUID,_ chain:Int,_ k:Int,_ by:Int) {
        guard hasLevel(id,chain,k+by) else{return}
        editChain(id,chain,k,k+by){$0.swapAt(k,k+by)}
    }
    func nestLevel(_ id:UUID,_ chain:Int) {
        guard let r=lane(id) else{return}
        let list=levels(id,chain)
        guard list.count<cloneLevels else{message(chainFull);return}
        edit{$0.tracks[r].setChain(chain,list+[CloneLevel(4,[6])])}
        choose(.level(id,chain,list.count))
    }
}

extension PluginView {
    // The level in hand is lit. A white frame says that Delete means it.
    func levelChip(_ r:R,_ l:CloneLevel,_ k:Int,_ step:Double,_ tint:Int) {
        let c=chain,help=(k==0 ? "The outermost level":"Inside every copy of the level before it")+" · Click to edit it · Drag to move it, ⌥ drag to copy · Delete removes it"
        chip(r,(k==0 ? "":"› ")+l.title,help,k==level,tint,step<90 ? 10:11){}
        if desk.picked == .level(id,c,k) {outline(r,white,5,0.9,1.5)}
        zone(r,help,resizeAt:nil){pt,first in
            if first {self.desk.pressLevel(self.id,c,k,pt,step)}else{self.desk.dragLevel(pt)}
        }
        menuZones.append((r,{self.levelMenu(c,k,$0)}))
    }
    private func levelMenu(_ c:Int,_ k:Int,_ event:NSEvent) {
        let e=desk,id=id
        e.choose(.level(id,c,k));needsDisplay=true
        e.showMenu([MenuItem("Move Outwards",art:.symbol("arrow.left"),enabled:k>0){e.shiftLevel(id,c,k,-1)},
                    MenuItem("Move Inwards",art:.symbol("arrow.right"),enabled:e.hasLevel(id,c,k+1)){e.shiftLevel(id,c,k,1)},.line,
                    MenuItem("Duplicate Level",art:.symbol("plus.square.on.square"),shortcut:"⌘D"){e.repeatLevel(id,c,k)},
                    MenuItem("Delete Level",art:.symbol("trash"),shortcut:"⌫"){e.deleteLevel(id,c,k)}],event,self)
    }
    // A press anywhere in the rig is about the level in hand, so Delete never
    // takes the whole effect away while a level is lit.
    func holdLevel() {
        if case .level(id,chain,_)=desk.picked {return}
        level=clamp(level,0,max(0,track.clonePads.chain(chain).count-1))
        desk.choose(desk.hasLevel(id,chain,level) ? .level(id,chain,level):.none)
        needsDisplay=true
    }
}
