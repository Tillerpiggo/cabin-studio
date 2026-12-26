import AppKit
import Metal

// What the stage and the small pictures of the keys share.
final class Duo {
    // Pictures that can wait are drawn here, so at most one of them is on its way
    // when the finished one wants the graphics processor.
    static let queue=DispatchQueue(label:"studio.cabin.solo",qos:.utility,autoreleaseFrequency:.workItem)
    // Tests keep their window behind the others, where nobody can see it.
    static let testing=CommandLine.arguments.contains("--screens") || CommandLine.arguments.contains("--latency")
    // Counts the changes of the scene.
    var serial=0
}
extension MTLTexture {
    var photo:CGImage? {Take.still(width){$0.copy(self,$1)}?.makeImage()}
}

extension Editor {
    // The finished picture, as large as the row of buttons above it allows.
    var stageSquare:R {
        let a=stage,head=24.0,foot=10.0,n=floor(min(a.width-24,a.height-head-foot))
        return R(x:floor(a.midX-n/2),y:floor(a.midY-(n+head+foot)/2+head),width:n,height:n)
    }
    func drawStage() {
        let rect=stageSquare
        box(stage,0x0c0d11)
        if printingFrame,let image=display.captureImage {picture(image,rect)}
        let y=rect.minY-13
        icon("arrow.up.left.and.arrow.down.right",rect.maxX-9,y,"Fullscreen performance  ·  ⌘F",dim,nil,20){self.togglePerformance()}
        icon("macwindow.on.rectangle",rect.maxX-32,y,"Resizable stage window  ·  ⇧⌘J",previewWindow?.isVisible==true ? white:dim,nil,20){self.togglePreview()}
        if p.tracks[selected].instrument==8 {drawSeismic()}
        zone(rect,"Double-click the stage for fullscreen  ·  ⌘F or Esc to return"){_,first in
            if first {self.drag=nil;if self.clicks==2 {self.togglePerformance()}}
        }
    }
}
