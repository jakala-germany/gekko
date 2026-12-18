import CoreLocation
import SwiftUI

@main
struct SampleApp: App {
    var body: some Scene {
        WindowGroup {
            #if os(tvOS)
            TvContentView()
            #else
            ContentView()
            #endif
        }
    }
}

#if os(tvOS)
/// The screen of a TV app: a search field above a grid of teasers that the remote moves the focus through (up, down,
/// left, right) and opens (select). The ids are the ones of the Android sample, so the same tests run on both.
struct TvContentView: View {
    private enum Spot: Hashable {
        case search
        case teaser(Int)
    }

    @FocusState private var focus: Spot?
    @State private var query = ""
    @State private var opened = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            TextField("Search", text: $query)
                .focused($focus, equals: .search)
                .accessibilityIdentifier("sample.tv.search")
            Text("Opened: \(opened)")
                .accessibilityIdentifier("sample.teaser.opened")
            ForEach(0 ..< 3, id: \.self) { row in
                HStack(spacing: 24) {
                    ForEach(1 ... 3, id: \.self) { column in
                        let number = row * 3 + column
                        Button("Teaser \(number)") { opened = number }
                            .focused($focus, equals: .teaser(number))
                            .accessibilityIdentifier("sample.teaser.\(number)")
                    }
                }
            }
        }
        .padding(60)
        // A TV app starts with the focus on its content
        .onAppear { focus = .teaser(1) }
    }
}
#else
struct ScrollOffsetKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

extension View {
    /// The scroll offset of a scroll view as a number. The preference above stays at 0 while a scroll view moves on
    /// iOS 18 and later, where the scroll geometry reports it.
    @ViewBuilder
    func readScrollOffset(into offset: Binding<Int>) -> some View {
        #if compiler(>=6.0)
        if #available(iOS 18.0, *) {
            onScrollGeometryChange(for: CGFloat.self) { geometry in
                geometry.contentOffset.y + geometry.contentInsets.top
            } action: { _, new in
                offset.wrappedValue = Int(new.rounded())
            }
        } else {
            self
        }
        #else
        self
        #endif
    }
}

/// One of each kind of control, for `scripts/check-roles.py`: the in-app agent and the system runner must call every
/// one of them by the same role. The controls are not in a Form: its rows lose the ids of their controls on iOS 18.
struct ControlsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    @State private var notes = ""
    @State private var enabled = false
    @State private var level = 0.5
    @State private var count = 0

    var body: some View {
        // NavigationView: the sample is built for iOS 15, which has no NavigationStack
        NavigationView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Inputs")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("sample.controls.header")
                TextEditor(text: $notes)
                    .frame(height: 60)
                    .accessibilityIdentifier("sample.controls.notes")
                Toggle("Enabled", isOn: $enabled)
                    .accessibilityIdentifier("sample.controls.switch")
                Slider(value: $level)
                    .accessibilityIdentifier("sample.controls.slider")
                Stepper("Count: \(count)", value: $count)
                    .accessibilityIdentifier("sample.controls.stepper")
                // The rows of a table
                List {
                    Text("First row")
                    Text("Second row")
                }
                .frame(height: 120)
            }
            .padding()
            .navigationTitle("Controls")
            // Always shown: iOS 18 hides the search field until the list is pulled down
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always))
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .accessibilityIdentifier("sample.controls.done")
                }
            }
        }
        .navigationViewStyle(.stack)
    }
}

/// Asks for the location, which puts a prompt of SpringBoard over the app that stays active below it: the tests answer
/// it without `system: true`, because gekko sees that something covers the app.
final class LocationAsker: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published var status = "not asked"
    private let manager = CLLocationManager()

    override init() {
        super.init()
        manager.delegate = self
    }

    func ask() {
        manager.requestWhenInUseAuthorization()
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        switch manager.authorizationStatus {
        case .notDetermined: status = "not asked"
        case .denied, .restricted: status = "denied"
        default: status = "allowed"
        }
    }
}

