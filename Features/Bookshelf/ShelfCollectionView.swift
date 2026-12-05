//
//  ShelfCollectionView.swift
//  Hoshi Reader
//
//  Copyright © 2026 Manhhao.
//  SPDX-License-Identifier: GPL-3.0-or-later
//

import SwiftUI
import UIKit

struct ShelfCollectionView: UIViewControllerRepresentable {
    @Environment(UserConfig.self) private var userConfig
    var viewModel: BookshelfViewModel
    var fold: ShelfFold?
    var onRefresh: (() async -> Void)?
    var onSelect: (BookMetadata) -> Void
    var onMatch: (BookMetadata) -> Void
    var onSelectingChange: (Bool) -> Void
    
    func makeUIViewController(context: Context) -> UINavigationController {
        let controller = ShelfCollectionViewController(viewModel: viewModel, userConfig: userConfig)
        controller.title = String(localized: "Books")
        let navigation = UINavigationController(rootViewController: controller)
        navigation.navigationBar.prefersLargeTitles = true
        return navigation
    }
    
    func updateUIViewController(_ navigation: UINavigationController, context: Context) {
        let controller = navigation.viewControllers[0] as! ShelfCollectionViewController
        controller.onSelect = onSelect
        controller.onMatch = onMatch
        controller.onSelectingChange = onSelectingChange
        controller.onRefresh = onRefresh
        
        let foldChanged = controller.fold != fold
        for case let shelf as ShelfCollectionViewController in navigation.viewControllers {
            shelf.fold = fold
        }
        
        let all = viewModel.shelfSections(sortedBy: userConfig.bookshelfSortOption, reversed: userConfig.bookshelfSortReversed, showReading: userConfig.bookshelfShowReading, showCompleted: userConfig.bookshelfShowCompleted)
        let sections = all.filter { !$0.books.isEmpty }
        controller.update(sections: sections, showTitle: all.count > 1, isList: userConfig.bookshelfLayout == .list)
        
        if !viewModel.isLoaded {
            controller.emptyConfiguration = UIHostingConfiguration {
                ProgressView()
            }
        } else if sections.isEmpty {
            controller.emptyConfiguration = UIHostingConfiguration {
                ContentUnavailableView {
                    Label("No Books", systemImage: "books.vertical")
                } description: {
                    Text("Import an EPUB using the \(Image(systemName: "plus")) button to start reading.")
                }
            }
        } else {
            controller.emptyConfiguration = nil
        }
        
        if foldChanged {
            context.animate {
                for case let shelf as ShelfCollectionViewController in navigation.viewControllers {
                    shelf.relayout()
                }
            }
        }
    }
}

final class ShelfCollectionViewController: UIViewController, UICollectionViewDelegate, UICollectionViewDragDelegate, UICollectionViewDropDelegate, UISearchResultsUpdating {
    nonisolated private struct Item: Hashable, Sendable {
        let section: String
        let book: UUID
        let compact: Bool
        var shelf: String? = nil
    }
    
    private final class Selection {
        var books = Set<BookMetadata>()
    }
    
    private let viewModel: BookshelfViewModel
    private let userConfig: UserConfig
    private let groupsShelves: Bool
    private var selection = Selection()
    
    var onSelect: (BookMetadata) -> Void = { _ in }
    var onMatch: (BookMetadata) -> Void = { _ in }
    var onSelectingChange: (Bool) -> Void = { _ in }
    var onRefresh: (() async -> Void)? {
        didSet {
            updateRefreshControl()
        }
    }
    var fold: ShelfFold?
    var emptyConfiguration: UIContentConfiguration? {
        didSet {
            collectionView.backgroundView = emptyConfiguration?.makeContentView()
        }
    }
    
    private var sections: [String: ShelfSection] = [:]
    private var source: [ShelfSection] = []
    private var order: [ShelfSection] = []
    private var books: [String: [UUID: BookMetadata]] = [:]
    private var query = ""
    private var appliedQuery = ""
    private var showTitle = true
    private var isList = false
    private var expanded: Set<String> = ["__reading__", "__shelves__"]
    private var width: CGFloat = 0
    private var savedOffset: (width: CGFloat, offset: CGPoint)?
    private var safeInsets = UIEdgeInsets.zero
    
    private var collectionView: UICollectionView!
    private var dataSource: UICollectionViewDiffableDataSource<String, Item>!
    
    private lazy var overflowItems = UIDeferredMenuElement.uncached { [unowned self] completion in
        let select = UIAction(title: String(localized: "Select"), image: UIImage(systemName: "checkmark.circle")) { [unowned self] _ in
            setEditing(true, animated: true)
        }
        if groupsShelves {
            completion([select] + sortActions() + [displayActions()])
        } else {
            let reset = UIAction(title: String(localized: "Reset Order"), image: UIImage(systemName: "arrow.counterclockwise"), attributes: viewModel.shelfOrders[title!] == nil ? .disabled : []) { [unowned self] _ in
                confirm(String(localized: "Reset Order?"), message: String(localized: "This restores the default order on all devices."), actions: [
                    UIAlertAction(title: String(localized: "Reset"), style: .destructive) { [unowned self] _ in
                        viewModel.setShelfOrder(nil, name: title!)
                    }
                ])
            }
            completion([select, UIMenu(options: .displayInline, children: [reset])])
        }
    }
    
