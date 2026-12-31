import UIKit

/// The bar above the keyboard: one small pill that floats over the page. It has a "+" with everything that can be added,
/// the person's templates if there are any, and the few styles used most. While a "/" word is being typed
/// it shows the matching slash commands in place of the templates and the styles.
final class FormatBar: UIInputView {
    var onCommand: (FormatCommand) -> Void = { _ in }
    var onSlash: (SlashCommand) -> Void = { _ in }
    var onTemplate: (UUID) -> Void = { _ in }
    var onDismissKeyboard: () -> Void = {}

    private static let pillHeight: CGFloat = 44
    /// Room for the pill, with a little space above it and between it and the keyboard.
    private static let height: CGFloat = 56

    private let pill = FormatBar.makePill()
    private let scrollView = UIScrollView()
    private let stack = UIStackView()
    /// What stays put at the left: "+", then the templates.
    private let leadingStack = UIStackView()
    private lazy var templatesButton = makeTemplatesButton()
    private var templateItems: [TemplateItem] = []
    private var formatViews: [UIView] = []
    private var showingSlash = false

    init() {
        // The default style draws nothing behind the pill, so the page shows around it.
        super.init(frame: CGRect(x: 0, y: 0, width: 320, height: Self.height), inputViewStyle: .default)
        backgroundColor = .clear
        allowsSelfSizing = true
        translatesAutoresizingMaskIntoConstraints = false
        heightAnchor.constraint(equalToConstant: Self.height).isActive = true
        build()
        setContent(formatViews)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    /// Only the pill takes taps. The space around it is the page.
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        pill.frame.contains(point)
    }

    // MARK: Layout