/// A UIKit screen with what the in-app agent has to read and touch as XCUITest does: table rows, a button whose
/// accessibility label is not its title, a search field driven by its delegate, a bar button made from an image, a cell
/// that hands accessibility only part of what it shows, an overlay over a button smaller than the one it shows, the search
/// bar of a search controller and two buttons that keep their choice in their accessibility value.
struct UIKitScreen: UIViewControllerRepresentable {
    let close: () -> Void

    func makeUIViewController(context: Context) -> UINavigationController {
        return UINavigationController(rootViewController: UIKitViewController(close: close))
    }

    func updateUIViewController(_ controller: UINavigationController, context: Context) {}
}

/// A cell that shows a text and a button but hands accessibility only the button, as a cell of SwipeCellKit does once it
/// is swiped: XCUITest still reads both, through the content view of the cell.
final class PartialCell: UICollectionViewCell {
    private let content = UILabel()
    private let action = UIButton(type: .system)

    override init(frame: CGRect) {
        super.init(frame: frame)
        content.text = "Partial content"
        content.accessibilityIdentifier = "sample.uikit.partial.content"
        action.setTitle("Partial action", for: .normal)
        action.accessibilityIdentifier = "sample.uikit.partial.action"
        let row = UIStackView(arrangedSubviews: [content, action])
        row.spacing = 16
        row.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            row.topAnchor.constraint(equalTo: contentView.topAnchor),
            row.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
        ])
    }

    required init?(coder: NSCoder) {
        return nil
    }

    override func accessibilityElementCount() -> Int {
        return 1
    }

    override func accessibilityElement(at index: Int) -> Any? {
        return action
    }

    override func index(ofAccessibilityElement element: Any) -> Int {
        return (element as AnyObject) === action ? 0 : NSNotFound
    }
}