    private lazy var importItem: UIBarButtonItem = {
        let item = UIBarButtonItem(primaryAction: UIAction(title: String(localized: "Import"), image: UIImage(systemName: "plus")) { [unowned self] _ in
            viewModel.isImporting = true
        })
        if #available(iOS 26.0, *) {
            item.sharesBackground = false
        }
        if #available(iOS 27.0, *) {
            item.visibilityPriority = .high
        }
        return item
    }()
    private lazy var doneItem = UIBarButtonItem(systemItem: .done, primaryAction: UIAction { [unowned self] _ in
        endSelection(animated: true)
    })
    private lazy var moveItem = UIBarButtonItem(title: String(localized: "Move"), image: UIImage(systemName: "folder"), menu: UIMenu(children: [UIDeferredMenuElement.uncached { [unowned self] completion in
        completion(moveActions(selection.books) { [unowned self] in
            endSelection(animated: true)
        })
    }]))
    private lazy var markItem: UIBarButtonItem = {
        let item = UIBarButtonItem(title: String(localized: "Mark"), image: UIImage(systemName: "checkmark.circle"), menu: UIMenu(children: [UIDeferredMenuElement.uncached { [unowned self] completion in
            completion(markActions(selection.books) { [unowned self] in
                endSelection(animated: true)
            })
        }]))
        item.preferredMenuElementOrder = .fixed
        return item
    }()
    private lazy var deleteItem = UIBarButtonItem(primaryAction: UIAction(title: String(localized: "Delete"), image: UIImage(systemName: "trash")) { [unowned self] _ in
        confirm(String(localized: "Delete \(selection.books.count) book(s)?"), actions: deleteActions(selection.books) { [unowned self] in
            endSelection(animated: true)
        })
    })
    private lazy var selectAllItem = UIBarButtonItem()
    
    private var shelfBooks: Set<BookMetadata> {
        Set(order.flatMap(\.books))
    }
    
    init(viewModel: BookshelfViewModel, userConfig: UserConfig, groupsShelves: Bool = true) {
        self.viewModel = viewModel
        self.userConfig = userConfig
        self.groupsShelves = groupsShelves
        super.init(nibName: nil, bundle: nil)
    }
    
    required init?(coder: NSCoder) {
        fatalError()
    }
    
    override func viewDidLoad() {
        super.viewDidLoad()
        let collectionView = SafeAreaCollectionView(frame: view.bounds, collectionViewLayout: makeLayout())
        collectionView.onSafeAreaChange = { [unowned self] in
            safeAreaInsetsDidChange()
        }
        self.collectionView = collectionView
        collectionView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        collectionView.backgroundColor = .clear
        collectionView.showsVerticalScrollIndicator = false
        collectionView.clipsToBounds = false
        collectionView.alwaysBounceVertical = true
        collectionView.keyboardDismissMode = .onDrag
        collectionView.delegate = self
        view.addSubview(collectionView)
        
        let cell = UICollectionView.CellRegistration<UICollectionViewCell, Item> { [unowned self] cell, _, item in
            configure(cell, item: item)
        }
        let header = UICollectionView.SupplementaryRegistration<ShelfHeaderView>(elementKind: UICollectionView.elementKindSectionHeader) { [unowned self] header, _, indexPath in
            configure(header, id: dataSource.sectionIdentifier(for: indexPath.section)!, animated: false)
        }
        
        dataSource = UICollectionViewDiffableDataSource(collectionView: collectionView) { collectionView, indexPath, item in
            collectionView.dequeueConfiguredReusableCell(using: cell, for: indexPath, item: item)
        }
        dataSource.supplementaryViewProvider = { collectionView, _, indexPath in
            collectionView.dequeueConfiguredReusableSupplementary(using: header, for: indexPath)
        }
        
        if groupsShelves {
            let search = UISearchController()
            search.searchResultsUpdater = self
            search.obscuresBackgroundDuringPresentation = false
            navigationItem.searchController = search
            collectionView.contentInset.top = 6
        }
        
        collectionView.dragDelegate = self
        collectionView.dropDelegate = self
        collectionView.dragInteractionEnabled = true
        dataSource.reorderingHandlers.canReorderItem = { [unowned self] item in
            !groupsShelves || item.shelf != nil
        }
        dataSource.reorderingHandlers.didReorder = { [unowned self] transaction in
            if groupsShelves {
                viewModel.reorderShelves(transaction.finalSnapshot.itemIdentifiers(inSection: "__shelves__").map { sections[$0.shelf!]!.shelf!.name })
            } else {
                viewModel.setShelfOrder(transaction.finalSnapshot.itemIdentifiers.map { books[$0.section]![$0.book]!.folder }, name: title!)
            }
        }
        
        toolbarItems = [moveItem, markItem, .flexibleSpace(), deleteItem]
        navigationItem.leftItemsSupplementBackButton = true
        updateNavigationItems(animated: false)
        updateRefreshControl()
    }
    
    override func setEditing(_ editing: Bool, animated: Bool) {
        super.setEditing(editing, animated: animated)
        onSelectingChange(editing)
        updateNavigationItems(animated: animated)
        if editing {
            expanded.remove("__gdrive__")
        }
        
        applySnapshot(animated: true) { _ in true }
        updateVisibleHeaders()
        updateEditItems()
    }
    
    @available(iOS 26.0, *)
    override func updateProperties() {
        super.updateProperties()
        if #available(iOS 27.1, *), traitCollection.verticalBarEdge != .unspecified {
            navigationItem.navigationBarMinimization.minimizationBehavior = .onScrollDown
            navigationItem.navigationBarMinimization.restorationBehavior = .atScrollEdge
            navigationItem.navigationBarMinimization.safeAreaAdjustment = .disabled
        }
    }
    
    override func viewWillTransition(to size: CGSize, with coordinator: any UIViewControllerTransitionCoordinator) {
        super.viewWillTransition(to: size, with: coordinator)
        if savedOffset == nil {
            savedOffset = (collectionView.bounds.width, collectionView.contentOffset)
        }
        coordinator.animate(alongsideTransition: nil) { [weak self] _ in
            guard let self, let savedOffset, savedOffset.width == collectionView.bounds.width else {
                return
            }
            
            collectionView.layoutIfNeeded()
            collectionView.contentOffset = savedOffset.offset
            self.savedOffset = nil
        }
    }
    
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        if isEditing {
            applySnapshot(animated: false) { _ in true }
            updateEditItems()
        }
    }
    
    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        let root = navigationController!.viewControllers[0]
        if isMovingFromParent {
            if isEditing && !root.isEditing {
                root.setEditing(true, animated: animated)
            }
        } else if navigationController!.topViewController === self {
            endSelection(animated: false)
        }
    }
    
    private func endSelection(animated: Bool) {
        selection.books = []
        for controller in navigationController!.viewControllers where controller.isEditing {
            controller.setEditing(false, animated: animated)
        }
    }
    
    private func toggleSelectAll() {
        let books = shelfBooks
        if books.isSubset(of: selection.books) {
            selection.books.subtract(books)
        } else {
            selection.books.formUnion(books)
        }
        
        applySnapshot(animated: false) { _ in true }
        updateEditItems()
    }
    
    private func safeAreaInsetsDidChange() {
        let insets = collectionView.safeAreaInsets
        guard insets.left != safeInsets.left || insets.right != safeInsets.right else {
            return
        }
        
        safeInsets = insets
        collectionView.collectionViewLayout.invalidateLayout()
        applySnapshot(animated: false)
    }
    
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        if collectionView.bounds.width != width {
            width = collectionView.bounds.width
            collectionView.collectionViewLayout.invalidateLayout()
            applySnapshot(animated: false)
        }
    }
    
    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        savedOffset = nil
    }
    
    func scrollViewShouldScrollToTop(_ scrollView: UIScrollView) -> Bool {
        savedOffset = nil
        return true
    }
    
    func update(sections: [ShelfSection], showTitle: Bool, isList: Bool) {
        loadViewIfNeeded()
        let oldBooks = books
        let oldSections = self.sections
        let layoutChanged = isList != self.isList
        let queryChanged = query != appliedQuery
        appliedQuery = query
        source = sections
        
        let shelved = Set(sections.filter { $0.shelf != nil && !$0.isReading && !$0.isGoogleDrive && !$0.isCompleted }.flatMap { $0.books.map(\.id) })
        let sections = query.isEmpty ? sections : sections.filter { !$0.isReading }.compactMap { section in
            var section = section
            let completed = section.isCompleted
            section.books = section.books.filter { (!completed || !shelved.contains($0.id)) && ($0.displayTitle.localizedStandardContains(query) || $0.author?.localizedStandardContains(query) == true) }
            return section.books.isEmpty ? nil : section
        }
        
        self.order = sections
        self.sections = Dictionary(uniqueKeysWithValues: sections.map { ($0.id, $0) })
        self.books = self.sections.mapValues { Dictionary($0.books.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first }) }
        self.showTitle = showTitle
        self.isList = isList
        
        let reconfigure: (Item) -> Bool = { item in
            if let id = item.shelf {
                return oldSections[id]?.books != self.sections[id]?.books
            }
            let old = oldBooks[item.section]?[item.book]
            let new = self.books[item.section]?[item.book]
            return layoutChanged || old != new
        }
        
        if layoutChanged {
            UIView.transition(with: collectionView, duration: 0.2, options: .transitionCrossDissolve) {
                self.collectionView.collectionViewLayout.invalidateLayout()
                self.applySnapshot(animated: false, reconfigure: reconfigure)
                self.collectionView.layoutIfNeeded()
            }
        } else if dataSource.snapshot().numberOfItems == 0 {
            UIView.performWithoutAnimation {
                applySnapshot(animated: false)
                collectionView.layoutIfNeeded()
            }
        } else {
            applySnapshot(animated: !queryChanged, reconfigure: reconfigure)
        }
        updateVisibleHeaders()
        updateEditItems()
    }
    
    func relayout() {
        collectionView.collectionViewLayout.invalidateLayout()
        collectionView.performBatchUpdates(nil)
    }
    
    private func isShelf(_ section: ShelfSection) -> Bool {
        groupsShelves && query.isEmpty && section.shelf != nil && !section.isReading && !section.isGoogleDrive && !section.isCompleted
    }
    
    private func isCompact(_ section: ShelfSection) -> Bool {
        groupsShelves && query.isEmpty && section.shelf != nil && !expanded.contains(section.id)
    }
    
    private func columns(compact: Bool, list: Bool = false, width: CGFloat) -> (widths: [CGFloat], gaps: [CGFloat], leading: CGFloat, trailing: CGFloat) {
        let spacing: CGFloat = list ? 24 : compact ? 12 : 20
        
        if list, let fold {
            let columns = fold.columns(spacing: spacing)
            return (columns.widths, columns.gaps, fold.insets.leading, fold.insets.trailing)
        }
        
        if let page = fold?.fitting(minimum: 120, spacing: 20) {
            let fold = compact ? page.split(2) : page
            let columns = fold.columns(spacing: spacing)
            return (columns.widths, columns.gaps, fold.insets.leading, fold.insets.trailing)
        }
        
        let minimum: CGFloat = list ? 320 : compact ? 80 : 160
        let available = max(width - 32, 0)
        let count = max(1, Int((available + spacing) / (minimum + spacing)))
        let columnWidth = (available - CGFloat(count - 1) * spacing) / CGFloat(count)
        return (Array(repeating: columnWidth, count: count), Array(repeating: spacing, count: count - 1), 16, 16)
    }
    
    private func makeLayout() -> UICollectionViewCompositionalLayout {
        UICollectionViewCompositionalLayout { [unowned self] index, environment in
            let id = dataSource.sectionIdentifier(for: index)!
            let compact = id == "__shelves__" ? !expanded.contains(id) : isCompact(sections[id]!)
            let list = isList && id != "__shelves__" && !compact
            let columns = columns(compact: compact, list: list, width: environment.container.contentSize.width - safeInsets.left - safeInsets.right)
            let bleed: CGFloat = id == "__shelves__" ? 16 : 0
            
            let height: CGFloat = list ? 80 : columns.widths[0] / 0.709 + (compact ? 0 : 60)
            let items = columns.widths.enumerated().map { index, width in
                let item = NSCollectionLayoutItem(layoutSize: NSCollectionLayoutSize(widthDimension: .absolute(width + bleed * 2), heightDimension: .estimated(height)))
                if index > 0 {
                    item.edgeSpacing = NSCollectionLayoutEdgeSpacing(leading: .fixed(columns.gaps[index - 1] - bleed * 2), top: nil, trailing: nil, bottom: nil)
                }
                return item
            }
            
            let group = NSCollectionLayoutGroup.horizontal(layoutSize: NSCollectionLayoutSize(widthDimension: .absolute(columns.widths.reduce(0, +) + columns.gaps.reduce(0, +) + bleed * 2), heightDimension: .estimated(height)), subitems: items)
            let section = NSCollectionLayoutSection(group: group)
            section.interGroupSpacing = list ? 0 : 12
            section.contentInsetsReference = .none
            section.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: columns.leading + safeInsets.left - bleed, bottom: 12, trailing: columns.trailing + safeInsets.right - bleed)
            
            if showTitle {
                let header = NSCollectionLayoutBoundarySupplementaryItem(layoutSize: NSCollectionLayoutSize(widthDimension: .fractionalWidth(1), heightDimension: .estimated(30)), elementKind: UICollectionView.elementKindSectionHeader, alignment: .top)
                section.boundarySupplementaryItems = [header]
                section.supplementaryContentInsetsReference = .none
            }
            
            return section
        }
    }
    
    private func applySnapshot(animated: Bool, reconfigure: (Item) -> Bool = { _ in false }) {
        guard dataSource != nil else {
            return
        }
        
        let current = dataSource.snapshot()
        let existing = Set(current.itemIdentifiers)
        let contentWidth = width - safeInsets.left - safeInsets.right
        let compactCount = columns(compact: true, width: contentWidth).widths.count
        
        var snapshot = NSDiffableDataSourceSnapshot<String, Item>()
        let shelves = order.filter(isShelf)
        let shelvesCompact = !expanded.contains("__shelves__")
        for section in order {
            if isShelf(section) {
                if section.id == shelves[0].id {
                    snapshot.appendSections(["__shelves__"])
                    snapshot.appendItems((shelvesCompact ? Array(shelves.prefix(compactCount)) : shelves).map { Item(section: "__shelves__", book: $0.books[0].id, compact: shelvesCompact, shelf: $0.id) }, toSection: "__shelves__")
                }
                continue
            }
            
            let compact = isCompact(section)
            snapshot.appendSections([section.id])
            snapshot.appendItems((compact ? Array(section.books.prefix(section.isCompleted ? 0 : compactCount)) : section.books).map {
                Item(section: section.id, book: $0.id, compact: compact)
            }, toSection: section.id)
        }
        
        let reconfigured = snapshot.itemIdentifiers.filter { existing.contains($0) && reconfigure($0) }
        guard !reconfigured.isEmpty || snapshot.sectionIdentifiers != current.sectionIdentifiers || snapshot.itemIdentifiers != current.itemIdentifiers else {
            return
        }
        
        snapshot.reconfigureItems(reconfigured)
        
        dataSource.apply(snapshot, animatingDifferences: animated)
    }
    
    private func open(_ section: ShelfSection) {
        let shelf = ShelfCollectionViewController(viewModel: viewModel, userConfig: userConfig, groupsShelves: false)
        shelf.selection = selection
        shelf.onSelect = onSelect
        shelf.onMatch = onMatch
        shelf.onSelectingChange = onSelectingChange
        shelf.title = section.shelf?.name
        shelf.fold = fold
        shelf.view.backgroundColor = .systemBackground
        if isEditing {
            shelf.setEditing(true, animated: false)
        }
        
        shelf.preferredTransition = .zoom { [weak self] _ in
            guard let self, let item = dataSource.snapshot().itemIdentifiers.first(where: { $0.shelf == section.id }), let indexPath = dataSource.indexPath(for: item) else {
                return nil
            }
            
            return collectionView.cellForItem(at: indexPath)?.contentView
        }
        
        navigationController!.pushViewController(shelf, animated: true)
        shelf.observe(shelf: section.id)
    }
    
    private func observe(shelf id: String) {
        let sections = withObservationTracking {
            viewModel.shelfSections(sortedBy: userConfig.bookshelfSortOption, reversed: userConfig.bookshelfSortReversed).filter { $0.id == id && !$0.books.isEmpty }
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.observe(shelf: id)
            }
        }
        if sections.isEmpty {
            if navigationController?.topViewController === self {
                navigationController?.popViewController(animated: true)
            }
            return
        }
        update(sections: sections, showTitle: false, isList: userConfig.bookshelfLayout == .list)
    }
    
    func updateSearchResults(for searchController: UISearchController) {
        let query = searchController.searchBar.text ?? ""
        guard query != self.query else {
            return
        }
        
        self.query = query
        update(sections: source, showTitle: showTitle, isList: isList)
    }
    
    private func updateNavigationItems(animated: Bool) {
        navigationItem.additionalOverflowItems = isEditing ? nil : overflowItems
        navigationItem.pinnedTrailingGroup = isEditing ? UIBarButtonItemGroup(barButtonItems: [doneItem], representativeItem: nil) : nil
        navigationController?.setToolbarHidden(!isEditing, animated: animated)
        
        if groupsShelves {
            navigationItem.setRightBarButtonItems(isEditing ? [] : [importItem], animated: animated)
        } else {
            navigationItem.setLeftBarButtonItems(isEditing ? [selectAllItem] : [], animated: animated)
        }
    }
    
    private func updateEditItems() {
        moveItem.isEnabled = !selection.books.isEmpty
        markItem.isEnabled = !selection.books.isEmpty
        deleteItem.isEnabled = !selection.books.isEmpty
        
        let title = shelfBooks.isSubset(of: selection.books) ? String(localized: "Deselect All") : String(localized: "Select All")
        selectAllItem.primaryAction = UIAction(title: title) { [unowned self] _ in
            toggleSelectAll()
        }
    }
    
    private func sortActions() -> [UIMenuElement] {
        let sorting = SortOption.allCases.map { option in
            let title = switch option {
            case .recent: String(localized: "Sort Option Recent")
            case .title: String(localized: "Sort Option Title")
            }
            
            let selected = userConfig.bookshelfSortOption == option
            let ascending = (option == .title) != userConfig.bookshelfSortReversed
            let subtitle = selected ? (ascending ? String(localized: "Ascending") : String(localized: "Descending")) : nil
            return UIAction(title: title, subtitle: subtitle, state: selected ? .on : .off) { [unowned self] _ in
                userConfig.bookshelfSortReversed = selected && !userConfig.bookshelfSortReversed
                userConfig.bookshelfSortOption = option
            }
        }
        
        let layouts = [(BookshelfLayout.grid, String(localized: "Grid"), "square.grid.2x2"), (.list, String(localized: "List"), "list.bullet")].map { layout, title, image in
            UIAction(title: title, image: UIImage(systemName: image), state: userConfig.bookshelfLayout == layout ? .on : .off) { [unowned self] _ in
                userConfig.bookshelfLayout = layout
            }
        }
        
        return [
            UIMenu(options: .displayInline, children: layouts),
            UIMenu(options: .displayInline, children: sorting)
        ]
    }
    
    private func displayActions() -> UIMenu {
        let modes = [(CoverMode.show, String(localized: "Show")), (.blur, String(localized: "Blur")), (.hide, String(localized: "Hide"))]
        let covers = modes.map { mode, title in
            UIAction(title: title, state: userConfig.bookshelfCoverMode == mode ? .on : .off) { [unowned self] _ in
                userConfig.bookshelfCoverMode = mode
            }
        }
        
        let reading = UIAction(title: String(localized: "Reading Shelf"), state: userConfig.bookshelfShowReading ? .on : .off) { [unowned self] _ in
            userConfig.bookshelfShowReading.toggle()
        }
        
        let completed = UIAction(title: String(localized: "Completed Shelf"), state: userConfig.bookshelfShowCompleted ? .on : .off) { [unowned self] _ in
            userConfig.bookshelfShowCompleted.toggle()
        }
        
        return UIMenu(options: .displayInline, children: [
            UIMenu(title: String(localized: "Covers"), subtitle: modes.first { $0.0 == userConfig.bookshelfCoverMode }!.1, options: .singleSelection, children: covers),
            reading,
            completed
        ])
    }
    
    private func toggleExpanded(_ id: String) {
        expanded.formSymmetricDifference([id])
        applySnapshot(animated: true)
        updateVisibleHeaders(animated: true)
    }
    
    private func updateVisibleHeaders(animated: Bool = false) {
        for indexPath in collectionView.indexPathsForVisibleSupplementaryElements(ofKind: UICollectionView.elementKindSectionHeader) {
            if let header = collectionView.supplementaryView(forElementKind: UICollectionView.elementKindSectionHeader, at: indexPath) as? ShelfHeaderView {
                configure(header, id: dataSource.sectionIdentifier(for: indexPath.section)!, animated: animated)
            }
        }
    }
    
    private func updateRefreshControl() {
        guard let collectionView else {
            return
        }
        
        if onRefresh == nil {
            collectionView.refreshControl = nil
        } else if collectionView.refreshControl == nil {
            let control = UIRefreshControl()
            control.addAction(UIAction { [unowned self] _ in
                Task {
                    await onRefresh?()
                    collectionView.refreshControl?.endRefreshing()
                }
            }, for: .valueChanged)
            collectionView.refreshControl = control
        }
    }
    
    private func configure(_ cell: UICollectionViewCell, item: Item) {
        if let id = item.shelf {
            let section = sections[id]!
            let userConfig = userConfig
            cell.configurationUpdateHandler = { cell, state in
                cell.contentConfiguration = UIHostingConfiguration {
                    ShelfStack(title: section.shelf!.name, books: section.books, compact: item.compact)
                        .compositingGroup()
                        .opacity(state.isHighlighted ? 0.7 : 1)
                        .environment(userConfig)
                }
                .margins(.all, 0)
            }
            cell.setNeedsUpdateConfiguration()
            return
        }
        let section = sections[item.section]!
        let book = books[item.section]![item.book]!
        let viewModel = viewModel
        let userConfig = userConfig
        let isSelected = selection.books.contains(book)
        let isList = isList
        let opacity = section.isGoogleDrive && isEditing ? 0.4 : 1
        let isSelecting = isEditing && !section.isGoogleDrive
        cell.configurationUpdateHandler = { cell, state in
            cell.contentConfiguration = UIHostingConfiguration {
                ShelfCellContent(book: book, viewModel: viewModel, compact: item.compact, isList: isList, isSelecting: isSelecting, isSelected: isSelected)
                    .compositingGroup()
                    .opacity(state.isHighlighted ? opacity * 0.7 : opacity)
                    .environment(userConfig)
                    .ignoresSafeArea()
            }
            .margins(.all, 0)
        }
        cell.setNeedsUpdateConfiguration()
    }
    
    private func configure(_ header: ShelfHeaderView, id: String, animated: Bool) {
        if id == "__shelves__" {
            header.configure(title: String(localized: "Shelves"), count: order.filter(isShelf).count, collapsible: true, collapsed: !expanded.contains(id), animated: animated)
            header.alpha = 1
            header.isUserInteractionEnabled = true
            header.onTap = { [unowned self] in
                toggleExpanded(id)
            }
            return
        }
        
        let section = sections[id]!
        let title = section.isReading ? String(localized: "Reading") : section.isCompleted ? String(localized: "Completed") : section.shelf?.name ?? String(localized: "Unshelved")
        let collapsible = groupsShelves && query.isEmpty && section.shelf != nil
        header.configure(title: title, count: section.books.count, collapsible: collapsible, collapsed: isCompact(section), animated: animated)
        
        let dimmed = section.isGoogleDrive && isEditing
        header.alpha = dimmed ? 0.4 : 1
        header.isUserInteractionEnabled = !dimmed
        header.onTap = collapsible ? { [unowned self] in
            toggleExpanded(id)
        } : {}
    }
    
    private func entry(at indexPath: IndexPath) -> (item: Item, section: ShelfSection, book: BookMetadata) {
        let item = dataSource.itemIdentifier(for: indexPath)!
        let id = item.shelf ?? item.section
        return (item, sections[id]!, books[id]![item.book]!)
    }
    
    func collectionView(_ collectionView: UICollectionView, shouldHighlightItemAt indexPath: IndexPath) -> Bool {
        let entry = entry(at: indexPath)
        return !isEditing || !entry.section.isGoogleDrive
    }
    
    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: false)
        let entry = entry(at: indexPath)
        if entry.item.compact {
            toggleExpanded(entry.item.section)
        } else if entry.item.shelf != nil {
            open(entry.section)
        } else if entry.section.isGoogleDrive {
            viewModel.importGoogleDriveBook(entry.book, syncStats: userConfig.enableSync && userConfig.statisticsEnableSync, syncAudioBook: userConfig.enableSasayaki && userConfig.sasayakiEnableSync)
        } else if isEditing {
            selection.books.formSymmetricDifference([entry.book])
            var snapshot = dataSource.snapshot()
            snapshot.reconfigureItems(snapshot.itemIdentifiers.filter { $0.shelf == nil && $0.book == entry.book.id })
            dataSource.apply(snapshot)
            updateEditItems()
        } else {
            onSelect(entry.book)
        }
    }
    
    func collectionView(_ collectionView: UICollectionView, contextMenuConfigurationForItemsAt indexPaths: [IndexPath], point: CGPoint) -> UIContextMenuConfiguration? {
        guard !isEditing, let indexPath = indexPaths.first else {
            return nil
        }
        
        let entry = entry(at: indexPath)
        let cell = collectionView.cellForItem(at: indexPath)!
        if entry.item.shelf != nil {
            return UIContextMenuConfiguration(actionProvider: { [unowned self] _ in
                shelfMenu(entry.section.shelf!.name, from: cell)
            })
        }
        
        guard !entry.item.compact else {
            return nil
        }
        
        return UIContextMenuConfiguration(actionProvider: { [unowned self] _ in
            entry.section.isGoogleDrive ? driveMenu(entry.book, from: cell) : bookMenu(entry.book, section: entry.section, from: cell)
        })
    }
    
    func collectionView(_ collectionView: UICollectionView, itemsForBeginning session: UIDragSession, at indexPath: IndexPath) -> [UIDragItem] {
        groupsShelves && dataSource.itemIdentifier(for: indexPath)!.shelf == nil ? [] : [UIDragItem(itemProvider: NSItemProvider())]
    }
    
    func collectionView(_ collectionView: UICollectionView, dropSessionDidUpdate session: UIDropSession, withDestinationIndexPath destinationIndexPath: IndexPath?) -> UICollectionViewDropProposal {
        if groupsShelves, let destinationIndexPath, dataSource.sectionIdentifier(for: destinationIndexPath.section) != "__shelves__" {
            return UICollectionViewDropProposal(operation: .forbidden)
        }
        
        return UICollectionViewDropProposal(operation: .move, intent: .insertAtDestinationIndexPath)
    }
    
    func collectionView(_ collectionView: UICollectionView, performDropWith coordinator: UICollectionViewDropCoordinator) {}
    
    private func driveMenu(_ book: BookMetadata, from cell: UIView) -> UIMenu {
        let delete = UIAction(title: String(localized: "Delete from Google Drive"), image: UIImage(systemName: "trash"), attributes: viewModel.downloadingBooks[book.id] != nil ? [.destructive, .disabled] : .destructive) { [unowned self] _ in
            confirm(String(localized: "Delete \"\(book.displayTitle)\" from Google Drive?"), actions: [
                UIAlertAction(title: String(localized: "Delete"), style: .destructive) { [unowned self] _ in
                    viewModel.deleteGoogleDriveBook(book)
                }
            ], from: cell)
        }
        
        return UIMenu(children: [delete])
    }
    
    private func shelfMenu(_ name: String, from cell: UIView) -> UIMenu {
        let rename = UIAction(title: String(localized: "Rename"), image: UIImage(systemName: "character.cursor.ibeam.ja")) { [unowned self] _ in
            prompt(String(localized: "Rename Shelf"), placeholder: String(localized: "Shelf name"), text: name, action: String(localized: "Save")) { [unowned self] newName in
                viewModel.renameShelf(name: name, to: newName)
            }
        }
        
        let delete = UIAction(title: String(localized: "Delete"), image: UIImage(systemName: "trash"), attributes: .destructive) { [unowned self] _ in
            confirm(String(localized: "Delete \"\(name)\"?"), message: String(localized: "The books on this shelf won't be deleted."), actions: [
                UIAlertAction(title: String(localized: "Delete"), style: .destructive) { [unowned self] _ in
                    viewModel.deleteShelf(name: name)
                }
            ], from: cell)
        }
        
        return UIMenu(children: [rename, delete])
    }
    
    private func moveActions(_ books: Set<BookMetadata>, completion: @escaping () -> Void = {}) -> [UIMenuElement] {
        let unshelved = books.allSatisfy { book in !viewModel.shelves.contains { $0.bookIds.contains(book.id) } }
        let none = UIAction(title: String(localized: "None"), image: UIImage(systemName: "tray"), attributes: unshelved ? .disabled : []) { [unowned self] _ in
            viewModel.moveBooks(books, to: nil)
            completion()
        }
        
        let shelves = viewModel.shelves.filter { !$0.bookIds.isEmpty }.map { target in
            UIAction(title: target.name, image: UIImage(systemName: "folder"), attributes: books.allSatisfy { target.bookIds.contains($0.id) } ? .disabled : []) { [unowned self] _ in
                viewModel.moveBooks(books, to: target.name)
                completion()
            }
        }
        
        let newShelf = UIAction(title: String(localized: "New Shelf…"), image: UIImage(systemName: "folder.badge.plus")) { [unowned self] _ in
            prompt(String(localized: "New Shelf"), placeholder: String(localized: "Shelf name"), text: "", action: String(localized: "Create")) { [unowned self] name in
                viewModel.moveBooksToNewShelf(books, name: name)
                completion()
            }
        }
        
        return [none] + shelves + [UIMenu(options: .displayInline, children: [newShelf])]
    }
    
    private func bookMenu(_ book: BookMetadata, section: ShelfSection, from cell: UIView) -> UIMenu {
        var children: [UIMenuElement] = []
        
        if userConfig.enableSync && userConfig.syncProvider == .gdrive && book.epub == nil && !viewModel.isEPUBRemoved(book) {
            children.append(UIAction(title: String(localized: "Download"), image: UIImage(systemName: "arrow.down.circle")) { [unowned self] _ in
                viewModel.queueDownloads([book])
            })
        }
        
        if !section.isReading {
            children.append(UIMenu(title: String(localized: "Move"), image: UIImage(systemName: "folder"), children: moveActions([book])))
        }
        
        if userConfig.enableSync && !(userConfig.syncProvider == .ttu && viewModel.isEPUBRemoved(book)) {
            if userConfig.syncProvider == .ttu && userConfig.syncMode == .manual {
                children.append(UIMenu(title: String(localized: "Sync"), image: UIImage(systemName: "arrow.triangle.2.circlepath"), children: [
                    UIAction(title: String(localized: "Import"), image: UIImage(systemName: "arrow.down")) { [unowned self] _ in
                        sync(book, direction: .importFromTtu)
                    },
                    UIAction(title: String(localized: "Export"), image: UIImage(systemName: "arrow.up")) { [unowned self] _ in
                        sync(book, direction: .exportToTtu)
                    }
                ]))
            } else if userConfig.syncProvider == .ttu {
                children.append(UIAction(title: String(localized: "Sync"), image: UIImage(systemName: "arrow.triangle.2.circlepath")) { [unowned self] _ in
                    sync(book, direction: nil)
                })
            }
        }
        
        if userConfig.enableSasayaki && book.epub != nil {
            children.append(UIAction(title: String(localized: "Match"), image: UIImage(systemName: "waveform.badge.magnifyingglass")) { [unowned self] _ in
                onMatch(book)
            })
        }
        
        children.append(UIMenu(title: String(localized: "Mark"), image: UIImage(systemName: "checkmark.circle"), children: markActions([book], from: cell)))
        
        children.append(UIAction(title: String(localized: "Rename"), image: UIImage(systemName: "character.cursor.ibeam.ja")) { [unowned self] _ in
            prompt(String(localized: "Rename"), placeholder: String(localized: "Title"), text: book.displayTitle, action: String(localized: "Save")) { [unowned self] title in
                viewModel.renameBook(book, title: title.trimmingCharacters(in: .whitespaces))
            }
        })
        
        if let epub = book.epub, let booksDirectory = try? BookStorage.getBooksDirectory() {
            children.append(UIAction(title: String(localized: "Export"), image: UIImage(systemName: "square.and.arrow.up")) { [unowned self] _ in
                let share = UIActivityViewController(activityItems: [booksDirectory.appendingPathComponent(book.folder).appendingPathComponent(epub)], applicationActivities: nil)
                share.popoverPresentationController?.sourceView = cell
                present(share, animated: true)
            })
        }
        
        children.append(UIAction(title: String(localized: "Delete"), image: UIImage(systemName: "trash"), attributes: .destructive) { [unowned self] _ in
            confirm(String(localized: "Delete \"\(book.displayTitle)\"?"), actions: deleteActions([book]), from: cell)
        })
        
        return UIMenu(children: children)
    }
    
    private func markActions(_ books: Set<BookMetadata>, from view: UIView? = nil, completion: @escaping () -> Void = {}) -> [UIMenuElement] {
        let readable = books.filter { !viewModel.isEPUBRemoved($0) && !$0.isCompleted && (($0.characterCount ?? 0) > 0 || FileManager.default.fileExists(atPath: try! BookStorage.getBooksDirectory().appendingPathComponent($0.folder).appendingPathComponent(FileNames.bookinfo).path)) }
        let unreadable = books.filter(viewModel.canMarkUnread)
        let read = if books.count == 1, books.first!.isCompleted {
            UIAction(title: String(localized: "Completion Date"), image: UIImage(systemName: "calendar")) { [unowned self] _ in
                presentCompletionSheet(Array(books), completion: completion)
            }
        } else {
            UIAction(title: String(localized: "Read"), image: UIImage(systemName: "checkmark"), attributes: readable.isEmpty ? .disabled : []) { [unowned self] _ in
                presentCompletionSheet(Array(readable), completion: completion)
            }
        }
        let message = unreadable.count == 1 ? String(localized: "This will reset the bookmark and statistics for \"\(unreadable.first!.displayTitle)\".") : String(localized: "This will reset the bookmark and statistics for \(unreadable.count) books.")
        
        return [
            read,
            UIAction(title: String(localized: "Unread"), image: UIImage(systemName: "xmark"), attributes: unreadable.isEmpty ? .disabled : []) { [unowned self] _ in
                confirm(String(localized: "Mark Unread?"), message: message, actions: [
                    UIAlertAction(title: String(localized: "Mark Unread"), style: .destructive) { [unowned self] _ in
                        unreadable.forEach { viewModel.markUnread(book: $0) }
                        completion()
                    }
                ], from: view)
            }
        ]
    }
    
    private func deleteActions(_ books: Set<BookMetadata>, completion: @escaping () -> Void = {}) -> [UIAlertAction] {
        guard userConfig.enableSync && userConfig.syncProvider == .gdrive else {
            return [UIAlertAction(title: String(localized: "Delete"), style: .destructive) { [unowned self] _ in
                viewModel.deleteBooks(books)
                completion()
            }]
        }
        
        var actions: [UIAlertAction] = []
        let local = books.filter { $0.epub != nil && SyncStorage.shared.state.books[$0.folder]?.files[.epub]?.value != nil }
        if !local.isEmpty {
            actions.append(UIAlertAction(title: String(localized: "Delete Local"), style: .default) { [unowned self] _ in
                local.forEach(viewModel.deleteLocalBook)
                completion()
            })
        }
        actions.append(UIAlertAction(title: String(localized: "Delete Everywhere"), style: .destructive) { [unowned self] _ in
            viewModel.deleteBooks(books)
            completion()
        })
        return actions
    }
    
    private func sync(_ book: BookMetadata, direction: TtuSyncDirection?) {
        viewModel.syncBook(
            book: book,
            direction: direction,
            syncBookData: userConfig.enableSync && userConfig.syncUploadBooks,
            syncStats: userConfig.enableSync && userConfig.statisticsEnableSync,
            statsSyncMode: userConfig.statisticsSyncMode,
            syncAudioBook: userConfig.enableSasayaki && userConfig.sasayakiEnableSync
        )
    }
    
    private func presentCompletionSheet(_ books: [BookMetadata], completion: @escaping () -> Void) {
        let sheet = CompletionDateSheet(books: books) { [unowned self] result in
            dismiss(animated: true)
            guard let result else { return }
            for book in books {
                if book.isCompleted {
                    viewModel.setCompleted(result.value, book: book)
                } else {
                    viewModel.markRead(book: book, completed: result.value)
                }
                if result.remove, book.epub != nil {
                    viewModel.removeEPUB(book)
                }
            }
            completion()
        }
        let controller = UIHostingController(rootView: sheet.environment(userConfig))
        controller.modalPresentationStyle = .formSheet
        present(controller, animated: true)
    }
    
    private func confirm(_ title: String, message: String? = nil, actions: [UIAlertAction], from view: UIView? = nil) {
        let alert = UIAlertController(title: title, message: message, preferredStyle: view == nil ? .alert : .actionSheet)
        actions.forEach(alert.addAction)
        alert.addAction(UIAlertAction(title: String(localized: "Cancel"), style: .cancel))
        alert.popoverPresentationController?.sourceView = view
        present(alert, animated: true)
    }
    
    private func prompt(_ title: String, placeholder: String, text: String, action: String, handler: @escaping (String) -> Void) {
        let alert = UIAlertController(title: title, message: nil, preferredStyle: .alert)
        alert.addTextField { field in
            field.placeholder = placeholder
            field.text = text
        }
        alert.addAction(UIAlertAction(title: action, style: .default) { _ in
            handler(alert.textFields?.first?.text ?? "")
        })
        alert.addAction(UIAlertAction(title: String(localized: "Cancel"), style: .cancel))
        present(alert, animated: true)
    }
}

