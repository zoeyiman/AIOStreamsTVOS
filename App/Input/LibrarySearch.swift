import UIKit

/// The web results are visible behind this view. Receiving focus here hands it to them.
private final class SearchResultsHandoff: UIView {
    var enabled = false
    var reached: (() -> Void)?
    override var canBecomeFocused: Bool { enabled }

    override func didUpdateFocus(in context: UIFocusUpdateContext,
                                 with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator)
        if context.nextFocusedItem === self { reached?() }
    }
}

/// Uses the tvOS search interface for entry and dictation. The web page owns the results.
final class LibrarySearch: UISearchContainerViewController, UISearchResultsUpdating,
    UISearchBarDelegate, UISearchControllerDelegate {
    private let onChange: (String) -> Void
    private let onClose: (Bool, Bool) -> Void
    private let handoff = SearchResultsHandoff()
    private var lastText: String
    private var closed = false
    private var opened = false

    init(text: String, prompt: String, dark: Bool, topInset: CGFloat = 0,
         onChange: @escaping (String) -> Void,
         onClose: @escaping (Bool, Bool) -> Void) {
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
        super.init(searchController: search)
        modalPresentationStyle = .overFullScreen
        overrideUserInterfaceStyle = dark ? .dark : .light
        search.searchResultsUpdater = self
        search.searchBar.delegate = self
        search.delegate = self
        handoff.enabled = text.trimmingCharacters(in: .whitespacesAndNewlines).count >= 2
        handoff.reached = { [weak self] in self?.finish(submit: false, moveToResults: true) }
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
        }
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        if isBeingDismissed { finish(submit: false) }
    }

    func updateSearchResults(for searchController: UISearchController) {
        let text = searchController.searchBar.text ?? ""
        guard !closed else { return }
        handoff.enabled = text.trimmingCharacters(in: .whitespacesAndNewlines).count >= 2
        guard text != lastText else { return }
        lastText = text
        onChange(text)
    }

    func searchBarSearchButtonClicked(_ searchBar: UISearchBar) {
        finish(submit: true)
    }

    func didDismissSearchController(_ searchController: UISearchController) {
        finish(submit: false)
    }

    private func finish(submit: Bool, moveToResults: Bool = false) {
        guard !closed else { return }
        updateSearchResults(for: searchController)
        closed = true
        // UIKit can call the delegate while focus is moving off the keyboard.
        DispatchQueue.main.async { [self] in
            if let presenter = presentingViewController, !isBeingDismissed {
                presenter.dismiss(animated: true) { [onClose] in onClose(submit, moveToResults) }
            } else {
                onClose(submit, moveToResults)
            }
        }
    }
}