final class UIKitViewController: UIViewController, UITableViewDataSource, UITableViewDelegate, UITextFieldDelegate,
    UICollectionViewDataSource, UISearchBarDelegate {
    private let close: () -> Void
    private let result = UILabel()
    private let query = UILabel()
    private let behind = UIButton(type: .system)
    private let overlay = UIView()
    private let rows = ["Row A", "Row B"]
    private let day = UIButton(type: .system)
    private let week = UIButton(type: .system)
    private var currentQuery = ""
    private var settingsOpened = 0

    init(close: @escaping () -> Void) {
        self.close = close
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        return nil
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        title = "UIKit"
        // A bar button made from an image draws it with a button of its own that nothing listens to
        let settings = UIBarButtonItem(image: UIImage(systemName: "gearshape"), style: .plain, target: self,
                                       action: #selector(openSettings))
        settings.accessibilityLabel = "Settings"
        settings.accessibilityIdentifier = "sample.uikit.settings"
        navigationItem.rightBarButtonItem = settings
        let done = UIBarButtonItem(title: "Close", style: .done, target: self, action: #selector(closeScreen))
        done.accessibilityIdentifier = "sample.uikit.close"
        navigationItem.leftBarButtonItem = done

        // The search bar of a search controller: its field is edited through views of its own, and the search button of
        // the keyboard reaches the bar's delegate. It stays put, with the bar, while it is searched
        let search = UISearchController(searchResultsController: nil)
        search.obscuresBackgroundDuringPresentation = false
        search.hidesNavigationBarDuringPresentation = false
        search.searchBar.delegate = self
        search.searchBar.autocorrectionType = .no
        search.searchBar.autocapitalizationType = .none
        search.searchBar.searchTextField.accessibilityIdentifier = "sample.uikit.searchbar"
        navigationItem.searchController = search
        navigationItem.hidesSearchBarWhenScrolling = false
        // Below the title on every iOS: since iOS 26 an iPhone puts it into a toolbar at the bottom instead
        if #available(iOS 16.0, *) {
            navigationItem.preferredSearchBarPlacement = .stacked
        }
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            navigationItem.searchBarPlacementAllowsToolbarIntegration = false
        }
        #endif

        result.text = "Result: none"
        result.accessibilityIdentifier = "sample.uikit.result"
        query.text = "Query: "
        query.accessibilityIdentifier = "sample.uikit.query"

        // What was typed is only known from the delegate, and return searches, as in a search screen of an app
        let field = UITextField()
        field.borderStyle = .roundedRect
        field.placeholder = "Search"
        field.autocorrectionType = .no
        field.autocapitalizationType = .none
        field.returnKeyType = .search
        field.delegate = self
        field.accessibilityIdentifier = "sample.uikit.search"

        let labelled = button("Go", id: "sample.uikit.labelled", action: #selector(go))
        labelled.accessibilityLabel = "Go further"
        labelled.accessibilityValue = "3 of 5"
        let openOverlay = button("Overlay", id: "sample.uikit.overlay.open", action: #selector(showOverlay))
        let openModal = button("Modal overlay", id: "sample.uikit.modal.open", action: #selector(showModalOverlay))
        let buttons = UIStackView(arrangedSubviews: [labelled, openOverlay, openModal])
        buttons.spacing = 16

        // A choice of two made of plain buttons, as a custom segmented switch: only the value and the trait tell which
        for (choice, title, id) in [(day, "Day", "sample.uikit.day"), (week, "Week", "sample.uikit.week")] {
            choice.setTitle(title, for: .normal)
            choice.accessibilityIdentifier = id
            choice.addTarget(self, action: #selector(choose(_:)), for: .touchUpInside)
        }
        let choices = UIStackView(arrangedSubviews: [day, week])
        choices.spacing = 16
        showChoice(day)

        behind.setTitle("Behind", for: .normal)
        behind.accessibilityIdentifier = "sample.uikit.behind"
        behind.addTarget(self, action: #selector(tapBehind), for: .touchUpInside)

        let table = UITableView(frame: .zero, style: .plain)
        table.dataSource = self
        table.delegate = self
        table.register(UITableViewCell.self, forCellReuseIdentifier: "row")
        table.accessibilityIdentifier = "sample.uikit.table"

        let layout = UICollectionViewFlowLayout()
        layout.itemSize = CGSize(width: 320, height: 44)
        let partial = UICollectionView(frame: .zero, collectionViewLayout: layout)
        partial.dataSource = self
        partial.register(PartialCell.self, forCellWithReuseIdentifier: "partial")

        let stack = UIStackView(arrangedSubviews: [field, query, result, buttons, choices, partial, behind, table])
        stack.axis = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: view.layoutMarginsGuide.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: view.layoutMarginsGuide.trailingAnchor),
            stack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 12),
            field.widthAnchor.constraint(equalTo: stack.widthAnchor),
            table.widthAnchor.constraint(equalTo: stack.widthAnchor),
            table.heightAnchor.constraint(equalToConstant: 132),
            partial.widthAnchor.constraint(equalTo: stack.widthAnchor),
            partial.heightAnchor.constraint(equalToConstant: 44),
        ])
        buildOverlay()
    }

    /// Covers the screen like a sheet of the app's own: its close button lies over the smaller button "Behind", which a
    /// touch there does not reach.
    private func buildOverlay() {
        overlay.backgroundColor = .systemBackground
        overlay.isHidden = true
        overlay.translatesAutoresizingMaskIntoConstraints = false
        let shown = UILabel()
        shown.text = "Overlay shown"
        shown.accessibilityIdentifier = "sample.uikit.overlay"
        let closeOverlay = button("Close overlay", id: "sample.uikit.overlay.close", action: #selector(hideOverlay))
        closeOverlay.backgroundColor = .secondarySystemBackground
        for view in [shown, closeOverlay] {
            view.translatesAutoresizingMaskIntoConstraints = false
            overlay.addSubview(view)
        }
        view.addSubview(overlay)
        NSLayoutConstraint.activate([
            overlay.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            overlay.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            overlay.topAnchor.constraint(equalTo: view.topAnchor),
            overlay.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            closeOverlay.centerXAnchor.constraint(equalTo: behind.centerXAnchor),
            closeOverlay.centerYAnchor.constraint(equalTo: behind.centerYAnchor),
            closeOverlay.widthAnchor.constraint(equalToConstant: 240),
            closeOverlay.heightAnchor.constraint(equalToConstant: 100),
            shown.leadingAnchor.constraint(equalTo: overlay.layoutMarginsGuide.leadingAnchor),
            shown.bottomAnchor.constraint(equalTo: closeOverlay.topAnchor, constant: -12),
        ])
    }

    private func button(_ title: String, id: String, action: Selector) -> UIButton {
        let button = UIButton(type: .system)
        button.setTitle(title, for: .normal)
        button.accessibilityIdentifier = id
        button.addTarget(self, action: action, for: .touchUpInside)
        return button
    }

    @objc private func openSettings() {
        settingsOpened += 1
        result.text = "Result: settings \(settingsOpened)"
    }

    @objc private func closeScreen() {
        close()
    }

    @objc private func go() {
        result.text = "Result: go"
    }

    @objc private func tapBehind() {
        result.text = "Result: behind"
    }

    @objc private func choose(_ choice: UIButton) {
        showChoice(choice)
        result.text = "Result: chose \(choice.currentTitle ?? "")"
    }

    private func showChoice(_ chosen: UIButton) {
        for choice in [day, week] {
            let isOn = choice === chosen
            choice.accessibilityValue = isOn ? "On" : "Off"
            choice.accessibilityTraits = isOn ? [.button, .selected] : [.button]
        }
    }

    @objc private func showOverlay() {
        overlay.accessibilityViewIsModal = false
        overlay.isHidden = false
    }

    @objc private func showModalOverlay() {
        overlay.accessibilityViewIsModal = true
        overlay.isHidden = false
    }

    @objc private func hideOverlay() {
        overlay.isHidden = true
        result.text = "Result: overlay closed"
    }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        return 1
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        return collectionView.dequeueReusableCell(withReuseIdentifier: "partial", for: indexPath)
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return rows.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "row", for: indexPath)
        var content = cell.defaultContentConfiguration()
        content.text = rows[indexPath.row]
        content.secondaryText = "Detail \(indexPath.row + 1)"
        cell.contentConfiguration = content
        cell.accessoryType = .disclosureIndicator
        cell.accessibilityIdentifier = "sample.uikit.row.\(indexPath.row + 1)"
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        result.text = "Result: selected \(rows[indexPath.row])"
    }

    func textField(_ field: UITextField, shouldChangeCharactersIn range: NSRange, replacementString string: String) -> Bool {
        currentQuery = ((field.text ?? "") as NSString).replacingCharacters(in: range, with: string)
        query.text = "Query: \(currentQuery)"
        return true
    }

    func textFieldShouldReturn(_ field: UITextField) -> Bool {
        result.text = "Result: searched \(currentQuery)"
        field.resignFirstResponder()
        return false
    }

    func searchBarSearchButtonClicked(_ searchBar: UISearchBar) {
        result.text = "Result: bar searched \(searchBar.text ?? "")"
        searchBar.resignFirstResponder()
    }
}

