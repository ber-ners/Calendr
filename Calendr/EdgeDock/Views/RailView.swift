//
//  RailView.swift
//  Calendr
//
//  Created for Margin Edge Dock (Phase 1).
//  Public macOS APIs only.
//

import AppKit

/// Vertical stack view hosting `EdgeDockModuleCellView` items inside `RailPanel`,
/// padded at top and bottom by `shoulderPadding` (`28pt`) with `cellGap` (`2pt`) spacing.
final class RailView: EdgeDockFlippedView {

    var modules: [EdgeDockMockModule] {
        didSet {
            if modules != oldValue {
                rebuildCells()
            } else {
                refreshCellStates()
            }
        }
    }

    var hoveredIndex: Int? {
        didSet { refreshCellStates() }
    }

    var selectedIndex: Int? {
        didSet { refreshCellStates() }
    }

    var isCompact: Bool {
        didSet {
            if isCompact != oldValue {
                refreshCellStates()
            }
        }
    }

    var shoulderPadding: CGFloat {
        didSet { updateEdgeInsets() }
    }

    var cellGap: CGFloat {
        didSet { stackView.spacing = cellGap }
    }

    var onSelectModule: ((Int) -> Void)?
    var onHoverModule: ((Int?) -> Void)?

    private let stackView = NSStackView(.vertical)
    private var cellViews: [EdgeDockModuleCellView] = []

    init(
        modules: [EdgeDockMockModule] = EdgeDockMockModule.phase1MockModules,
        hoveredIndex: Int? = nil,
        selectedIndex: Int? = nil,
        isCompact: Bool = false,
        shoulderPadding: CGFloat = 28,
        cellGap: CGFloat = 2
    ) {
        self.modules = modules
        self.hoveredIndex = hoveredIndex
        self.selectedIndex = selectedIndex
        self.isCompact = isCompact
        self.shoulderPadding = shoulderPadding
        self.cellGap = cellGap
        super.init(frame: .zero)

        setupStackView()
        rebuildCells()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// Updates modules, hover/selection state, and compact density together.
    func configure(
        modules: [EdgeDockMockModule],
        hoveredIndex: Int?,
        selectedIndex: Int?,
        isCompact: Bool
    ) {
        let needsRebuild = self.modules != modules
        self.modules = modules
        self.hoveredIndex = hoveredIndex
        self.selectedIndex = selectedIndex
        self.isCompact = isCompact

        if needsRebuild {
            rebuildCells()
        } else {
            refreshCellStates()
        }
    }

    private func setupStackView() {
        _ = stackView
            .with(alignment: .centerX)
            .with(distribution: .fill)
            .with(spacing: cellGap)

        addSubview(stackView)
        stackView.edges(equalTo: self)
        updateEdgeInsets()
    }

    private func updateEdgeInsets() {
        stackView.edgeInsets = NSEdgeInsets(
            top: shoulderPadding,
            left: 0,
            bottom: shoulderPadding,
            right: 0
        )
    }

    private func rebuildCells() {
        cellViews.forEach {
            stackView.removeArrangedSubview($0)
            $0.removeFromSuperview()
        }
        cellViews.removeAll()

        for (index, module) in modules.enumerated() {
            let cell = EdgeDockModuleCellView(module: module, isCompact: isCompact)
            cell.onSelect = { [weak self] in
                self?.onSelectModule?(index)
            }
            cell.onHoverChanged = { [weak self] isInside in
                guard let self else { return }
                if isInside {
                    self.onHoverModule?(index)
                } else if self.hoveredIndex == index {
                    self.onHoverModule?(nil)
                }
            }

            stackView.addArrangedSubview(cell)
            cell.width(equalTo: stackView.widthAnchor)
            cellViews.append(cell)
        }

        refreshCellStates()
    }

    private func refreshCellStates() {
        for (index, cell) in cellViews.enumerated() where index < modules.count {
            cell.apply(
                module: modules[index],
                isHovered: hoveredIndex == index,
                isSelected: selectedIndex == index,
                isCompact: isCompact
            )
        }
    }
}
