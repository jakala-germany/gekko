import UIKit

/// Reads the app's UI through the accessibility tree plus the view hierarchy (UIKit and SwiftUI).
enum TreeReader {
    static func windows() -> [UIWindow] {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.flatMap { $0.windows }
            .filter { !$0.isHidden }
            .sorted { $0.windowLevel.rawValue < $1.windowLevel.rawValue }
    }

    static func read() -> [Element] {
        let secureFrames = secureInputFrames()
        let focus = treeFocus()
        let focusedFrame = treeFocusFrame(of: focus)
        return windows().compactMap { build($0, parent: nil, visited: [], secureFrames: secureFrames, focus: focus, focusedFrame: focusedFrame) }
    }

    /// The view the tree marks as focused. On a TV it is the one the remote moved the focus to; elsewhere the one a
    /// keyboard types into.
    private static func treeFocus() -> UIView? {
        #if os(tvOS)
        if let view = remoteFocusedView() { return view }
        #endif
        return focusedView()
    }

    /// Where the focus is on the screen: the frame of what [treeFocus] found; on a TV the frame of the focus item, which
    /// SwiftUI makes of its own (a responder that is no view) and so [treeFocus] cannot name.
    private static func treeFocusFrame(of focus: UIView?) -> CGRect? {
        #if os(tvOS)
        if let frame = remoteFocusedFrame() { return frame }
        #endif
        return focus.flatMap { screenFrame(of: $0) }
    }

    #if os(tvOS)
    /// The view the focus engine has focused, from the topmost window down: what the remote moves and select presses.
    static func remoteFocusedView() -> UIView? {
        for window in windows().reversed() {
            if let view = window.windowScene?.focusSystem?.focusedItem as? UIView { return view }
        }
        return nil
    }

    /// The screen frame of the focus item the focus engine has focused, whatever kind of item it is.
    private static func remoteFocusedFrame() -> CGRect? {
        for window in windows().reversed() {
            guard let item = window.windowScene?.focusSystem?.focusedItem else { continue }
            if let view = item as? UIView { return screenFrame(of: view) }
            // SwiftUI's items have no container: their frame is in the window
            let space = item.focusItemContainer?.coordinateSpace ?? window.coordinateSpace
            return space.convert(item.frame, to: window.screen.coordinateSpace)
        }
        return nil
    }
    #endif

    /// The view that has the input focus, from the topmost window down: what a keyboard types into. A text field is
    /// edited through a field editor (a scroll view) inside of it, which need not sit right in the field (the field of a
    /// search bar); the field is what a person calls focused. A search bar says it is first responder while its field
    /// is: it is passed over, and the field inside of it (before iOS 26) or in the navigation bar (since) is found.
    static func focusedView() -> UIView? {
        func find(_ view: UIView) -> UIView? {
            if view.isFirstResponder && !(view is UISearchBar) { return view }
            for subview in view.subviews {
                if let found = find(subview) { return found }
            }
            return nil
        }
        for window in windows().reversed() {
            if let found = find(window) { return textField(around: found) ?? found }
        }
        return nil
    }

    /// The text field a view belongs to: the view itself or the nearest of its ancestors that is one.
    private static func textField(around view: UIView) -> UITextField? {
        var current: UIView? = view
        while let candidate = current {
            if let field = candidate as? UITextField { return field }
            current = candidate.superview
        }
        return nil
    }

    private static func screenFrame(of view: UIView) -> CGRect? {
        guard let screen = view.window?.screen else { return nil }
        return view.convert(view.bounds, to: screen.coordinateSpace)
    }

    /// Changes whenever something a person could notice changes (ids, texts, positions, state).
    static func signature(_ elements: [Element]) -> Int {
        var hasher = Hasher()
        for element in elements {
            hasher.combine(element.id)
            hasher.combine(element.text)
            hasher.combine(element.label)
            hasher.combine(element.value)
            hasher.combine(Element.integer(element.frame.minX))
            hasher.combine(Element.integer(element.frame.minY))
            hasher.combine(Element.integer(element.frame.width))
            hasher.combine(Element.integer(element.frame.height))
            hasher.combine(element.enabled)
            hasher.combine(element.checked)
            hasher.combine(element.selected)
            hasher.combine(element.busy)
            hasher.combine(element.focused)
        }
        return hasher.finalize()
    }

