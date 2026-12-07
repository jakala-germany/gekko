import UIKit

/// Semantics-first actions: controls and accessibility activation, scroll views set directly.
enum ElementActions {
    /// What a tap did: `handled` has its effect for sure (a toggled switch, a focused field), `sent` only dispatched
    /// something the app may ignore (the caller checks that the screen changed), `rejected` found nothing to operate.
    enum TapResult {
        case handled
        case sent
        case rejected
    }

    static func tap(_ element: Element) -> TapResult {
        let object = element.object
        #if os(iOS)
        if let toggle = object as? UISwitch, toggle.isEnabled {
            toggle.setOn(!toggle.isOn, animated: false)
            toggle.sendActions(for: .valueChanged)
            return .handled
        }
        #endif
        if let (control, index) = segment(of: element) {
            control.selectedSegmentIndex = index
            control.sendActions(for: .valueChanged)
            return .handled
        }
        if let input = textInput(for: element), focus(input) {
            return .handled
        }
        if let control = object as? UIControl, control.isEnabled, listens(control) {
            // A real touch ends with touchUpInside and primaryActionTriggered, and UIKit sends the second along with the
            // first (iOS 27): a control that listens to touchUpInside gets only that, one that only listens to the second
            // (a button made from a UIAction, a bar button) only the second, so that nothing acts twice
            if handledEvents(of: control).contains(.touchUpInside) {
                control.sendActions(for: .touchUpInside)
            } else {
                control.sendActions(for: .primaryActionTriggered)
            }
            return .sent
        }
        if object.accessibilityActivate() {
            return .sent
        }
        return selectCell(containing: element) ? .sent : .rejected
    }

    /// A touch at a point: the innermost enabled element there that can be operated, among those a real touch would
    /// reach. UIKit's hit-testing says which view that is: the views of a screen a sheet covers are still in the tree, and
    /// one of them can be smaller than the button above it. A control that nothing listens to is drawn inside the one
    /// that acts (the button a bar button item draws its image with): sending it actions does nothing, so it is passed over.
    static func tap(at point: CGPoint, among elements: [Element]) -> TapResult {
        let hit = hitView(at: point)
        let candidates = elements.filter {
            $0.enabled && $0.frame.contains(point)
                && ($0.actions.contains("click") || $0.actions.contains("setText") || $0.object is UITableViewCell || $0.object is UICollectionViewCell)
                && (($0.object as? UIControl).map(listens) ?? true || textInput(for: $0) != nil)
                && reaches(hit, $0.object)
        }
        guard let target = candidates.min(by: { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }) else { return .rejected }
        return tap(target)
    }

    /// The accessibility container of any element: Swift only declares it on some of the classes that have it.
    private static let containerSelector = NSSelectorFromString("accessibilityContainer")

    /// The view a real touch at the point lands on: UIKit's hit-testing in the frontmost window that takes it.
    private static func hitView(at point: CGPoint) -> UIView? {
        for window in TreeReader.windows().reversed() where window.isUserInteractionEnabled {
            if let view = window.hitTest(window.convert(point, from: window.screen.coordinateSpace), with: nil) { return view }
        }
        return nil
    }

    /// Whether a touch landing on `hit` is inside the element: the element's view, or the view that holds it as an
    /// accessibility element, is the hit view or one around it. Without a hit view nothing is ruled out.
    private static func reaches(_ hit: UIView?, _ object: NSObject) -> Bool {
        guard let hit else { return true }
        var current: Any? = object
        for _ in 0..<64 {
            guard let item = current as? NSObject else { return false }
            if let view = item as? UIView { return hit.isDescendant(of: view) }
            current = item.responds(to: containerSelector) ? item.perform(containerSelector)?.takeUnretainedValue() : nil
        }
        return false
    }

    /// Whether a touch ending on the control reaches anything: a target-action or a UIAction for the events a touch sends.
    static func listens(_ control: UIControl) -> Bool {
        return !handledEvents(of: control).intersection([.touchUpInside, .primaryActionTriggered]).isEmpty
    }

