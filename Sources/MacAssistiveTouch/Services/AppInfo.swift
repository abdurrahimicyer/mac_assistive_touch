import Foundation

/// Uygulama sürümü. Tek kaynak `build_app.sh` içinde üretilen Info.plist'tir;
/// `swift run` ile paket dışında çalışırken "dev" döner.
enum AppInfo {
    static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
    }
}
