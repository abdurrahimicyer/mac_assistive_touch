import SwiftUI
import AppKit

@MainActor
public final class OrbViewModel: ObservableObject {
    @Published public var isHovered: Bool = false
    @Published public var isDragging: Bool = false
    @Published public var isDimmed: Bool = false
    @Published public var isMenuPresented: Bool = false {
        didSet {
            // Menü kapandığında rölanti/gizlenme sayacını yeniden başlat
            if oldValue && !isMenuPresented {
                startIdleTimer()
            }
        }
    }
    @Published public var isPeekHidden: Bool = false

    public weak var panel: NSPanel?
    public var onToggleMenu: (() -> Void)?
    public var onRequestDismissMenu: (() -> Void)?

    private var idleTimer: Timer?
    private var idleDelay: TimeInterval {
        let saved = UserDefaults.standard.double(forKey: "OrbIdleDelay")
        return saved >= 1.0 ? saved : 2.5
    }
    private let margin: CGFloat = 8.0
    private var initialWindowOrigin: CGPoint = .zero
    /// Sürükleme başlangıcındaki imleç konumu (ekran koordinatı)
    private var dragStartMouseLocation: CGPoint?
    /// Sürükleme bittikten hemen sonra gelen tık olaylarını yok saymak için
    private var lastDragEndDate: Date = .distantPast

    // Ayarlar: SettingsView ile aynı anahtarlar ve varsayılanlar
    public static let autoHideKey = "EnableEdgeAutoHide"
    public static let magneticSnapKey = "EnableMagneticSnap"

    private var isAutoHideEnabled: Bool {
        UserDefaults.standard.object(forKey: Self.autoHideKey) as? Bool ?? true
    }

    private var isMagneticSnapEnabled: Bool {
        UserDefaults.standard.object(forKey: Self.magneticSnapKey) as? Bool ?? true
    }

    public var didJustFinishDrag: Bool {
        Date().timeIntervalSince(lastDragEndDate) < 0.3
    }

    private var isSnappedToLeft: Bool = false