    /// The events the control has a target-action or a UIAction for.
    private static func handledEvents(of control: UIControl) -> UIControl.Event {
        var events: UIControl.Event = []
        control.enumerateEventHandlers { _, _, event, _ in events.formUnion(event) }
        return events
    }

    /// Gives the field the focus and sees that it keeps it. A field of a search controller refuses the focus while the
    /// screen it is on still comes up (a sheet), and can lose it again a moment after it took it: it is asked again.
    private static func focus(_ input: UIView) -> Bool {
        for _ in 0 ..< focusAttempts {
            let took = input.isFirstResponder || input.becomeFirstResponder()
            spin(retrySeconds)
            if took && input.isFirstResponder { return true }
        }
        return false
    }

    private static func textInput(for element: Element) -> UIView? {
        if element.object is UITextField || element.object is UITextView { return element.object as? UIView }
        return element.actions.contains("setText") ? inputView(for: element) : nil
    }

    /// A segment is its own accessibility element inside the UISegmentedControl; a tap on it selects its index.
    private static func segment(of element: Element) -> (UISegmentedControl, Int)? {
        var control: UISegmentedControl?
        var node = element.parent
        while let candidate = node, control == nil {
            control = candidate.object as? UISegmentedControl
            node = candidate.parent
        }
        var view = (element.object as? UIView)?.superview
        while let candidate = view, control == nil {
            control = candidate as? UISegmentedControl
            view = candidate.superview
        }
        guard let control, control.numberOfSegments > 0, control.isEnabled else { return nil }
        if let title = element.text, let index = (0 ..< control.numberOfSegments).first(where: { control.titleForSegment(at: $0) == title }) {
            return (control, index)
        }
        guard let frame = screenFrame(control), frame.width > 0 else { return nil }
        let count = control.numberOfSegments
        let position = Int(max(0, min(CGFloat(count - 1), ((element.frame.midX - frame.minX) / frame.width * CGFloat(count)).rounded(.down))))
        return (control, control.effectiveUserInterfaceLayoutDirection == .rightToLeft ? count - 1 - position : position)
    }

    static func type(_ element: Element, text: String) -> Bool {
        #if os(iOS)
        if let picker = datePicker(for: element) {
            return setTime(of: picker, to: text)
        }
        #endif
        guard let input = inputView(for: element) else { return false }
        _ = input.becomeFirstResponder()
        // Apps react to the focus change a moment later (select all, reset the search); type only after that settled
        spin(focusSettleSeconds)
        for _ in 0 ..< typeAttempts {
            if enter(text, into: input) { return true }
            spin(retrySeconds)
        }
        return false
    }

    /// What typing at the focus came to: `nothingFocused` is not an answer yet, a field may get the focus a moment later.
    enum FocusTyping {
        case typed
        case nothingFocused
        case notEditable
        case unchanged
    }

    /// Types at the cursor of the first responder, the path a keyboard takes (delegate, editing events, bindings); a
    /// selection is replaced, as when a person types over it. Counts as typed when the field holds something else after.
    static func typeAtFocus(_ text: String) -> FocusTyping {
        guard let view = TreeReader.focusedView() else { return .nothingFocused }
        if text.isEmpty { return .typed }
        guard let input = view as? UIKeyInput else { return .notEditable }
        let before = contents(of: view)
        if delegateAllows(text, in: view) {
            input.insertText(text)
        }
        // A field that cannot be read cannot be checked: it got the text
        guard let before else { return .typed }
        let deadline = Date().addingTimeInterval(changeSeconds)
        repeat {
            spin(changePollSeconds)
            if contents(of: view) != before { return .typed }
        } while Date() < deadline
        return .unchanged
    }

    /// The keys that go to the field that has the focus.
    enum FieldKey: String {
        case enter
        case backspace
        case tab
    }

