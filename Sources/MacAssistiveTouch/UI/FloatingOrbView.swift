import SwiftUI

struct FloatingOrbView: View {
    @ObservedObject var viewModel: OrbViewModel
    @ObservedObject private var themeManager = ThemeManager.shared

    @AppStorage("OrbDimmedOpacity") private var dimmedOpacity: Double = 0.35
    @AppStorage(OrbGlyph.symbolKey) private var orbIconSymbol: String = ""

    private let orbSize: CGFloat = 42.0
    private let cornerRadius: CGFloat = 13.0

    private var isDark: Bool {
        themeManager.currentTheme == .dark
    }

    var body: some View {
        ZStack {
            // Dış Gövde: Frosted Glass Squircle (Light / Dark Uyumlu)
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(.ultraThinMaterial)
                .background(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(
                            isDark ?
                            Color.black.opacity(viewModel.isMenuPresented ? 0.75 : 0.55) :
                            Color.white.opacity(viewModel.isMenuPresented ? 0.85 : 0.65)
                        )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .stroke(
                            isDark ?
                            (viewModel.isMenuPresented ? Color.white.opacity(0.7) : Color.white.opacity(viewModel.isHovered ? 0.45 : 0.22)) :
                            (viewModel.isMenuPresented ? Color.black.opacity(0.40) : Color.black.opacity(viewModel.isHovered ? 0.25 : 0.12)),
                            lineWidth: viewModel.isMenuPresented ? 1.5 : 1.0
                        )
                )
                .shadow(color: Color.black.opacity(isDark ? 0.35 : 0.18), radius: 6, x: 0, y: 3)

            // İç İkon: Varsayılan çift halka veya kullanıcının seçtiği SF Symbol
            OrbGlyph(
                symbol: orbIconSymbol,
                color: (isDark ? Color.white : Color.black).opacity(viewModel.isMenuPresented ? 1.0 : 0.88)
            )
            .animation(.easeInOut(duration: 0.25), value: themeManager.currentTheme)
            .scaleEffect(
                viewModel.isDragging ? 0.90 : (
                    viewModel.isMenuPresented ? 1.10 : (
                        viewModel.isHovered ? 1.05 : 1.0
                    )
                )
            )
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: viewModel.isDragging)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: viewModel.isHovered)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: viewModel.isMenuPresented)
        }
        .frame(width: orbSize, height: orbSize)
        .preferredColorScheme(themeManager.currentTheme.colorScheme)
        .opacity((viewModel.isDimmed && !viewModel.isMenuPresented) ? (viewModel.isPeekHidden ? max(dimmedOpacity, 0.68) : dimmedOpacity) : 1.0)
        .animation(.easeInOut(duration: 0.3), value: viewModel.isDimmed)
        .onHover { hovering in
            viewModel.setHovered(hovering)
        }
        .gesture(
            DragGesture(minimumDistance: 3, coordinateSpace: .local)
                .onChanged { gesture in
                    viewModel.onDragChanged(translation: gesture.translation)
                }
                .onEnded { _ in
                    viewModel.onDragEnded()
                }
        )
        // Uzun Basma = Ekranı Kilitle
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.5)
                .onEnded { _ in
                    viewModel.onLongPress()
                }
        )
        // Çift Tıklama = Ekran Görüntüsü
        .simultaneousGesture(
            TapGesture(count: 2)
                .onEnded {
                    viewModel.onDoubleTap()
                }
        )
        // Tek Tıklama = Menü Aç/Kapat (Debounce ile Çift Tıktan Ayrıştırılmış)
        .simultaneousGesture(
            TapGesture(count: 1)
                .onEnded {
                    viewModel.handleSingleTap()
                }
        )
    }
}

/// Yüzen butonun iç ikonu. `symbol` boşsa varsayılan çift halka çizilir,
/// doluysa ilgili SF Symbol gösterilir. Ayarlar önizlemesi de bunu kullanır.
struct OrbGlyph: View {
    static let symbolKey = "OrbIconSymbol"

    let symbol: String
    let color: Color
    var scale: CGFloat = 1.0

    var body: some View {
        if !symbol.isEmpty, NSImage(systemSymbolName: symbol, accessibilityDescription: nil) != nil {
            Image(systemName: symbol)
                .font(.system(size: 19 * scale, weight: .semibold))
                .foregroundStyle(color)
                .frame(width: 26 * scale, height: 26 * scale)
        } else {
            ZStack {
                Circle()
                    .stroke(color, lineWidth: 2.0)
                    .frame(width: 24 * scale, height: 24 * scale)
                Circle()
                    .stroke(color, lineWidth: 2.0)
                    .frame(width: 11 * scale, height: 11 * scale)
            }
        }
    }
}