private struct ShelfCellContent: View {
    let book: BookMetadata
    let viewModel: BookshelfViewModel
    let compact: Bool
    let isList: Bool
    let isSelecting: Bool
    let isSelected: Bool
    
    var body: some View {
        if compact {
            BookCover(book: book)
        } else if isList {
            BookRow(book: book, progress: viewModel.progress(for: book), isSelecting: isSelecting, isSelected: isSelected, isRemoved: viewModel.isEPUBRemoved(book), downloadProgress: viewModel.downloadingBooks[book.id])
        } else {
            BookView(book: book, progress: viewModel.progress(for: book), isSelecting: isSelecting, isSelected: isSelected, isRemoved: viewModel.isEPUBRemoved(book), downloadProgress: viewModel.downloadingBooks[book.id])
        }
    }
}

private struct CompletionDateSheet: View {
    @Environment(UserConfig.self) private var userConfig
    let books: [BookMetadata]
    let onDone: ((value: Int64, remove: Bool)?) -> Void
    @State private var date: Date
    @State private var unknown: Bool
    @State private var remove = false
    private let book: BookMetadata?
    private let size: String?
    
    init(books: [BookMetadata], onDone: @escaping ((value: Int64, remove: Bool)?) -> Void) {
        self.books = books
        self.onDone = onDone
        book = books.count == 1 ? books[0] : nil
        _date = State(initialValue: book?.completionDate ?? .now)
        _unknown = State(initialValue: book.map { $0.isCompleted && $0.completionDate == nil } ?? false)
        let sizes = books.compactMap { book in
            book.epub.flatMap { try? BookStorage.getBooksDirectory().appendingPathComponent(book.folder).appendingPathComponent($0).resourceValues(forKeys: [.fileSizeKey]).fileSize }
        }
        size = sizes.isEmpty ? nil : ByteCountFormatter.string(fromByteCount: Int64(sizes.reduce(0, +)), countStyle: .file)
    }
    
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if let book {
                        HStack(spacing: 14) {
                            BookCover(book: book)
                                .frame(width: 48)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(book.displayTitle)
                                    .font(.system(size: 16))
                                    .lineLimit(2)
                                if let author = book.author, !author.isEmpty {
                                    Text(author)
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }
                        }
                        .padding(.vertical, 4)
                    } else {
                        Text("\(books.count) books")
                            .foregroundStyle(.secondary)
                    }
                }
                
                if let size {
                    Section {
                        Toggle(isOn: $remove) {
                            VStack(alignment: .leading, spacing: 2) {
                                if books.count == 1 {
                                    Text("Delete EPUB")
                                } else {
                                    Text("Delete EPUBs")
                                }
                                Group {
                                    if userConfig.enableSync && userConfig.syncProvider == .gdrive {
                                        Text("Frees \(size) on this device and on Google Drive.")
                                    } else {
                                        Text("Frees \(size) on this device.")
                                    }
                                }
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                
                Section {
                    Toggle("Unknown Date", isOn: $unknown)
                    if !unknown {
                        DatePicker("Completion Date", selection: $date, in: ...Date.now, displayedComponents: .date)
                            .datePickerStyle(.graphical)
                    }
                }
            }
            .navigationTitle("Mark as Read")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if #available(iOS 26.0, *) {
                        Button(role: .cancel) {
                            onDone(nil)
                        }
                    } else {
                        Button("Cancel") {
                            onDone(nil)
                        }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if #available(iOS 26.0, *) {
                        Button(role: .confirm) {
                            save()
                        }
                    } else {
                        Button("Done") {
                            save()
                        }
                    }
                }
            }
        }
    }
    
    private func save() {
        onDone((unknown ? 0 : Calendar.current.startOfDay(for: date).milliseconds, remove))
    }
}