    /// Sends `key` `times` times to the first responder, the path the keyboard takes: a return reaches the delegate and
    /// the submit action of the field (a text view takes a new line), a backspace erases before the cursor, also in a
    /// secure field. A tab types a tab character: the software keyboard has no key that moves the focus.
    static func pressFieldKey(_ key: FieldKey, times: Int) -> FocusTyping {
        guard let view = TreeReader.focusedView() else { return .nothingFocused }
        guard let input = view as? UIKeyInput else { return .notEditable }
        for _ in 0 ..< times {
            switch key {
            case .enter:
                if let field = view as? UITextField {
                    pressReturn(in: field)
                } else {
                    input.insertText("\n")
                }
            case .backspace: input.deleteBackward()
            case .tab: input.insertText("\t")
            }
        }
        // The app reacts a moment later (a submit changes the screen, a binding the state)
        spin(changePollSeconds)
        return .typed
    }

    /// The return key of a one-line field, as the keyboard presses it: the delegate is asked (`textFieldShouldReturn`,
    /// where a UIKit search screen starts its search and SwiftUI calls `onSubmit`), and unless it says no, the field
    /// sends `editingDidEndOnExit`. A "\n" inserted into the field reaches neither.
    private static func pressReturn(in field: UITextField) {
        let shouldReturn = field.delegate?.textFieldShouldReturn?(field) ?? true
        if shouldReturn {
            field.sendActions(for: .editingDidEndOnExit)
        }
    }

    /// Asks the delegate of a field before its text changes, as the keyboard does for every key it types: an app that
    /// reacts to typing there (a search as you type that remembers what was typed) sees the text, which `insertText` on
    /// its own never shows it. A delegate that says no gets nothing inserted; one that changed the text itself (a
    /// formatter) has changed it, which the caller sees.
    private static func delegateAllows(_ text: String, in view: UIView) -> Bool {
        if let field = view as? UITextField {
            guard let delegate = field.delegate,
                  let ask = delegate.textField(_:shouldChangeCharactersIn:replacementString:) else { return true }
            return ask(field, selectedRange(of: field), text)
        }
        if let textView = view as? UITextView {
            guard let delegate = textView.delegate,
                  let ask = delegate.textView(_:shouldChangeTextIn:replacementText:) else { return true }
            return ask(textView, textView.selectedRange, text)
        }
        return true
    }

    /// The selection of a field in UTF-16 units, what the delegate is given: the cursor is a selection of length 0.
    private static func selectedRange(of field: UITextField) -> NSRange {
        let length = ((field.text ?? "") as NSString).length
        guard let selection = field.selectedTextRange else { return NSRange(location: length, length: 0) }
        let start = field.offset(from: field.beginningOfDocument, to: selection.start)
        let count = field.offset(from: selection.start, to: selection.end)
        guard start >= 0, count >= 0, start + count <= length else { return NSRange(location: length, length: 0) }
        return NSRange(location: start, length: count)
    }

    private static func contents(of view: UIView) -> String? {
        if let field = view as? UITextField { return field.text ?? "" }
        if let textView = view as? UITextView { return textView.text ?? "" }
        guard let input = view as? UITextInput, let range = input.textRange(from: input.beginningOfDocument, to: input.endOfDocument) else { return nil }
        return input.text(in: range)
    }

    /// Select-all + insertText goes through the same path as typing (delegate, editing events, bindings); verified by reading back.
    private static func enter(_ text: String, into input: UIView) -> Bool {
        if let field = input as? UITextField {
            field.selectAll(nil)
            if delegateAllows(text, in: field) {
                field.insertText(text)
            }
            spin(settleSeconds)
            if field.text != text {
                field.text = text
                field.sendActions(for: .editingChanged)
                NotificationCenter.default.post(name: UITextField.textDidChangeNotification, object: field)
                spin(settleSeconds)
            }
            return field.text == text
        }
        if let view = input as? UITextView {
            view.selectAll(nil)
            if delegateAllows(text, in: view) {
                view.insertText(text)
            }
            spin(settleSeconds)
            if view.text != text {
                view.text = text
                view.delegate?.textViewDidChange?(view)
                NotificationCenter.default.post(name: UITextView.textDidChangeNotification, object: view)
                spin(settleSeconds)
            }
            return view.text == text
        }
        return true
    }