/// A tab bar with a list whose header pulses without end, as a "live" dot of an app does. The dot is a UIView animation
/// that repeats, started whenever the dot comes on screen: after a tab switch it runs again, and XCUITest waited for it
/// to end before every touch of the system runner, a minute each (#75).
struct TabsScreen: UIViewControllerRepresentable {
    let close: () -> Void

    func makeUIViewController(context: Context) -> UITabBarController {
        let tabs = UITabBarController()
        let live = UINavigationController(rootViewController: LiveViewController(close: close))
        live.tabBarItem = UITabBarItem(title: "Live", image: UIImage(systemName: "dot.radiowaves.left.and.right"), tag: 0)
        live.tabBarItem.accessibilityIdentifier = "sample.tabs.live"
        let other = UINavigationController(rootViewController: OtherViewController(close: close))
        other.tabBarItem = UITabBarItem(title: "Other", image: UIImage(systemName: "square.grid.2x2"), tag: 1)
        other.tabBarItem.accessibilityIdentifier = "sample.tabs.other"
        tabs.viewControllers = [live, other]
        return tabs
    }

    func updateUIViewController(_ controller: UITabBarController, context: Context) {}
}

/// Pulses without end from the moment it is in a window, with UIView.animate as apps do.
final class PulsingDot: UIView {
    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil else { return }
        layer.removeAllAnimations()
        transform = CGAffineTransform(scaleX: 0.45, y: 0.45)
        UIView.animate(withDuration: 0.8, delay: 0, options: [.repeat, .autoreverse, .curveEaseInOut]) {
            self.transform = .identity
        }
    }
}