private final class SafeAreaCollectionView: UICollectionView {
    var onSafeAreaChange: () -> Void = {}
    
    override func safeAreaInsetsDidChange() {
        super.safeAreaInsetsDidChange()
        onSafeAreaChange()
    }
}

private final class ShelfHeaderView: UICollectionReusableView {
    private let titleLabel = UILabel()
    private let countLabel = UILabel()
    private let chevron = UIImageView(image: UIImage(systemName: "chevron.right"))
    var onTap: () -> Void = {}
    
    override init(frame: CGRect) {
        super.init(frame: frame)
        titleLabel.font = UIFont(descriptor: UIFont.preferredFont(forTextStyle: .title3).fontDescriptor.withSymbolicTraits(.traitBold)!, size: 0)
        titleLabel.adjustsFontForContentSizeCategory = true
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        countLabel.font = .preferredFont(forTextStyle: .subheadline)
        countLabel.textColor = .secondaryLabel
        chevron.preferredSymbolConfiguration = UIImage.SymbolConfiguration(textStyle: .body)
        chevron.tintColor = .label
        
        let stack = UIStackView(arrangedSubviews: [titleLabel, countLabel, chevron])
        stack.spacing = 8
        stack.alignment = .center
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -16),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
        
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
    }
    
    required init?(coder: NSCoder) {
        fatalError()
    }
    
    func configure(title: String, count: Int, collapsible: Bool, collapsed: Bool, animated: Bool) {
        titleLabel.text = title
        countLabel.text = "\(count)"
        chevron.isHidden = !collapsible
        
        UIView.animate(withDuration: animated ? 0.25 : 0) {
            self.chevron.transform = collapsed ? .identity : CGAffineTransform(rotationAngle: .pi / 2)
        }
    }
    
    @objc private func tapped() {
        onTap()
    }
}

