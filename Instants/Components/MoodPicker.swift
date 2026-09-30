import SwiftUI
import InstantsKit

/// Quick mood chooser — a short fixed set rather than the full emoji
/// keyboard, so it's one tap and always renders cleanly on the widget.
struct MoodPicker: View {
    let current: String?
    let onSelect: (String?) -> Void

    static let options = ["😊", "😴", "🔥", "🥳", "😎", "🤔", "😢", "😡", "🤒", "❤️"]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("How are you feeling?")
                .font(.headline)
                .foregroundStyle(Theme.bone)

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 5), spacing: 10) {
                ForEach(Self.options, id: \.self) { emoji in
                    Button {
                        onSelect(emoji)
                    } label: {
                        Text(emoji)
                            .font(.system(size: 30))
                            .frame(maxWidth: .infinity)
                            .frame(height: 52)
                            .background(Theme.slate)
                            .overlay(
                                RoundedRectangle(cornerRadius: Theme.controlRadius)
                                    .stroke(current == emoji ? Theme.flash : Theme.line, lineWidth: current == emoji ? 2 : 1)
                            )
                            .clipShape(RoundedRectangle(cornerRadius: Theme.controlRadius))
                    }
                    .buttonStyle(.plain)
                }
            }

            if current != nil {
                Button("Clear mood") { onSelect(nil) }
                    .font(.subheadline)
                    .foregroundStyle(Theme.fog)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.carbon)
        .presentationDetents([.height(current == nil ? 230 : 270)])
        .presentationDragIndicator(.visible)
    }
}