    private static let focusSettleSeconds = 1.0
    private static let settleSeconds = 0.9
    private static let retrySeconds = 0.2
    private static let typeAttempts = 3
    private static let focusAttempts = 5
    private static let changeSeconds = 1.0
    private static let changePollSeconds = 0.05

    private static func spin(_ seconds: TimeInterval) {
        RunLoop.current.run(until: Date(timeIntervalSinceNow: seconds))
    }

    static func isScrollDirection(_ value: String) -> Bool {
        return ["down", "up", "start", "end", "left", "right"].contains(value)
    }

    /// Scrolls the container of the element so that content in [direction] comes into view; false when nothing moved.
    static func scroll(_ element: Element, direction: String, distance: CGFloat) -> Bool {
        for scrollView in scrollViews(for: element) {
            let rtl = scrollView.effectiveUserInterfaceLayoutDirection == .rightToLeft
            // Content offset grows towards the content that is revealed; start and end follow the layout direction
            let (dx, dy): (CGFloat, CGFloat)
            switch direction {
            case "down": (dx, dy) = (0, distance)
            case "up": (dx, dy) = (0, -distance)
            case "right": (dx, dy) = (distance, 0)
            case "left": (dx, dy) = (-distance, 0)
            case "end": (dx, dy) = (rtl ? -distance : distance, 0)
            default: (dx, dy) = (rtl ? distance : -distance, 0)
            }
            if scrollBy(scrollView, dx: dx, dy: dy) { return true }
        }
        return false
    }

    /// The content follows the finger: dragging up (or left) reveals what is below (or to the right), by exactly the
    /// distance of the finger, on both axes; false when no scroll view under the start point could move.
    static func drag(from: CGPoint, to: CGPoint) -> Bool {
        for scrollView in scrollViews(containing: from) {
            if scrollBy(scrollView, dx: from.x - to.x, dy: from.y - to.y) { return true }
        }
        return false
    }

    /// A pager moves by whole pages; tvOS has no paging scroll views.
    private static func isPaging(_ scrollView: UIScrollView) -> Bool {
        #if os(iOS)
        return scrollView.isPagingEnabled
        #else
        return false
        #endif
    }

    /// Moves the offset along the axes with a non-zero delta (clamped to the content, whole pages for a pager);
    /// false when that changes nothing.
    private static func scrollBy(_ scrollView: UIScrollView, dx: CGFloat, dy: CGFloat) -> Bool {
        guard scrollView.isScrollEnabled else { return false }
        let inset = scrollView.adjustedContentInset
        let bounds = scrollView.bounds
        let size = scrollView.contentSize
        let current = scrollView.contentOffset
        func target(_ offset: CGFloat, _ delta: CGFloat, _ low: CGFloat, _ high: CGFloat, page: CGFloat) -> CGFloat {
            guard delta != 0 else { return offset }
            let step = isPaging(scrollView) && page > 0 ? (delta < 0 ? -1 : 1) * page * max(1, (abs(delta) / page).rounded()) : delta
            return min(max(offset + step, low), max(low, high))
        }
        let next = CGPoint(
            x: target(current.x, dx, -inset.left, size.width - bounds.width + inset.right, page: bounds.width),
            y: target(current.y, dy, -inset.top, size.height - bounds.height + inset.bottom, page: bounds.height)
        )
        guard abs(next.x - current.x) >= 0.5 || abs(next.y - current.y) >= 0.5 else { return false }
        scrollView.setContentOffset(next, animated: false)
        return true
    }

