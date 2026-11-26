import SwiftUI

/// A segmented control: a faint grey track, the chosen option on a white thumb that slides.
/// (The system `Picker(.segmented)` cannot be restyled.)
struct PillSegmented<Value: Hashable>: View {
    @Binding var selection: Value
    let options: [Value]
    let title: (Value) -> String
    @Namespace private var thumb

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.self) { option in
                let isSelected = option == selection
                Button {
                    withAnimation(.snappy(duration: 0.25)) { selection = option }
                } label: {
                    Text(title(option))
                        .font(AppFont.text(14, weight: .bold, relativeTo: .subheadline))
                        .lineLimit(1)
                        .foregroundStyle(isSelected ? Palette.ink : Palette.muted)
                        .frame(maxWidth: .infinity, minHeight: 32)
                        .background {
                            if isSelected {
                                RoundedRectangle(cornerRadius: 9)
                                    .fill(Palette.surface)
                                    .smallShadow()
                                    .matchedGeometryEffect(id: "thumb", in: thumb)
                            }
                        }
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(3)
        .background(Palette.fill, in: .rect(cornerRadius: 12))
    }
}
