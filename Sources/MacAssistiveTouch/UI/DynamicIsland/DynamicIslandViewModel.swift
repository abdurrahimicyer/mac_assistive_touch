import AppKit
import SwiftUI
import Combine

@MainActor
public final class DynamicIslandViewModel: ObservableObject {
    public static let shared = DynamicIslandViewModel()

    @Published public var isExpanded: Bool = false
    @Published public var isPinned: Bool = false
    @Published public var isHovered: Bool = false
    @Published public var hasNotch: Bool = false
    @Published public var notchHeight: CGFloat = 38
    @Published public var notchWidth: CGFloat = 220

    private var collapseWorkItem: DispatchWorkItem?
    private var cancellables = Set<AnyCancellable>()
    weak var panel: DynamicIslandPanel?

    public init() {
        updateScreenGeometry()

        // Sayaç durumu değiştiğinde panel görünürlüğünü güncelle
        PomodoroService.shared.$state
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.panel?.updatePanelPosition()
            }
            .store(in: &cancellables)
    }

    public func resolveMainScreen() -> NSScreen? {
        // Öncelikle fiziksel çentiği olan dahili ekranı (MacBook) seç; yoksa birincil ana ekranı (screens.first) kullan.
        // NSScreen.main aktif pencerenin olduğu ekranı döndürdüğü için çoklu monitörde adanın diğer ekranlara zıplamasına neden olur.
        if let notchedScreen = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }) {
            return notchedScreen
        }
        return NSScreen.screens.first
    }

    public func updateScreenGeometry() {
        guard let screen = resolveMainScreen() else { return }
        let topInset = screen.safeAreaInsets.top
        let newHasNotch = topInset > 0
        let newNotchHeight: CGFloat = topInset > 0 ? topInset : 38
        var newNotchWidth: CGFloat = 220

        if let leftArea = screen.auxiliaryTopLeftArea, let rightArea = screen.auxiliaryTopRightArea {
            let width = rightArea.minX - leftArea.maxX
            if width > 50 {
                newNotchWidth = width
            }
        }

        if self.hasNotch != newHasNotch {
            self.hasNotch = newHasNotch
        }
        if self.notchHeight != newNotchHeight {
            self.notchHeight = newNotchHeight
        }
        if self.notchWidth != newNotchWidth {
            self.notchWidth = newNotchWidth
        }
    }

    public var shouldBeVisible: Bool {
        let pomodoro = PomodoroService.shared
        guard pomodoro.isDynamicIslandEnabled else { return false }
        if isExpanded || isPinned || isHovered { return true }
        if !pomodoro.isDynamicIslandAutoHide { return true }
        return pomodoro.state != .idle
    }

    public func onMouseEnter() {
        collapseWorkItem?.cancel()
        collapseWorkItem = nil
        isHovered = true
        panel?.updatePanelPosition()
    }

    public func onMouseExit() {
        collapseWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            self.isHovered = false
            if !self.isPinned && self.isExpanded {
                self.collapse()
            } else {
                self.panel?.updatePanelPosition()
            }
        }
        collapseWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: item)
    }

    public func togglePin() {
        isPinned.toggle()
        if isPinned && !isExpanded {
            expand()
        } else {
            panel?.updatePanelPosition()
        }
    }

    public func expand() {
        collapseWorkItem?.cancel()
        collapseWorkItem = nil
        panel?.prepareForExpansion()
        withAnimation(.spring(response: 0.36, dampingFraction: 0.78)) {
            isExpanded = true
        }
    }

    public func collapse() {
        collapseWorkItem?.cancel()
        collapseWorkItem = nil
        isPinned = false
        withAnimation(.spring(response: 0.36, dampingFraction: 0.78)) {
            isExpanded = false
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.32) { [weak self] in
            guard let self = self, !self.isExpanded else { return }
            self.panel?.finishCollapse()
        }
    }
}