    /// The scroll view that is the element, one around it in the tree, then every one under its center, innermost first.
    private static func scrollViews(for element: Element) -> [UIScrollView] {
        var result: [UIScrollView] = []
        var node: Element? = element
        while let candidate = node {
            if let scrollView = candidate.object as? UIScrollView { result.append(scrollView) }
            node = candidate.parent
        }
        for scrollView in scrollViews(containing: CGPoint(x: element.frame.midX, y: element.frame.midY)) where !result.contains(where: { $0 === scrollView }) {
            result.append(scrollView)
        }
        return result
    }

    private static func scrollViews(containing point: CGPoint) -> [UIScrollView] {
        return TreeReader.windows().reversed().flatMap { all(UIScrollView.self, containing: point, in: $0) }
    }

    private static func views(_ root: UIView) -> [UIView] {
        return [root] + root.subviews.flatMap { views($0) }
    }

    private static func screenFrame(_ view: UIView) -> CGRect? {
        guard let screen = view.window?.screen else { return nil }
        return view.convert(view.bounds, to: screen.coordinateSpace)
    }

    /// Views of a kind in a window whose screen frame contains the point, innermost first (SwiftUI wraps UIKit views we can't reach via the element).
    private static func all<T: UIView>(_ type: T.Type, containing point: CGPoint, in window: UIWindow) -> [T] {
        let candidates = views(window).compactMap { $0 as? T }.filter {
            guard let frame = screenFrame($0) else { return false }
            return frame.contains(point) && !$0.isHidden && $0.alpha >= 0.01
        }
        return candidates.sorted { (screenFrame($0)?.size.width ?? 0) * (screenFrame($0)?.size.height ?? 0) < (screenFrame($1)?.size.width ?? 0) * (screenFrame($1)?.size.height ?? 0) }
    }

    private static func smallest<T: UIView>(_ type: T.Type, containing point: CGPoint) -> T? {
        return TreeReader.windows().reversed().lazy.compactMap { all(type, containing: point, in: $0).first }.first
    }

    #if os(iOS)
    private static func datePicker(for element: Element) -> UIDatePicker? {
        if let picker = element.object as? UIDatePicker { return picker }
        return smallest(UIDatePicker.self, containing: CGPoint(x: element.frame.midX, y: element.frame.midY))
    }

    /// Sets hour and minute ("20:15") of a date picker and keeps its date; wheels cannot be typed into.
    private static func setTime(of picker: UIDatePicker, to value: String) -> Bool {
        let parts = value.split(separator: ":").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
        guard parts.count == 2, (0..<24).contains(parts[0]), (0..<60).contains(parts[1]) else { return false }
        var calendar = picker.calendar ?? Calendar.current
        calendar.timeZone = picker.timeZone ?? calendar.timeZone
        guard let date = calendar.date(bySettingHour: parts[0], minute: parts[1], second: 0, of: picker.date) else { return false }
        picker.setDate(date, animated: false)
        picker.sendActions(for: .valueChanged)
        return true
    }
    #endif

    private static func inputView(for element: Element) -> UIView? {
        if element.object is UITextField || element.object is UITextView { return element.object as? UIView }
        let point = CGPoint(x: element.frame.midX, y: element.frame.midY)
        return smallest(UITextField.self, containing: point) ?? smallest(UITextView.self, containing: point)
    }

    private static func selectCell(containing element: Element) -> Bool {
        guard let view = element.object as? UIView else { return false }
        var current: UIView? = view
        while let candidate = current {
            if let cell = candidate as? UITableViewCell, let table = cell.superview as? UITableView, let path = table.indexPath(for: cell) {
                table.selectRow(at: path, animated: false, scrollPosition: .none)
                table.delegate?.tableView?(table, didSelectRowAt: path)
                return true
            }
            if let cell = candidate as? UICollectionViewCell, let collection = cell.superview as? UICollectionView, let path = collection.indexPath(for: cell) {
                collection.delegate?.collectionView?(collection, didSelectItemAt: path)
                return true
            }
            current = candidate.superview
        }
        return false
    }
}