private struct ShelfStack: View {
    let title: String
    let books: [BookMetadata]
    let compact: Bool
    
    private var scale: CGFloat {
        compact ? 0.5 : 1
    }
    
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack {
                ForEach(Array(books.prefix(3).enumerated().reversed()), id: \.element.id) { index, book in
                    BookCover(book: book)
                        .scaleEffect(1 - CGFloat(index) * 0.06)
                        .rotationEffect(.degrees([0, 5, -5][index]), anchor: .bottom)
                        .offset(x: [0, 10, -10][index] * scale, y: CGFloat(index) * -4 * scale)
                }
            }
            .padding(.horizontal, 10 * scale)
            .padding(.top, 8 * scale)
            if !compact {
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.system(size: 16, weight: .semibold))
                        .lineLimit(1)
                    Text("\(books.count) books")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                }
                .frame(height: 40, alignment: .top)
            }
        }
        .padding(.horizontal, 16)
    }
}

nonisolated struct ShelfFold: Equatable {
    let leading: CGFloat
    let gap: CGFloat
    let trailing: CGFloat
    var spans: [CGFloat]
    var counts = [1, 1]
    
    init(width: CGFloat, frame: CGRect) {
        leading = frame.minX
        gap = frame.width
        trailing = width - frame.maxX
        spans = [leading - 32, trailing - 32]
    }
    
    func fitting(minimum: CGFloat, spacing: CGFloat) -> ShelfFold {
        let counts = spans.map { max(1, Int(($0 + spacing) / (minimum + spacing))) }
        let width = zip(spans, counts).map { ($0 - CGFloat($1 - 1) * spacing) / CGFloat($1) }.min()!
        
        var fold = self
        fold.counts = counts
        fold.spans = counts.map { CGFloat($0) * width + CGFloat($0 - 1) * spacing }
        return fold
    }
    
    func split(_ factor: Int) -> ShelfFold {
        var fold = self
        fold.counts = counts.map { $0 * factor }
        return fold
    }
    
    var insets: (leading: CGFloat, trailing: CGFloat) {
        (leading - 16 - spans[0], trailing - 16 - spans[1])
    }
    
    func columns(spacing: CGFloat) -> (widths: [CGFloat], gaps: [CGFloat]) {
        let widths = [0, 1].flatMap { page in
            Array(repeating: (spans[page] - CGFloat(counts[page] - 1) * spacing) / CGFloat(counts[page]), count: counts[page])
        }
        return (widths, (1..<widths.count).map { $0 == counts[0] ? gap + 32 : spacing })
    }
}
