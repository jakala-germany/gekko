import UIKit

final class Element {
    let object: NSObject
    let id: String?
    let text: String?
    /// The accessibility label and value apart, as XCUITest and the system runner read them (`description`, `value`).
    let label: String?
    let value: String?
    let role: String
    let frame: CGRect
    let actions: [String]
    let enabled: Bool
    let checked: Bool?
    /// Not a constant: a button learns that it can be selected from its siblings (see `TreeReader.markChoices`).
    var selected: Bool?
    let secure: Bool
    let busy: Bool
    /// The element has the input focus: what a keyboard types into.
    let focused: Bool
    var children: [Element] = []
    weak var parent: Element?

    init(object: NSObject, id: String?, text: String?, label: String? = nil, value: String? = nil, role: String, frame: CGRect, actions: [String], enabled: Bool, checked: Bool? = nil, selected: Bool? = nil, secure: Bool = false, busy: Bool = false, focused: Bool = false) {
        self.object = object
        self.id = id
        self.text = text
        self.label = label
        self.value = value
        self.role = role
        self.frame = frame
        self.actions = actions
        self.enabled = enabled
        self.checked = checked
        self.selected = selected
        self.secure = secure
        self.busy = busy
        self.focused = focused
    }

    /// This element or one below it has the input focus.
    private var holdsFocus: Bool {
        return focused || children.contains { $0.holdsFocus }
    }

    func toJson() -> [String: Any] {
        var json: [String: Any] = [
            "role": role,
            "bounds": [
                "left": Element.integer(frame.minX.rounded()),
                "top": Element.integer(frame.minY.rounded()),
                "right": Element.integer(frame.maxX.rounded()),
                "bottom": Element.integer(frame.maxY.rounded()),
            ],
            "actions": actions,
            "enabled": enabled,
            "secure": secure,
            "busy": busy,
            "children": children.map { $0.toJson() },
        ]
        if let id { json["id"] = id }
        if let text { json["text"] = text }
        if let label { json["description"] = label }
        if let value { json["value"] = value }
        if let checked { json["checked"] = checked }
        if let selected { json["selected"] = selected }
        // Only the deepest element of a focus keeps the flag: a SwiftUI node covers the field it wraps
        if focused && !children.contains(where: { $0.holdsFocus }) { json["focused"] = true }
        return json
    }

    func flatten() -> [Element] {
        return [self] + children.flatMap { $0.flatten() }
    }

    /// Int(_:) traps on NaN and infinity, and an accessibility frame can be CGRect.null.
    static func integer(_ value: CGFloat) -> Int {
        guard value.isFinite else { return 0 }
        return Int(max(-1e9, min(1e9, value)))
    }
}

extension Element: SelectorNode {
    var selectorId: String? { return id }
    var selectorTexts: [String] { return text.map { [$0] } ?? [] }
    var selectorActions: [String] { return actions }
    var selectorEnabled: Bool { return enabled }
    var selectorChecked: Bool? { return checked }
    var selectorSelected: Bool? { return selected }

    func hasAncestor(withId id: String) -> Bool {
        var current = parent
        while let candidate = current {
            if candidate.id == id { return true }
            current = candidate.parent
        }
        return false
    }
}
