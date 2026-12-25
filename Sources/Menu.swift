import AppKit

// One row of a menu. A row with children opens a submenu. A row that has
// neither children nor an action is a heading, and MenuItem.line is a divider.
struct MenuItem {
    enum Art {case symbol(String),instrument(Int),effect(Int),color(Int)}
    var title:String,detail:String?,art:Art?,shortcut:String?
    var on=false,enabled=true
    var children=[MenuItem]()
    var action:Action?
    static let line=MenuItem("")
    init(_ title:String,_ detail:String?=nil,art:Art?=nil,shortcut:String?=nil,on:Bool=false,enabled:Bool=true,children:[MenuItem]=[],_ action:Action?=nil) {
        self.title=title;self.detail=detail;self.art=art;self.shortcut=shortcut
        self.on=on;self.enabled=enabled;self.children=children;self.action=action
    }
}
extension Editor {
    // Opens at the event, or at a point of `view`. Without a view that is the editor.
    func showMenu(_ items:[MenuItem],_ event:NSEvent?=nil,_ view:NSView?=nil,_ at:P = .zero) {
        stackActions=[]
        func build(_ items:[MenuItem])->NSMenu {
            let menu=NSMenu();menu.autoenablesItems=false
            for row in items {
                if row.title.isEmpty {menu.addItem(.separator());continue}
                let item=menu.addItem(withTitle:row.title+(row.detail.map{"   ·   "+$0} ?? ""),action:nil,keyEquivalent:"")
                item.state=row.on ? .on:.off
                if !row.children.isEmpty {item.submenu=build(row.children)}
                else if let action=row.action,row.enabled {
                    item.action=#selector(stackCommand(_:));item.target=self
                    item.tag=stackActions.count;stackActions.append(action)
                }else{item.isEnabled=false}
            }
            return menu
        }
        let menu=build(items),host=view ?? self
        if let event {NSMenu.popUpContextMenu(menu,with:event,for:host)}
        else {menu.popUp(positioning:nil,at:at,in:host)}
    }
}