    private static func build(_ object: NSObject, parent: Element?, visited: Set<ObjectIdentifier>, secureFrames: [CGRect], focus: UIView?, focusedFrame: CGRect?) -> Element? {
        let identity = ObjectIdentifier(object)
        if visited.contains(identity) { return nil }
        if let view = object as? UIView, view.isHidden || view.alpha < 0.01 || view.accessibilityElementsHidden {
            return nil
        }
        let area = frame(of: object)
        // A SwiftUI field is an accessibility node on top of the UITextField: it is secure when it covers a secure one
        let secure = isSecureInput(object) || secureFrames.contains { Self.covers($0, area) }
        // Same for the focus: the node on top of the focused UITextField has it as well
        let focused = (focus != nil && object === focus) || focusedFrame.map { Self.coversFocus($0, area) } == true
        // A row of a table (iOS 18 and later) is an element of UIKit's own that speaks for the cell, with one text below
        // it that joins the cell's texts. XCUITest reads the cell's own texts and images below the row: so does the tree
        let cell = rowCell(of: object, in: parent)
        let ownActions = actions(of: object)
        let element = Element(
            object: object,
            id: identifier(of: object),
            text: secure ? nil : text(of: object),
            label: secure ? nil : nonEmpty(object.accessibilityLabel),
            value: secure ? nil : nonEmpty(object.accessibilityValue),
            role: cell != nil ? "Cell" : role(of: object, parent: parent),
            frame: area,
            actions: cell != nil && !ownActions.contains("click") ? ["click"] + ownActions : ownActions,
            enabled: !object.accessibilityTraits.contains(.notEnabled) && ((object as? UIControl)?.isEnabled ?? true),
            checked: checked(of: object),
            // A row is selected when its cell is, as XCUITest reads it
            selected: selected(of: cell ?? object, parent: parent),
            secure: secure,
            busy: isBusy(object),
            focused: focused
        )
        element.parent = parent
        let nextVisited = visited.union([identity] + (cell.map { [ObjectIdentifier($0)] } ?? []))
        // The cell hands out the same joined text again: its views are what XCUITest reads
        element.children = modal(cell?.subviews ?? accessibleChildren(of: object))
            .compactMap { build($0, parent: element, visited: nextVisited, secureFrames: secureFrames, focus: focus, focusedFrame: focusedFrame) }
            .flatMap { child -> [Element] in
                guard repeats(child, parent: element) else { return [child] }
                child.children.forEach { $0.parent = element }
                return child.children
            }
        markChoices(element.children)
        // A collection view hands out its cells (as subviews and as accessibility elements) in the order it reuses
        // them, not in the order they are on screen, and so does the scroll view of a section of it that scrolls on
        // its own (sideways); VoiceOver and XCUITest read them in reading order
        if let list = object as? UIScrollView, list is UICollectionView || list.superview is UICollectionView {
            element.children = readingOrder(element.children, rightToLeft: list.effectiveUserInterfaceLayoutDirection == .rightToLeft)
        }
        let isBoring = element.id == nil && element.text == nil && element.actions.isEmpty && element.children.isEmpty
        return isBoring ? nil : element
    }

    /// A child that only repeats its parent, and is one element with it for accessibility and for XCUITest: a row of a
    /// table is an element of UIKit's own with one more below it that speaks the same text (iOS 18 and later), a bar
    /// button a control around a button with the same label. The parent stays, as it is what VoiceOver activates; the
    /// child goes when it tells nothing the parent does not (the same id or none on both, no other state, inside its
    /// frame; a child that is not enabled below a parent that is still goes), and what is below it moves up. A parent
    /// with an id keeps a child without one: a selector can name the child `within` the parent, which never matches the
    /// parent itself.
    private static func repeats(_ child: Element, parent: Element) -> Bool {
        guard child.text != nil, child.text == parent.text, child.role == parent.role else { return false }
        guard child.id == parent.id else { return false }
        guard child.checked == nil || child.checked == parent.checked else { return false }
        guard child.selected == nil || child.selected == parent.selected else { return false }
        // The button inside of a bar button calls itself not enabled while the bar button, which takes the tap, is
        guard !child.enabled || parent.enabled, child.secure == parent.secure else { return false }
        guard !child.focused || parent.focused, !child.busy || parent.busy else { return false }
        guard Set(child.actions).isSubset(of: parent.actions) else { return false }
        return parent.frame.insetBy(dx: -2, dy: -2).contains(child.frame)
    }

    private static func isSecureInput(_ object: NSObject) -> Bool {
        if let field = object as? UITextField { return field.isSecureTextEntry }
        if let view = object as? UITextView { return view.isSecureTextEntry }
        return false
    }

