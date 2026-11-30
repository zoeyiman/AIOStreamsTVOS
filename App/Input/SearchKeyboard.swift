import UIKit

/**
 * What the page's background looks like as the keyboard opens, so the box
 * behind the keys is drawn the same rather than black: the theme's colour,
 * and the artwork wash over it when the page shows one. Solid either way, so
 * the page's rows and text don't show through the keys.
 */
struct KeyboardLook {
    var colour: UIColor = .black
    var wash: UIImage?

    init() {}

    /// From the page: a CSS colour as `getComputedStyle` gives it, and a data URL of the wash.
    init(background: String?, wash: String?) {
        if let background, let colour = Self.colour(background) { self.colour = colour }
        if let wash, let comma = wash.firstIndex(of: ","), wash.hasPrefix("data:image/"),
           let data = Data(base64Encoded: String(wash[wash.index(after: comma)...])) {
            self.wash = UIImage(data: data)
        }
    }

    /// `rgb(r, g, b)` or `rgba(r, g, b, a)`, drawn opaque: the page's own background is.
    private static func colour(_ css: String) -> UIColor? {
        guard let open = css.firstIndex(of: "("), let close = css.lastIndex(of: ")"), open < close else { return nil }
        let parts = css[css.index(after: open)..<close]
            .split(whereSeparator: { $0 == "," || $0 == " " || $0 == "/" })
            .compactMap { Double($0) }
        guard parts.count >= 3, css.hasPrefix("rgb") else { return nil }
        return UIColor(red: parts[0] / 255, green: parts[1] / 255, blue: parts[2] / 255, alpha: 1)
    }

    /// The wash as the page draws it, over the whole screen: stretched to cover, as `object-cover` does.
    func washView() -> UIImageView? {
        guard let wash else { return nil }
        let view = UIImageView(image: wash)
        view.contentMode = .scaleAspectFill
        view.clipsToBounds = true
        view.isUserInteractionEnabled = false
        return view
    }
}

/**
 * tvOS's own search keyboard, shown over the page for the page's text fields
 * that perform a search. Each change goes straight into the page's field, so
 * a search's results update while typing. Menu, or moving off the keyboard,
 * closes it and hands the remote back to the page; the return key, where the
 * keyboard has one, closes it and sends the field's form.
 */
final class SearchKeyboard: NSObject, UISearchResultsUpdating, UISearchBarDelegate {
    /// What to present.
    let controller: UIViewController
    private let search: UISearchController
    private var text: String
    private var submitted = false
    private var closed = false
    private let onChange: (String) -> Void
    private let onClose: (_ submit: Bool) -> Void

    init(
        text: String,
        prompt: String,
        look: KeyboardLook = KeyboardLook(),
        keyboardType: UIKeyboardType,
        onResultsFrame: @escaping (CGRect) -> Void,
        onChange: @escaping (String) -> Void,
        onClose: @escaping (_ submit: Bool) -> Void
    ) {
        self.text = text
        self.onChange = onChange
        self.onClose = onClose
        let below = BelowKeyboard()
        search = UISearchController(searchResultsController: below)
        let container = Container(searchController: search)
        container.look = look
        controller = container
        super.init()

        search.searchResultsUpdater = self
        search.obscuresBackgroundDuringPresentation = false
        let bar = search.searchBar
        bar.delegate = self
        bar.text = text
        bar.placeholder = prompt
        bar.keyboardType = keyboardType
        bar.returnKeyType = .search
        bar.autocorrectionType = .no
        bar.autocapitalizationType = .none

        container.modalPresentationStyle = .overFullScreen
        container.modalTransitionStyle = .crossDissolve
        container.view.backgroundColor = .clear
        search.view.backgroundColor = .clear
        below.leave = { [weak container] in container?.dismiss(animated: true) }
        below.moved = { [weak container] in container?.view.setNeedsLayout() }
        container.disappeared = { [weak self] in self?.close() }
        container.resultsFrameChanged = onResultsFrame
    }

    // MARK: UISearchResultsUpdating