    public init() {
        startIdleTimer()

        // Ayarlardan Auto-Hide açılıp kapandığında anında tepki ver
        NotificationCenter.default.addObserver(
            forName: .autoHidePreferenceChanged,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self = self else { return }
                let isEnabled = self.isAutoHideEnabled
                if !isEnabled && self.isPeekHidden {
                    self.unpeek(animated: true)
                    self.wakeUp(animated: true)
                } else if isEnabled {
                    self.startIdleTimer()
                }
            }
        }
    }

    public func onMouseEntered() {
        isHovered = true
        wakeUp(animated: true)
    }

    public func onMouseExited() {
        isHovered = false
        startIdleTimer()
    }

    public func setHovered(_ hovered: Bool) {
        if hovered {
            onMouseEntered()
        } else {
            onMouseExited()
        }
    }

    public func wakeUp(animated: Bool = true) {
        idleTimer?.invalidate()
        idleTimer = nil

        if isPeekHidden {
            unpeek(animated: animated)
        }

        withAnimation(.easeInOut(duration: 0.2)) {
            isDimmed = false
        }
    }

    /// İmleç gerçekten orb'un üzerinde mi? (Pencere imlecin altında hareket ettiğinde
    /// mouseExited / onHover güvenilir tetiklenmediği için `isHovered` yerine kullanılır.)
    private var isMouseOverOrb: Bool {
        guard let panel = panel else { return false }
        return panel.frame.contains(NSEvent.mouseLocation)
    }

    public func startIdleTimer() {
        idleTimer?.invalidate()
        guard !isDragging && !isMenuPresented else { return }

        idleTimer = Timer.scheduledTimer(withTimeInterval: idleDelay, repeats: false) { [weak self] _ in
            Task { @MainActor in
                guard let self = self else { return }
                guard !self.isDragging && !self.isMenuPresented else { return }
                if self.isMouseOverOrb {
                    // İmleç hâlâ üzerinde: biraz sonra tekrar dene
                    self.startIdleTimer()
                    return
                }
                if self.isHovered { self.isHovered = false }

                withAnimation(.easeInOut(duration: 0.5)) {
                    self.isDimmed = true
                }
                if self.isAutoHideEnabled {
                    self.peek()
                }
            }
        }
    }

    /// SwiftUI DragGesture'ın translation değeri pencereye göredir; pencere imleçle
    /// birlikte hareket ettiği için bu değer sıfıra yakın kalır (geride kalma ve
    /// onEnded'in hiç tetiklenmemesi). Bu yüzden konum doğrudan ekran
    /// koordinatındaki imleçten (NSEvent.mouseLocation) hesaplanır.
    public func onDragChanged(translation: CGSize) {
        guard let panel = panel else { return }
        let mouse = NSEvent.mouseLocation

        if dragStartMouseLocation == nil {
            // İlk olayda pencere henüz kımıldamadı: translation doğru, başlangıcı geri hesapla
            dragStartMouseLocation = CGPoint(
                x: mouse.x - translation.width,
                y: mouse.y + translation.height
            )
            initialWindowOrigin = panel.frame.origin
        }
        guard let start = dragStartMouseLocation else { return }

        let dx = mouse.x - start.x
        let dy = mouse.y - start.y

        if !isDragging {
            guard hypot(dx, dy) > 4 else { return }
            singleTapWorkItem?.cancel()
            singleTapWorkItem = nil
            wakeUp(animated: false)
            isDragging = true
            onRequestDismissMenu?()
            installMouseUpMonitors()
        }

        panel.setFrameOrigin(CGPoint(x: initialWindowOrigin.x + dx, y: initialWindowOrigin.y + dy))
    }

    // SwiftUI DragGesture.onEnded, pencere imlecin altında taşınırken her zaman
    // tetiklenmeyebiliyor; bırakma anını AppKit seviyesinde de yakalıyoruz.
    private var mouseUpMonitors: [Any] = []

    private func installMouseUpMonitors() {
        removeMouseUpMonitors()
        if let local = NSEvent.addLocalMonitorForEvents(matching: .leftMouseUp, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.onDragEnded() }
            return event
        }) {
            mouseUpMonitors.append(local)
        }
        if let global = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseUp, handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.onDragEnded() }
        }) {
            mouseUpMonitors.append(global)
        }
    }

    private func removeMouseUpMonitors() {
        mouseUpMonitors.forEach { NSEvent.removeMonitor($0) }
        mouseUpMonitors.removeAll()
    }

    public func onDragEnded() {
        dragStartMouseLocation = nil
        removeMouseUpMonitors()
        guard isDragging else { return }
        isDragging = false
        lastDragEndDate = Date()
        if isMagneticSnapEnabled {
            snapToNearestEdge()
        } else {
            clampToScreen()
        }
        startIdleTimer()
    }

    /// Manyetik yapışma kapalıyken butonu yalnızca ekran sınırları içinde tutar.
    public func clampToScreen() {
        guard let panel = panel,
              let screen = panel.screen ?? NSScreen.main ?? NSScreen.screens.first else { return }
        let screenFrame = screen.visibleFrame
        let orbFrame = panel.frame
        let x = min(max(orbFrame.minX, screenFrame.minX + margin), screenFrame.maxX - orbFrame.width - margin)
        let y = min(max(orbFrame.minY, screenFrame.minY + margin), screenFrame.maxY - orbFrame.height - margin)
        guard x != orbFrame.minX || y != orbFrame.minY else { return }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.2
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().setFrame(NSRect(origin: CGPoint(x: x, y: y), size: panel.frame.size), display: true)
        }
    }

    public func snapToNearestEdge() {
        guard let panel = panel else { return }
        let currentScreen = panel.screen ?? NSScreen.main ?? NSScreen.screens.first
        guard let screen = currentScreen else { return }

        let screenFrame = screen.visibleFrame
        let orbFrame = panel.frame

        let distanceToLeft = abs(orbFrame.minX - screenFrame.minX)
        let distanceToRight = abs(screenFrame.maxX - orbFrame.maxX)

        let targetX: CGFloat
        if distanceToLeft < distanceToRight {
            targetX = screenFrame.minX + margin
            isSnappedToLeft = true
        } else {
            targetX = screenFrame.maxX - orbFrame.width - margin
            isSnappedToLeft = false
        }

        let minY = screenFrame.minY + margin
        let maxY = screenFrame.maxY - orbFrame.height - margin
        let targetY = min(max(orbFrame.minY, minY), maxY)

        let targetOrigin = CGPoint(x: targetX, y: targetY)

        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.28
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().setFrame(NSRect(origin: targetOrigin, size: panel.frame.size), display: true)
        }
    }

    // MARK: - Peek & Hide (Kenara Gömülme & Çıkma)
    private func peek() {
        guard let panel = panel else { return }
        let currentScreen = panel.screen ?? NSScreen.main ?? NSScreen.screens.first
        guard let screen = currentScreen else { return }

        let screenFrame = screen.visibleFrame
        let orbFrame = panel.frame

        // Hangi kenara daha yakın olduğunu dinamik doğrula
        let distanceToLeft = abs(orbFrame.minX - screenFrame.minX)
        let distanceToRight = abs(screenFrame.maxX - orbFrame.maxX)
        isSnappedToLeft = (distanceToLeft < distanceToRight)

        // Bu kenarın ötesinde başka bir monitör varsa, gömülen kısım o monitörde
        // görünür. Bu durumda gömülme yapılmaz; buton yalnızca soluklaşır.
        if Self.isEdgeShared(screen: screen, leftEdge: isSnappedToLeft, orbFrame: orbFrame) {
            return
        }

        // Ekranda rahatça dokunulabilecek şık 20pt genişliğinde bir tutamaç bırak
        let visibleTabWidth: CGFloat = 20.0
        let peekX: CGFloat
        if isSnappedToLeft {
            peekX = screenFrame.minX - (orbFrame.width - visibleTabWidth)
        } else {
            peekX = screenFrame.maxX - visibleTabWidth
        }

        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.35
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            panel.animator().setFrame(NSRect(origin: CGPoint(x: peekX, y: panel.frame.origin.y), size: panel.frame.size), display: true)
        }

        withAnimation(.spring(response: 0.35, dampingFraction: 0.75)) {
            self.isPeekHidden = true
        }
    }

    /// `screen` ekranının sol/sağ kenarına, orb'un dikey aralığında bitişik başka bir ekran var mı?
    static func isEdgeShared(screen: NSScreen, leftEdge: Bool, orbFrame: NSRect) -> Bool {
        let edgeX = leftEdge ? screen.frame.minX : screen.frame.maxX
        return NSScreen.screens.contains { other in
            guard other != screen else { return false }
            let touches = leftEdge
                ? abs(other.frame.maxX - edgeX) < 1
                : abs(other.frame.minX - edgeX) < 1
            let overlapsVertically = other.frame.maxY > orbFrame.minY && other.frame.minY < orbFrame.maxY
            return touches && overlapsVertically
        }
    }

    public func unpeek(animated: Bool = true) {
        guard isPeekHidden else { return }

        withAnimation(.spring(response: 0.3, dampingFraction: 0.75)) {
            self.isPeekHidden = false
        }

        guard let panel = panel else { return }
        let currentScreen = panel.screen ?? NSScreen.main ?? NSScreen.screens.first
        guard let screen = currentScreen else { return }

        let screenFrame = screen.visibleFrame
        let orbFrame = panel.frame

        let targetX: CGFloat = isSnappedToLeft ? (screenFrame.minX + margin) : (screenFrame.maxX - orbFrame.width - margin)
        let minY = screenFrame.minY + margin
        let maxY = screenFrame.maxY - orbFrame.height - margin
        let targetY = min(max(orbFrame.minY, minY), maxY)
        let targetOrigin = CGPoint(x: targetX, y: targetY)

        if animated {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.25
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                panel.animator().setFrame(NSRect(origin: targetOrigin, size: panel.frame.size), display: true)
            }
        } else {
            panel.setFrameOrigin(targetOrigin)
        }
    }

    // MARK: - Jestler (Gestures)
    private var singleTapWorkItem: DispatchWorkItem?

    public func handleSingleTap() {
        guard !isDragging && !didJustFinishDrag else { return }
        if isPeekHidden {
            // Kenara saklanmışken dokunulduğunda doğrudan dışarı fırlasın ve uyansın
            unpeek(animated: true)
            wakeUp(animated: true)
            return
        }

        singleTapWorkItem?.cancel()
        let gestures = OrbGestureService.shared
        let action = gestures.action(for: .singleTap)

        // Çift tıka eylem atanmamışsa beklemeye gerek yok: tek tık anında çalışır
        if gestures.action(for: .doubleTap) == .none {
            run(action)
            return
        }

        let workItem = DispatchWorkItem { [weak self] in
            Task { @MainActor in
                self?.run(action)
            }
        }
        singleTapWorkItem = workItem
        // Çift tıklama eşiği: 0.22 saniye içinde ikinci tık gelmezse tek tık eylemi çalışır
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.22, execute: workItem)
    }

    public func toggleMenu() {
        if isPeekHidden {
            unpeek(animated: false)
        }
        wakeUp(animated: false)
        onToggleMenu?()
    }

    public func onDoubleTap() {
        guard !isDragging && !didJustFinishDrag else { return }
        let action = OrbGestureService.shared.action(for: .doubleTap)
        guard action != .none else { return }

        // Tek tık zamanlayıcısını iptal et -> tek tık eylemi HİÇ çalışmaz
        singleTapWorkItem?.cancel()
        singleTapWorkItem = nil
        run(action)
    }

    public func onLongPress() {
        guard !isDragging && !didJustFinishDrag else { return }
        let action = OrbGestureService.shared.action(for: .longPress)
        guard action != .none else { return }

        singleTapWorkItem?.cancel()
        singleTapWorkItem = nil
        run(action)
    }

    /// Bir jest eylemini orb bağlamında çalıştırır.
    private func run(_ action: OrbGestureAction) {
        switch action {
        case .none:
            return
        case .toggleHub:
            toggleMenu()
            return
        case .screenshot:
            // Menünün ekrandan tamamen kaybolması için 0.18 sn pay bırak
            onRequestDismissMenu?()
            wakeUp(animated: false)
            SystemActionService.shared.performHapticFeedback()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
                Task { @MainActor in
                    OrbGestureService.shared.perform(.screenshot)
                }
            }
        default:
            wakeUp(animated: false)
            SystemActionService.shared.performHapticFeedback()
            OrbGestureService.shared.perform(action)
            startIdleTimer()
        }
    }
}