    private static func secureInputFrames() -> [CGRect] {
        var frames: [CGRect] = []
        func visit(_ view: UIView) {
            if isSecureInput(view), let screen = view.window?.screen {
                frames.append(view.convert(view.bounds, to: screen.coordinateSpace))
            }
            view.subviews.forEach(visit)
        }
        windows().forEach(visit)
        return frames
    }

    /// Whether [frame] is the node of the focused item. On a TV the focus effect scales the focused item about its
    /// center, so its frame differs in size from the one the accessibility node reports, and not in its center.
    private static func coversFocus(_ focus: CGRect, _ frame: CGRect) -> Bool {
        #if os(tvOS)
        guard focus.width > 0, focus.height > 0, frame.width > 0, frame.height > 0 else { return false }
        let ratioX = frame.width / focus.width
        let ratioY = frame.height / focus.height
        return abs(focus.midX - frame.midX) < 3 && abs(focus.midY - frame.midY) < 3
            && (0.7 ... 1.4).contains(ratioX) && (0.7 ... 1.4).contains(ratioY)
        #else
        return covers(focus, frame)
        #endif
    }

    private static func covers(_ secure: CGRect, _ frame: CGRect) -> Bool {
        return abs(secure.minX - frame.minX) < 2 && abs(secure.minY - frame.minY) < 2
            && abs(secure.maxX - frame.maxX) < 2 && abs(secure.maxY - frame.maxY) < 2
    }

