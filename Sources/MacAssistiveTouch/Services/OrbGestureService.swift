import Foundation

/// Yüzen butonun (orb) üzerinde tanımlı jestler.
public enum OrbGesture: String, CaseIterable, Sendable {
    case singleTap
    case doubleTap
    case longPress

    /// UserDefaults anahtarı
    var storageKey: String {
        switch self {
        case .singleTap: return "OrbGestureSingleTap"
        case .doubleTap: return "OrbGestureDoubleTap"
        case .longPress: return "OrbGestureLongPress"
        }
    }

    /// Önceki sabit davranışla aynı varsayılanlar
    var defaultAction: OrbGestureAction {
        switch self {
        case .singleTap: return .toggleHub
        case .doubleTap: return .screenshot
        case .longPress: return .lockScreen
        }
    }
}

/// Bir jeste atanabilen eylem. UserDefaults'ta `rawValue` (String) olarak saklanır;
/// uygulama başlatma `app:<AppItem.id>` biçimindedir.
public enum OrbGestureAction: Hashable, Sendable {
    case none
    case toggleHub
    case screenshot
    case lockScreen
    case missionControl
    case toggleMute
    case togglePomodoro
    case openSettings
    case launchApp(UUID)

    /// Ayarlarda listelenen sabit eylemler (uygulamalar ayrıca eklenir).
    /// "Çöp sepetini boşalt" bilinçli olarak yok: yanlışlıkla tetiklenirse geri alınamaz.
    public static let builtIn: [OrbGestureAction] = [
        .toggleHub, .screenshot, .lockScreen, .missionControl,
        .toggleMute, .togglePomodoro, .openSettings, .none
    ]

    private static let appPrefix = "app:"

    public var rawValue: String {
        switch self {
        case .none: return "none"
        case .toggleHub: return "toggleHub"
        case .screenshot: return "screenshot"
        case .lockScreen: return "lockScreen"
        case .missionControl: return "missionControl"
        case .toggleMute: return "toggleMute"
        case .togglePomodoro: return "togglePomodoro"
        case .openSettings: return "openSettings"
        case .launchApp(let id): return Self.appPrefix + id.uuidString
        }
    }

    public init?(rawValue: String) {
        if rawValue.hasPrefix(Self.appPrefix) {
            guard let id = UUID(uuidString: String(rawValue.dropFirst(Self.appPrefix.count))) else { return nil }
            self = .launchApp(id)
            return
        }
        guard let match = Self.builtIn.first(where: { $0.rawValue == rawValue }) else { return nil }
        self = match
    }

    /// LanguageManager çeviri anahtarı (launchApp hariç; onun adı uygulamadan gelir)
    public var titleKey: String {
        switch self {
        case .none: return "gesture_action_none"
        case .toggleHub: return "gesture_action_toggle_hub"
        case .screenshot: return "action_screenshot"
        case .lockScreen: return "action_lock"
        case .missionControl: return "gesture_action_mission_control"
        case .toggleMute: return "action_mute"
        case .togglePomodoro: return "gesture_action_pomodoro"
        case .openSettings: return "gesture_action_settings"
        case .launchApp: return "gesture_action_launch_app"
        }
    }

    public var icon: String {
        switch self {
        case .none: return "nosign"
        case .toggleHub: return "square.grid.2x2.fill"
        case .screenshot: return "camera.fill"
        case .lockScreen: return "lock.fill"
        case .missionControl: return "rectangle.3.group.fill"
        case .toggleMute: return "speaker.slash.fill"
        case .togglePomodoro: return "timer"
        case .openSettings: return "gearshape.fill"
        case .launchApp: return "app.fill"
        }
    }
}

/// Jest → eylem eşlemelerini saklar ve eylemleri çalıştırır.
@MainActor
public final class OrbGestureService: ObservableObject {
    public static let shared = OrbGestureService()

    private init() {}

    public func action(for gesture: OrbGesture) -> OrbGestureAction {
        guard let raw = UserDefaults.standard.string(forKey: gesture.storageKey),
              let action = OrbGestureAction(rawValue: raw) else {
            return gesture.defaultAction
        }
        return action
    }

    public func setAction(_ action: OrbGestureAction, for gesture: OrbGesture) {
        objectWillChange.send()
        UserDefaults.standard.set(action.rawValue, forKey: gesture.storageKey)
    }

    /// `launchApp` için kayıtlı uygulamayı bulur; kategoriden silinmişse nil döner.
    public func appItem(for id: UUID) -> AppItem? {
        ConfigStorageService.shared.loadGroups()
            .flatMap(\.items)
            .first(where: { $0.id == id })
    }

    /// Menüye bağlı olmayan eylemleri çalıştırır. `toggleHub` ve ekran görüntüsünden
    /// önce menüyü kapatma gibi orb'a özgü işler `OrbViewModel` tarafından yapılır.
    public func perform(_ action: OrbGestureAction) {
        switch action {
        case .none, .toggleHub:
            break
        case .screenshot:
            SystemActionService.shared.takeScreenshot()
        case .lockScreen:
            SystemActionService.shared.lockScreen()
        case .missionControl:
            SystemActionService.shared.openMissionControl()
        case .toggleMute:
            SystemActionService.shared.toggleMute()
        case .togglePomodoro:
            PomodoroService.shared.toggle()
        case .openSettings:
            SettingsWindowController.shared.showSettings()
        case .launchApp(let id):
            if let item = appItem(for: id) {
                AppLauncherService.shared.launch(item: item)
            }
        }
    }
}
