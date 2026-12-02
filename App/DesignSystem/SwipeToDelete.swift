import SwiftUI

/// Arrastar o card para a esquerda mostra "Apagar" (como no app Mail). Arrastar até o fim já pede a confirmação.
/// Só reage a gesto horizontal, então a rolagem da tela continua normal.
struct SwipeToDelete: ViewModifier {
    var enabled = true
    var label = "Apagar"
    var onDelete: () -> Void
    @State private var offset: CGFloat = 0
    @State private var open = false
    private let reveal: CGFloat = 92
    private let full: CGFloat = 170

    func body(content: Content) -> some View {
        if !enabled { content } else {
            ZStack(alignment: .trailing) {
                // Fundo vermelho com o botão (só aparece enquanto o card é arrastado).
                if offset < 0 {
                    Button { close(); onDelete() } label: {
                        VStack(spacing: 4) { Image(systemName: "trash.fill").font(.system(size: 18, weight: .semibold)); Text(label).font(.caption.bold()) }
                            .foregroundStyle(.white).frame(width: max(reveal, -offset - 8)).frame(maxHeight: .infinity)
                    }
                    .background(Color.red.gradient, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .transition(.opacity)
                    .accessibilityLabel(label)
                }
                content
                    .offset(x: offset)
                    .simultaneousGesture(
                        DragGesture(minimumDistance: 24)
                            .onChanged { v in
                                guard abs(v.translation.width) > abs(v.translation.height) * 1.6 else { return }
                                let base: CGFloat = open ? -reveal : 0
                                offset = min(0, base + v.translation.width)
                            }
                            .onEnded { v in
                                guard abs(v.translation.width) > abs(v.translation.height) * 1.6 else { if !open { close() }; return }
                                let end = (open ? -reveal : 0) + v.predictedEndTranslation.width
                                if end < -full { close(); onDelete() }
                                else if end < -reveal / 2 { withAnimation(.spring(duration: 0.3)) { offset = -reveal; open = true } }
                                else { close() }
                            }
                    )
                    .onTapGesture { if open { close() } }
            }
            .accessibilityAction(named: Text(label)) { onDelete() }
        }
    }
    private func close() { withAnimation(.spring(duration: 0.3)) { offset = 0; open = false } }
}

extension View {
    func swipeToDelete(enabled: Bool = true, label: String = "Apagar", _ onDelete: @escaping () -> Void) -> some View {
        modifier(SwipeToDelete(enabled: enabled, label: label, onDelete: onDelete))
    }
}
