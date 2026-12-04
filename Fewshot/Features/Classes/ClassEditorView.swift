import SwiftData
import SwiftUI

/// 클래스 추가/수정 시트
struct ClassEditorView: View {
    /// nil이면 새로 만든다.
    let photoClass: PhotoClass?

    @Environment(\.dismiss) private var dismiss
    @Environment(LabelStore.self) private var labels
    @Query private var classes: [PhotoClass]

    @State private var name = ""
    /// 클래스 아이콘 (SF Symbol 이름)
    @State private var emoji = PhotoClass.symbolChoices[0]
    @State private var colorIndex = 0
    @FocusState private var nameFocused: Bool

    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var isDuplicate: Bool {
        classes.contains { $0.id != photoClass?.id && $0.name == trimmedName }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 12) {
                        ClassGlyph(stored: emoji)
                            .font(.title2.weight(.medium))
                            .frame(width: 56, height: 56)
                            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.rule, lineWidth: 1))
                        TextField("Class name (e.g. Food)", text: $name)
                            .font(.title3.weight(.semibold))
                            .focused($nameFocused)
                            .submitLabel(.done)
                    }
                    if isDuplicate {
                        Text("A class with this name already exists.")
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }

                Section("Icon") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 6), spacing: 10) {
                        ForEach(PhotoClass.symbolChoices, id: \.self) { choice in
                            let isSelected = choice == emoji
                            Button {
                                emoji = choice
                            } label: {
                                Image(systemName: choice)
                                    .font(.title3)
                                    .frame(width: 44, height: 44)
                                    .foregroundStyle(isSelected ? Theme.paper : Theme.ink)
                                    .background(
                                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                                            .fill(isSelected ? Theme.ink : .clear)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 4)
                }

                if photoClass == nil {
                    Section("Suggestions") {
                        FlowLayout(spacing: 8, alignment: .leading) {
                            ForEach(PhotoClass.suggestions, id: \.name) { suggestion in
                                Button {
                                    name = suggestion.name
                                    emoji = suggestion.emoji
                                } label: {
                                    Label {
                                        Text(verbatim: suggestion.name)
                                    } icon: {
                                        ClassGlyph(stored: suggestion.emoji)
                                    }
                                }
                                .buttonStyle(.ruleCompact)
                                .disabled(classes.contains { $0.name == suggestion.name })
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
            .navigationTitle(photoClass == nil ? Text("New Class") : Text("Edit Class"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .disabled(trimmedName.isEmpty || isDuplicate)
                }
            }
            .onAppear {
                if let photoClass {
                    name = photoClass.name
                    // 예전 버전에서 이모지로 저장된 클래스는 같은 뜻의 심볼로 바꿔 둔다.
                    emoji = PhotoClass.symbolName(for: photoClass.emoji) ?? photoClass.emoji
                    colorIndex = photoClass.colorIndex
                } else {
                    colorIndex = classes.count
                    nameFocused = true
                }
            }
        }
    }

    private func save() {
        if let photoClass {
            labels.updateClass(photoClass, name: trimmedName, emoji: emoji, colorIndex: colorIndex)
        } else {
            _ = labels.addClass(name: trimmedName, emoji: emoji, colorIndex: colorIndex)
        }
        dismiss()
    }
}