    func updateSearchResults(for searchController: UISearchController) {
        let now = searchController.searchBar.text ?? ""
        guard now != text else { return }
        text = now
        onChange(now)
    }

    // MARK: UISearchBarDelegate

    /// A keyboard's return key, where there is one.
    func searchBarSearchButtonClicked(_ searchBar: UISearchBar) {
        submitted = true
        controller.dismiss(animated: true)
    }

    private func close() {
        guard !closed else { return }
        closed = true
        onClose(submitted)
    }
}

/**
 * Reports when it goes, however it was closed: Menu, moving off the keyboard,
 * or return. Draws a solid backdrop behind the keyboard in the page's own
 * background (`KeyboardLook`), so the page doesn't show through its keys; the
 * page still shows where tvOS puts the results.
 * With the linear keyboard that's below it; with the grid keyboard (Settings →
 * General → Keyboard), beside it, and the backdrop then covers the keyboard's
 * column down the whole screen as well as the strip above.
 */
private final class Container: UISearchContainerViewController {
    var disappeared: () -> Void = {}
    var resultsFrameChanged: (CGRect) -> Void = { _ in }
    private var lastResultsFrame: CGRect?
    private let backdrop = UIView()
    private let cutOut = CAShapeLayer()
    /// The page's background as it opened, which the backdrop is drawn in. Set before the view loads.
    var look = KeyboardLook()

    override func viewDidLoad() {
        super.viewDidLoad()
        // The page's own colour, and its artwork wash where it shows one; black without either.
        backdrop.backgroundColor = look.colour
        if let wash = look.washView() {
            wash.frame = backdrop.bounds
            wash.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            backdrop.addSubview(wash)
        }
        backdrop.isUserInteractionEnabled = false
        cutOut.fillRule = .evenOdd
        view.insertSubview(backdrop, at: 0)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        view.sendSubviewToBack(backdrop)
        backdrop.frame = view.bounds
        // The whole screen, less the results' space once tvOS shows it, wherever it puts it.
        guard let below = searchController.searchResultsController?.view, below.window != nil,
              !below.isHidden, below.alpha > 0 else {
            backdrop.layer.mask = nil
            return
        }
        let results = below.convert(below.bounds, to: view).intersection(view.bounds)
        // Nothing left to show the keyboard over: leave the screen covered.
        guard !results.isNull, !results.isEmpty, results != view.bounds else {
            backdrop.layer.mask = nil
            return
        }
        let path = UIBezierPath(rect: view.bounds)
        path.append(UIBezierPath(rect: results))
        cutOut.frame = view.bounds
        cutOut.path = path.cgPath
        backdrop.layer.mask = cutOut
        let frame = CGRect(
            x: results.minX / view.bounds.width,
            y: results.minY / view.bounds.height,
            width: results.width / view.bounds.width,
            height: results.height / view.bounds.height
        )
        if frame != lastResultsFrame {
            lastResultsFrame = frame
            resultsFrameChanged(frame)
        }
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        disappeared()
    }
}

/**
 * The space below the keyboard: see-through, so the page's results show,
 * and one focus target across it. Moving down onto it leaves the keyboard
 * for the page, as moving to the results does in tvOS's own search.
 */
private final class BelowKeyboard: UIViewController {
    var leave: () -> Void = {}
    private let trap = FocusTrap()

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        trap.frame = view.bounds
        trap.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        trap.reached = { [weak self] in self?.leave() }
        view.addSubview(trap)
    }

    /// Where it sits changed, so the backdrop above it follows.
    var moved: () -> Void = {}

    private var placed: CGRect?

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        // Only when it really moved, so the two layouts can't keep starting each other.
        let now = view.convert(view.bounds, to: nil)
        guard now != placed else { return }
        placed = now
        moved()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        placed = nil
        moved()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        moved()
        // Only once the keyboard has taken focus, so it can't land here as the keyboard opens.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.trap.armed = true }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        trap.armed = false
    }
}

private final class FocusTrap: UIView {
    var reached: () -> Void = {}
    var armed = false

    override var canBecomeFocused: Bool { armed }

    override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator)
        if context.nextFocusedView === self { reached() }
    }
}