final class LiveViewController: UITableViewController {
    private let close: () -> Void

    init(close: @escaping () -> Void) {
        self.close = close
        super.init(style: .plain)
    }

    required init?(coder: NSCoder) {
        return nil
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Live"
        let done = UIBarButtonItem(title: "Close", style: .done, target: self, action: #selector(closeScreen))
        done.accessibilityIdentifier = "sample.tabs.close"
        navigationItem.leftBarButtonItem = done
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "row")
        tableView.accessibilityIdentifier = "sample.tabs.list"
        let header = UIView(frame: CGRect(x: 0, y: 0, width: 320, height: 44))
        let dot = PulsingDot(frame: CGRect(x: 16, y: 14, width: 16, height: 16))
        dot.backgroundColor = .systemRed
        dot.layer.cornerRadius = 8
        let label = UILabel(frame: CGRect(x: 44, y: 0, width: 260, height: 44))
        label.text = "Live now"
        label.accessibilityIdentifier = "sample.tabs.livenow"
        header.addSubview(dot)
        header.addSubview(label)
        tableView.tableHeaderView = header
    }

    @objc private func closeScreen() {
        close()
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return 60
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "row", for: indexPath)
        var content = cell.defaultContentConfiguration()
        content.text = "Live row \(indexPath.row + 1)"
        cell.contentConfiguration = content
        return cell
    }
}

final class OtherViewController: UIViewController {
    private let close: () -> Void

    init(close: @escaping () -> Void) {
        self.close = close
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        return nil
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        title = "Other"
        let shown = UILabel()
        shown.text = "Other tab"
        shown.accessibilityIdentifier = "sample.tabs.othertab"
        shown.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(shown)
        NSLayoutConstraint.activate([
            shown.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            shown.centerYAnchor.constraint(equalTo: view.centerYAnchor),
        ])
    }
}

