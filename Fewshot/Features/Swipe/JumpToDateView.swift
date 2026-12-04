import SwiftUI

/// 분류 덱을 원하는 날짜로 옮긴다. 지나친 사진은 건너뛰기로 표시하지 않고 미분류로 남긴다.
struct JumpToDateView: View {
    let onJump: (Date) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(PhotoLibrary.self) private var library
    @State private var date: Date

    /// - Parameter current: 지금 보고 있는 사진의 날짜 (처음 선택값)
    init(current: Date?, onJump: @escaping (Date) -> Void) {
        self.onJump = onJump
        _date = State(initialValue: current ?? .now)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                if let range = library.dateRange {
                    DatePicker("Jump to date", selection: $date, in: range, displayedComponents: .date)
                        .datePickerStyle(.graphical)
                        .labelsHidden()
                }
                Text("Photos you jump over stay unsorted. They come back after the rest, and the AI can still sort them.")
                    .font(.footnote)
                    .foregroundStyle(Theme.muted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Spacer(minLength: 0)
                Button {
                    onJump(date)
                    dismiss()
                } label: {
                    Text("Start sorting from here")
                }
                .buttonStyle(.ink)
                .accessibilityIdentifier("jump.confirm")
            }
            .padding()
            .navigationTitle("Jump to date")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }
}