    /// State of a switch or toggle; nil for everything that cannot be checked.
    private static func checked(of object: NSObject) -> Bool? {
        #if os(iOS)
        if let toggle = object as? UISwitch { return toggle.isOn }
        #endif
        if #available(iOS 17.0, tvOS 17.0, *), object.accessibilityTraits.contains(.toggleButton) {
            let value = object.accessibilityValue?.lowercased()
            return value == "1" || value == "on" || value == "true"
        }
        return nil
    }

    /// State of a tab, segment or cell; nil for everything that cannot be selected (an unselected tab has no trait).
    private static func selected(of object: NSObject, parent: Element?) -> Bool? {
        if object.accessibilityTraits.contains(.selected) { return true }
        if let cell = object as? UITableViewCell { return cell.isSelected }
        if let cell = object as? UICollectionViewCell { return cell.isSelected }
        guard object.accessibilityTraits.contains(.button) else { return nil }
        var container = parent
        for _ in 0 ..< 4 {
            if container?.object is UITabBar || container?.object is UISegmentedControl { return false }
            container = container?.parent
        }
        return nil
    }

    /// A button next to a selected one can be selected too: a choice made of plain buttons (a custom segmented switch)
    /// marks the chosen one only. The others are not selected, as the system runner reads them.
    private static func markChoices(_ siblings: [Element]) {
        guard siblings.contains(where: { $0.role == "Button" && $0.selected == true }) else { return }
        for sibling in siblings where sibling.role == "Button" && sibling.selected == nil {
            sibling.selected = false
        }
    }

    /// Progress indicators and anything that announces frequent updates: the screen is still working.
    private static func isBusy(_ object: NSObject) -> Bool {
        if let indicator = object as? UIActivityIndicatorView { return indicator.isAnimating }
        if let progress = object as? UIProgressView { return progress.progress < 1 }
        return object.accessibilityTraits.contains(.updatesFrequently)
    }

    /// The visible cell a row element of a table or collection view speaks for: the cell at the element's place. Nil for
    /// anything else, a cell itself included.
    private static func rowCell(of object: NSObject, in parent: Element?) -> UIView? {
        guard !(object is UIView) else { return nil }
        let visible: [UIView]
        switch parent?.object {
        case let table as UITableView: visible = table.visibleCells
        case let collection as UICollectionView: visible = collection.visibleCells
        default: return nil
        }
        let place = object.accessibilityFrame
        guard !place.isEmpty else { return nil }
        return visible.first { cell in
            guard let frame = screenFrame(of: cell) else { return false }
            return abs(frame.minX - place.minX) < 1 && abs(frame.minY - place.minY) < 1
                && abs(frame.width - place.width) < 1 && abs(frame.height - place.height) < 1
        }
    }

    /// What VoiceOver and XCUITest read of [children]: a view that is modal for accessibility (`accessibilityViewIsModal`,
    /// which UIKit sets on the view of a presented screen) hides its siblings, such as the screen below a full-screen
    /// sheet that stays in the window. The topmost modal one is read.
    private static func modal(_ children: [NSObject]) -> [NSObject] {
        let shown = children.last { child in
            guard child.accessibilityViewIsModal else { return false }
            guard let view = child as? UIView else { return true }
            return !view.isHidden && view.alpha >= 0.01
        }
        return shown.map { [$0] } ?? children
    }

    private static func accessibleChildren(of object: NSObject) -> [NSObject] {
        if let elements = automationElements(of: object) {
            return elements
        }
        if let elements = object.accessibilityElements as? [NSObject], !elements.isEmpty {
            return elements
        }
        let count = object.accessibilityElementCount()
        if count != NSNotFound && count > 0 {
            return (0..<count).compactMap { object.accessibilityElement(at: $0) as? NSObject }
        }
        return (object as? UIView)?.subviews ?? []
    }

    private static let automationSelector = NSSelectorFromString("automationElements")

    /// What XCUITest reads below an element, which UIKit's accessibility runtime hands out for automation: the texts and
    /// the switch of a SwiftUI row that VoiceOver reads as one element, and all the views of a cell that hands VoiceOver
    /// only some of them (a swiped cell of SwipeCellKit offers only its actions). Nil where there is nothing.
    private static func automationElements(of object: NSObject) -> [NSObject]? {
        guard object.responds(to: automationSelector) else { return nil }
        guard let elements = object.perform(automationSelector)?.takeUnretainedValue() as? [NSObject], !elements.isEmpty else { return nil }
        return elements
    }

    /// [elements] in the order they are read: rows from the top, in a row from the leading edge, and what is in one
    /// column of a row from the top. An element is in the row so far when its top lies above the bottom of the
    /// shortest element in that row (by more than a point, so that cells which overlap by a rounding error do not
    /// join): a tall element (a featured tile, a background) does not draw the rows below it into its own, and a cell
    /// of a waterfall that starts a little lower than its neighbour is still in its row. Of elements at the same place
    /// the larger comes first; elements without an area (not laid out) have no place on screen and come last. Elements
    /// that are the same in all of that keep their order.
    static func readingOrder(_ elements: [Element], rightToLeft: Bool) -> [Element] {
        let indexed = elements.enumerated().map { (index: $0.offset, element: $0.element) }
        let unplaced = indexed.filter { $0.element.frame.isEmpty }.map { $0.element }
        let byTop = indexed.filter { !$0.element.frame.isEmpty }.sorted {
            ($0.element.frame.minY, -$0.element.frame.height, $0.index)
                < ($1.element.frame.minY, -$1.element.frame.height, $1.index)
        }
        var rows: [(bottom: CGFloat, items: [(index: Int, element: Element)])] = []
        for item in byTop {
            let frame = item.element.frame
            if let last = rows.indices.last, frame.minY < rows[last].bottom - 1 {
                rows[last].bottom = min(rows[last].bottom, frame.maxY)
                rows[last].items.append(item)
            } else {
                rows.append((bottom: frame.maxY, items: [item]))
            }
        }
        let placed = rows.flatMap { row in
            row.items.sorted {
                let a = $0.element.frame
                let b = $1.element.frame
                let leadingA = rightToLeft ? -a.maxX : a.minX
                let leadingB = rightToLeft ? -b.maxX : b.minX
                return (leadingA, a.minY, -a.height, $0.index) < (leadingB, b.minY, -b.height, $1.index)
            }.map { $0.element }
        }
        return placed + unplaced
    }

    private static func identifier(of object: NSObject) -> String? {
        let selector = NSSelectorFromString("accessibilityIdentifier")
        guard object.responds(to: selector) else { return nil }
        let value = object.value(forKey: "accessibilityIdentifier") as? String
        return (value?.isEmpty ?? true) ? nil : value
    }

    private static func text(of object: NSObject) -> String? {
        let text: String?
        switch object {
        case let field as UITextField: text = field.text?.isEmpty == false ? field.text : field.placeholder
        case let view as UITextView: text = view.text
        case let label as UILabel: text = label.text
        case let button as UIButton: text = button.title(for: .normal) ?? object.accessibilityLabel
        default: text = object.accessibilityLabel ?? (object.accessibilityValue)
        }
        return (text?.isEmpty ?? true) ? nil : text
    }

    private static func nonEmpty(_ text: String?) -> String? {
        return (text?.isEmpty ?? true) ? nil : text
    }

    private static func frame(of object: NSObject) -> CGRect {
        if let view = object as? UIView, let screen = view.window?.screen {
            return view.convert(view.bounds, to: screen.coordinateSpace)
        }
        return object.accessibilityFrame
    }

    private static func actions(of object: NSObject) -> [String] {
        var actions: [String] = []
        let traits = object.accessibilityTraits
        if object is UIControl || traits.contains(.button) || traits.contains(.link) || traits.contains(.adjustable) {
            actions.append("click")
        }
        if object is UITextField || object is UITextView || traits.contains(.searchField) {
            actions.append("setText")
        }
        if object is UIScrollView {
            actions.append("scroll")
        }
        return actions
    }

    /// The name of what the element is: the name of its XCUITest type, so that the iOS system runner (see `roleName` in
    /// its tests) calls the same element by the same name. A text is `Text` (a heading as well: XCUITest has no type
    /// for it) and what is nothing more specific is `View`, never the name of a (private) class.
    private static func role(of object: NSObject, parent: Element?) -> String {
        let role = classRole(of: object) ?? traitRole(of: object.accessibilityTraits, parent: parent)
        // What a table or a collection holds is a cell, also where UIKit hands out a (private) accessibility element
        // instead of the cell itself, as a table of iOS 18 does
        if role == "View", parent?.role == "Table" || parent?.role == "CollectionView" { return "Cell" }
        return role
    }

    /// The role of a UIKit class; the most specific one first (a table view is a scroll view, a search field a text field).
    private static func classRole(of object: NSObject) -> String? {
        switch object {
        case is UIWindow: return "Window"
        case let field as UITextField: return fieldRole(of: field)
        case is UITextView: return "TextView"
        case is UINavigationBar: return "NavigationBar"
        case is UITabBar: return "TabBar"
        case is UITableViewCell, is UICollectionViewCell: return "Cell"
        case is UITableView: return "Table"
        case is UICollectionView: return "CollectionView"
        case is UIScrollView: return "ScrollView"
        case is UISegmentedControl: return "SegmentedControl"
        case is UIPageControl: return "PageIndicator"
        case is UIActivityIndicatorView: return "ActivityIndicator"
        case is UIProgressView: return "ProgressIndicator"
        case is UIButton: return "Button"
        case is UILabel: return "Text"
        case is UIImageView: return "Image"
        default: break
        }
        #if os(iOS)
        switch object {
        case is UISwitch: return "Switch"
        case is UISlider: return "Slider"
        case is UIStepper: return "Stepper"
        case is UIDatePicker: return "DatePicker"
        case is UIPickerView: return "Picker"
        case is UIToolbar: return "Toolbar"
        default: break
        }
        #endif
        // WebKit is not linked: the class is looked up by its name
        if let webView = NSClassFromString("WKWebView"), object.isKind(of: webView) { return "WebView" }
        // The bar at the edge of the screen on iOS 26 and later is a container of UIKit's own, not a UIToolbar, that
        // names itself `Toolbar`. There is no public class to ask; when its name changes, it is a `View` again.
        if NSStringFromClass(type(of: object)).hasSuffix("FloatingBarContainerView"), identifier(of: object) == "Toolbar" {
            return "Toolbar"
        }
        return nil
    }

    private static func fieldRole(of field: UITextField) -> String {
        if field.isSecureTextEntry { return "SecureTextField" }
        #if os(iOS)
        if field is UISearchTextField { return "SearchField" }
        #endif
        return field.accessibilityTraits.contains(.searchField) ? "SearchField" : "TextField"
    }

    /// The role of what the accessibility traits tell: a SwiftUI element or a custom view has no class of its own to name.
    private static func traitRole(of traits: UIAccessibilityTraits, parent: Element?) -> String {
        // A wheel of a picker is an element that can be adjusted, as a slider is
        if traits.contains(.adjustable), parent?.role == "Picker" { return "PickerWheel" }
        if traits.contains(.searchField) { return "SearchField" }
        // A toggle of SwiftUI is a button that can be on; XCUITest calls it a switch
        if #available(iOS 17.0, tvOS 17.0, *), traits.contains(.toggleButton) { return "Switch" }
        if traits.contains(.button) { return "Button" }
        if traits.contains(.link) { return "Link" }
        if traits.contains(.image) { return "Image" }
        if traits.contains(.tabBar) { return "TabBar" }
        if traits.contains(.staticText) || traits.contains(.header) { return "Text" }
        return "View"
    }
}