    /// Glass that gives a little under a finger, from iOS 26. Before that, a raised piece of paper.
    private static func makePill() -> UIVisualEffectView {
        if #available(iOS 26.0, *) {
            let glass = UIGlassEffect(style: .regular)
            glass.isInteractive = true
            glass.tintColor = Palette.surfaceRaised.uiColor.withAlphaComponent(0.6)
            let view = UIVisualEffectView(effect: glass)
            view.cornerConfiguration = .capsule()
            return view
        }
        let view = UIVisualEffectView(effect: nil)
        view.contentView.backgroundColor = Palette.surfaceRaised.uiColor
        view.layer.cornerRadius = pillHeight / 2
        view.clipsToBounds = true
        return view
    }

    private func build() {
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        stack.axis = .horizontal
        stack.alignment = .center
        stack.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(stack)

        leadingStack.axis = .horizontal
        leadingStack.alignment = .center
        leadingStack.addArrangedSubview(addButton())
        let dismiss = iconButton("keyboard.chevron.compact.down", "Hide keyboard", color: Palette.inkSecondary.uiColor)
        dismiss.addAction(UIAction { [weak self] _ in self?.onDismissKeyboard() }, for: .primaryActionTriggered)

        pill.translatesAutoresizingMaskIntoConstraints = false
        addSubview(pill)
        let content = pill.contentView
        for view in [leadingStack, scrollView, dismiss] {
            view.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(view)
        }
        // As wide as the screen allows, and no wider than the text on an iPad.
        let fill = pill.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14)
        fill.priority = .defaultHigh
        NSLayoutConstraint.activate([
            fill,
            pill.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 14),
            pill.widthAnchor.constraint(lessThanOrEqualToConstant: Theme.readingWidth),
            pill.centerXAnchor.constraint(equalTo: centerXAnchor),
            pill.topAnchor.constraint(equalTo: topAnchor, constant: 4),
            pill.heightAnchor.constraint(equalToConstant: Self.pillHeight),
            leadingStack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 4),
            leadingStack.centerYAnchor.constraint(equalTo: content.centerYAnchor),
            dismiss.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -4),
            dismiss.centerYAnchor.constraint(equalTo: content.centerYAnchor),
            scrollView.leadingAnchor.constraint(equalTo: leadingStack.trailingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: dismiss.leadingAnchor),
            scrollView.topAnchor.constraint(equalTo: content.topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor),
            stack.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor),
            stack.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor),
            stack.heightAnchor.constraint(equalTo: scrollView.frameLayoutGuide.heightAnchor),
        ])

        formatViews = [
            symbolButton("bold", "Bold", .bold),
            symbolButton("italic", "Italic", .italic),
            symbolButton("highlighter", "Highlight", .highlight),
            symbolButton("list.bullet", "Bulleted list", .bullet),
            symbolButton("checklist", "Checklist", .checklist),
            symbolButton("increase.indent", "Indent", .indent),
            symbolButton("decrease.indent", "Outdent", .outdent),
        ]
    }

    private func setContent(_ views: [UIView]) {
        for view in stack.arrangedSubviews {
            stack.removeArrangedSubview(view)
            view.removeFromSuperview()
        }
        for view in views {
            stack.addArrangedSubview(view)
        }
        scrollView.setContentOffset(.zero, animated: false)
    }

    // MARK: Buttons

    /// The light weight the rest of the app's icons use, so the bar sits with the serif type.
    private static let symbolConfiguration = UIImage.SymbolConfiguration(pointSize: 17, weight: .light)

    /// 44 points each way, so a finger can find it.
    private func iconButton(_ symbol: String, _ label: String, color: UIColor = Palette.ink.uiColor) -> UIButton {
        var configuration = UIButton.Configuration.plain()
        configuration.image = UIImage(systemName: symbol)
        configuration.preferredSymbolConfigurationForImage = Self.symbolConfiguration
        configuration.baseForegroundColor = color
        configuration.contentInsets = .zero
        let button = UIButton(configuration: configuration)
        button.accessibilityLabel = label
        NSLayoutConstraint.activate([
            button.widthAnchor.constraint(equalToConstant: 44),
            button.heightAnchor.constraint(equalToConstant: 44),
        ])
        return button
    }

    private func symbolButton(_ symbol: String, _ label: String, _ command: FormatCommand) -> UIButton {
        let button = iconButton(symbol, label)
        button.addAction(UIAction { [weak self] _ in self?.onCommand(command) }, for: .primaryActionTriggered)
        return button
    }

    /// Everything that isn't in the pill itself.
    private func addButton() -> UIButton {
        func item(_ title: String, _ symbol: String?, _ command: FormatCommand) -> UIAction {
            UIAction(title: title, image: symbol.flatMap { UIImage(systemName: $0) }) { [weak self] _ in
                self?.onCommand(command)
            }
        }
        let heading = UIMenu(title: "Heading", image: UIImage(systemName: "textformat.size"), children: [
            item("Heading 1", nil, .heading(1)), item("Heading 2", nil, .heading(2)),
            item("Heading 3", nil, .heading(3)), item("Body Text", nil, .heading(0)),
        ])
        // Empty stars, out of a number chosen here. On a line that has stars already, it changes how many there are.
        let rating = UIMenu(title: "Rating", image: UIImage(systemName: "star"), children: StarRating.totals.map {
            item("Out of \($0)", nil, .rating(total: $0))
        })
        let button = iconButton("plus", "Add")
        button.menu = UIMenu(children: [
            UIMenu(options: .displayInline, children: [
                heading, rating, item("Section", "minus.rectangle", .section), item("Divider", "minus", .divider),
            ]),
            UIMenu(options: .displayInline, children: [
                item("Numbered List", "list.number", .numbered), item("Quote", "text.quote", .quote),
                item("Link", "link", .link), item("Strikethrough", "strikethrough", .strike),
            ]),
        ])
        button.showsMenuAsPrimaryAction = true
        return button
    }

    // MARK: Templates

    /// All the bar needs to know about a template. Its text is looked up when it is chosen.
    private struct TemplateItem: Equatable {
        let id: UUID
        let name: String
    }

    private func makeTemplatesButton() -> UIButton {
        let button = iconButton("doc.text", "Add Template")
        button.showsMenuAsPrimaryAction = true
        return button
    }

    /// Lists these templates under their button, in this order. With none, there is no button.
    /// Called on every update of the page, so it does nothing unless the list has changed.
    func showTemplates(_ templates: [EntryTemplate]) {
        let items = templates.map { TemplateItem(id: $0.id, name: $0.name) }
        guard items != templateItems else { return }
        templateItems = items
        templatesButton.menu = UIMenu(title: "Add Template", children: items.map { item in
            UIAction(title: item.name) { [weak self] _ in self?.onTemplate(item.id) }
        })
        placeTemplatesButton()
    }

    /// There is no button while a "/" word is being typed: a template chosen then would leave the word in the text.
    /// It is taken out rather than hidden, so its fixed width doesn't fight the stack's own way of hiding it.
    private func placeTemplatesButton() {
        if templateItems.isEmpty || showingSlash {
            templatesButton.removeFromSuperview()
        } else if templatesButton.superview == nil {
            leadingStack.addArrangedSubview(templatesButton)
        }
    }

    // MARK: Slash commands

    /// Shows the commands that match what is being typed, or the formatting buttons again when there are none.
    func showSlashSuggestions(_ commands: [SlashCommand]) {
        if commands.isEmpty {
            guard showingSlash else { return }
            showingSlash = false
            placeTemplatesButton()
            setContent(formatViews)
            return
        }
        showingSlash = true
        placeTemplatesButton()
        let buttons: [UIView] = commands.prefix(14).map { command in
            var configuration = UIButton.Configuration.plain()
            configuration.title = command.title
            configuration.baseForegroundColor = Palette.ink.uiColor
            configuration.contentInsets = NSDirectionalEdgeInsets(top: 12, leading: 12, bottom: 12, trailing: 12)
            let button = UIButton(configuration: configuration, primaryAction: UIAction { [weak self] _ in
                self?.onSlash(command)
            })
            button.accessibilityLabel = "\(command.title), slash \(command.rawValue)"
            return button
        }
        setContent(buttons)
    }
}
