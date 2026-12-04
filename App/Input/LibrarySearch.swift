import UIKit

/// Receives directional focus from UIKit before returning it to the web page.
private final class SearchFocusHandoff: UIView {
    var enabled = false
    var changed: ((Bool) -> Void)?
    var leaveSideways: ((String) -> Void)?
    var reached: (() -> Void)?
    override var canBecomeFocused: Bool { enabled }

    override func didUpdateFocus(in context: UIFocusUpdateContext,
                                 with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator)
        if context.nextFocusedItem === self {
            changed?(true)
            reached?()
        } else if context.previouslyFocusedItem === self {
            changed?(false)
        }
    }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        if let leaveSideways {
            if presses.contains(where: { $0.type == .leftArrow }) {
                leaveSideways("ArrowLeft")
                return
            }
            if presses.contains(where: { $0.type == .rightArrow }) {
                leaveSideways("ArrowRight")
                return
            }
        }
        super.pressesBegan(presses, with: event)
    }
}

/// Uses the tvOS search interface for entry and dictation. The web page owns the results.
final class LibrarySearch: UISearchContainerViewController, UISearchResultsUpdating,
    UISearchBarDelegate, UISearchControllerDelegate {
    private let onChange: (String) -> Void
    private let onClose: (Bool, Bool, String?) -> Void
    private let handoff = SearchFocusHandoff()
    private let tabsHandoff = SearchFocusHandoff()
    private var readyQuery: String?
    private var lastText: String
    private var closed = false
    private var opened = false

    init(text: String, prompt: String, dark: Bool, topInset: CGFloat = 0,
         onChange: @escaping (String) -> Void,
         onTabFocus: @escaping (Bool) -> Void = { _ in },
         onClose: @escaping (Bool, Bool, String?) -> Void) {
        lastText = text
        self.onChange = onChange
        self.onClose = onClose

        let results = UIViewController()
        results.view.backgroundColor = .clear
        let target = handoff
        target.isAccessibilityElement = true
        target.accessibilityLabel = NSLocalizedString("Search results", comment: "Apple TV search focus")
        target.translatesAutoresizingMaskIntoConstraints = false
        results.view.addSubview(target)
        NSLayoutConstraint.activate([
            target.leadingAnchor.constraint(equalTo: results.view.leadingAnchor),
            target.trailingAnchor.constraint(equalTo: results.view.trailingAnchor),
            target.topAnchor.constraint(equalTo: results.view.safeAreaLayoutGuide.topAnchor),
            target.bottomAnchor.constraint(equalTo: results.view.safeAreaLayoutGuide.bottomAnchor),
        ])
        let search = UISearchController(searchResultsController: results)
        search.overrideUserInterfaceStyle = dark ? .dark : .light
        results.overrideUserInterfaceStyle = search.overrideUserInterfaceStyle
        search.searchBar.overrideUserInterfaceStyle = search.overrideUserInterfaceStyle
        search.searchBar.keyboardAppearance = dark ? .dark : .light
        search.obscuresBackgroundDuringPresentation = false
        search.hidesNavigationBarDuringPresentation = false
        search.searchBar.text = text
        search.searchBar.placeholder = prompt
        search.additionalSafeAreaInsets.top = topInset
        if topInset > 0 {
            let tabsTarget = tabsHandoff
            tabsTarget.isAccessibilityElement = true
            tabsTarget.accessibilityLabel = NSLocalizedString("Search", comment: "Apple TV Search tab")
            tabsTarget.translatesAutoresizingMaskIntoConstraints = false
            search.view.addSubview(tabsTarget)
            NSLayoutConstraint.activate([
                tabsTarget.leadingAnchor.constraint(equalTo: search.view.leadingAnchor),
                tabsTarget.trailingAnchor.constraint(equalTo: search.view.trailingAnchor),
                tabsTarget.topAnchor.constraint(equalTo: search.view.topAnchor),
                tabsTarget.heightAnchor.constraint(equalToConstant: topInset),
            ])
        }
        super.init(searchController: search)
        modalPresentationStyle = .overFullScreen
        overrideUserInterfaceStyle = dark ? .dark : .light
        search.searchResultsUpdater = self
        search.searchBar.delegate = self
        search.delegate = self
        handoff.reached = { [weak self] in self?.finish(submit: false, moveToResults: true) }
        tabsHandoff.changed = onTabFocus
        tabsHandoff.leaveSideways = { [weak self] direction in
            self?.finish(submit: false, tabDirection: direction)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not from a storyboard") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !opened else { return }
        opened = true
        // Activate once after the container's initial focus update. Asking the bar
        // to become first responder as well can replace the focused keyboard.
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.closed, self.view.window != nil else { return }
            self.searchController.isActive = true
            self.tabsHandoff.enabled = true
        }
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        if isBeingDismissed { finish(submit: false) }
    }

    func updateSearchResults(for searchController: UISearchController) {
        let text = searchController.searchBar.text ?? ""
        guard !closed else { return }
        handoff.enabled = readyQuery == text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text != lastText else { return }
        lastText = text
        onChange(text)
    }

    func updateResultReadiness(query: String, ready: Bool) {
        guard !closed, query == lastText.trimmingCharacters(in: .whitespacesAndNewlines) else { return }
        readyQuery = ready ? query : nil
        handoff.enabled = ready
    }

    func searchBarSearchButtonClicked(_ searchBar: UISearchBar) {
        finish(submit: true)
    }

    func didDismissSearchController(_ searchController: UISearchController) {
        finish(submit: false)
    }

    private func finish(submit: Bool, moveToResults: Bool = false, tabDirection: String? = nil) {
        guard !closed else { return }
        updateSearchResults(for: searchController)
        closed = true
        // UIKit can call the delegate while focus is moving off the keyboard.
        DispatchQueue.main.async { [self] in
            if let presenter = presentingViewController, !isBeingDismissed {
                presenter.dismiss(animated: !moveToResults && tabDirection == nil) { [onClose] in onClose(submit, moveToResults, tabDirection) }
            } else {
                onClose(submit, moveToResults, tabDirection)
            }
        }
    }
}