struct ContentView: View {
    @StateObject private var location = LocationAsker()
    @State private var name = ""
    @State private var greeting = ""
    @State private var password = ""
    @State private var time = Date()
    @State private var gesture = "none"
    @State private var network = "none"
    @State private var startup = "none"
    /// How far the list is scrolled, in points: the end-to-end tests compare what a drag and a swipe moved
    @State private var scrolled = 0
    @State private var controlsShown = false
    @State private var uikitShown = false
    @State private var tabsShown = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Both fields share a row, so the rows below keep their place
            HStack {
                // Return on the keyboard greets, as the button does
                TextField("Name", text: $name)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("sample.name")
                    .onSubmit { greeting = "Hello \(name)" }
                SecureField("Password", text: $password)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("sample.password")
            }
            HStack(spacing: 16) {
                Button("Greet") { greeting = "Hello \(name)" }
                    .accessibilityIdentifier("sample.greet")
                // The controls of the role check: it compares what the agent and the system runner call them
                Button("Controls") { controlsShown = true }
                    .accessibilityIdentifier("sample.controls")
                // A tab bar over a list that pulses without end
                Button("Tabs") { tabsShown = true }
                    .accessibilityIdentifier("sample.tabs")
                // A password is never readable in the tree: the app tells how long it is, which a test can check
                Text("Password: \(password.count)")
                    .accessibilityIdentifier("sample.password.length")
            }
            Text(greeting)
                .accessibilityIdentifier("sample.greeting")
            // Far from the date picker below: its wheel reaches over the rows above it and takes their touches
            HStack(spacing: 16) {
                Button("Location") { location.ask() }
                    .accessibilityIdentifier("sample.permission")
                Text("Location: \(location.status)")
                    .accessibilityIdentifier("sample.permission.result")
                // A screen of UIKit views, which the agent reads differently from SwiftUI's
                Button("UIKit") { uikitShown = true }
                    .accessibilityIdentifier("sample.uikit")
            }
            Text("Gesture target")
                .padding(8)
                .contentShape(Rectangle())
                .onTapGesture(count: 2) { gesture = "double tap" }
                .onTapGesture { gesture = "tap" }
                .onLongPressGesture { gesture = "long press" }
                .accessibilityIdentifier("sample.gesture")
            // The scroll offset next to the gesture result, so the list keeps its place
            HStack(spacing: 16) {
                Text("Gesture: \(gesture)")
                    .accessibilityIdentifier("sample.gesture.result")
                Text("Scroll: \(scrolled)")
                    .accessibilityIdentifier("sample.list.offset")
            }
            // A host that does not exist: the text comes from a mock of the end-to-end tests, or it is an error
            HStack {
                Button("Fetch") { Task { network = await load("greeting") } }
                    .accessibilityIdentifier("sample.net.fetch")
                Text("Network: \(network)")
                    .accessibilityIdentifier("sample.net.result")
                Text("Startup: \(startup)")
                    .accessibilityIdentifier("sample.net.startup")
            }
            DatePicker("", selection: $time, displayedComponents: [.hourAndMinute])
                .datePickerStyle(.wheel)
                .labelsHidden()
                .frame(height: 100)
                .accessibilityIdentifier("sample.time")
            Text(time.formatted(date: .omitted, time: .shortened))
                .accessibilityIdentifier("sample.timeLabel")
            ScrollView {
                LazyVStack(alignment: .leading) {
                    ForEach(1...60, id: \.self) { index in
                        Text("Row \(index)").accessibilityIdentifier("sample.row.\(index)")
                    }
                }
                .background(
                    GeometryReader { proxy in
                        Color.clear.preference(key: ScrollOffsetKey.self, value: -proxy.frame(in: .named("sample.list")).minY)
                    }
                )
            }
            .coordinateSpace(name: "sample.list")
            .onPreferenceChange(ScrollOffsetKey.self) { scrolled = Int($0.rounded()) }
            .readScrollOffset(into: $scrolled)
            .accessibilityIdentifier("sample.list")
        }
        .padding()
        .sheet(isPresented: $controlsShown) { ControlsView() }
        .sheet(isPresented: $uikitShown) { UIKitScreen { uikitShown = false } }
        .fullScreenCover(isPresented: $tabsShown) { TabsScreen { tabsShown = false }.ignoresSafeArea() }
        // The first request is made while the app starts, so the tests can mock what an app asks for at startup
        .task { startup = await load("startup") }
    }

    private func load(_ path: String) async -> String {
        guard let url = URL(string: "https://api.gekko.invalid/v1/\(path)") else { return "error" }
        do {
            let (data, response) = try await URLSession.shared.data(from: url)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            return "\(status) \(String(decoding: data, as: UTF8.self))"
        } catch {
            return "error"
        }
    }
}
#endif
