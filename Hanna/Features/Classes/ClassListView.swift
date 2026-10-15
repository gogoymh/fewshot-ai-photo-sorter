import SwiftData
import SwiftUI

/// 클래스 관리 (설정 > 클래스)
struct ClassListView: View {
    @Environment(LabelStore.self) private var labels
    @Environment(PurchaseManager.self) private var purchases
    @Environment(ClassificationEngine.self) private var engine
    @Environment(AppSettings.self) private var settings
    @Query(sort: \PhotoClass.sortOrder) private var classes: [PhotoClass]

    @State private var editing: PhotoClass?
    @State private var showNew = false
    @State private var showPaywall = false
    @State private var pendingDelete: PhotoClass?
    @State private var counts: [UUID: Int] = [:]

    var body: some View {
        List {
            Section {
                ForEach(classes) { photoClass in
                    Button {
                        editing = photoClass
                    } label: {
                        row(photoClass)
                    }
                    .buttonStyle(.plain)
                    .swipeActions {
                        Button("Delete", role: .destructive) { pendingDelete = photoClass }
                    }
                }
                .onMove(perform: move)
            } footer: {
                Text(verbatim: footer)
            }

            Section {
                Button {
                    if !purchases.isPro, classes.count >= AppConfig.Free.maxClasses {
                        showPaywall = true
                    } else {
                        showNew = true
                    }
                } label: {
                    Label("Add Class", systemImage: "plus")
                }
            }
        }
        .navigationTitle("Classes")
        .toolbar { EditButton() }
        .onAppear { counts = engine.labeledCounts() }
        .onChange(of: engine.labelsVersion) { counts = engine.labeledCounts() }
        .sheet(item: $editing) { ClassEditorView(photoClass: $0) }
        .sheet(isPresented: $showNew) { ClassEditorView(photoClass: nil) }
        .sheet(isPresented: $showPaywall) { PaywallView() }
        .alert(
            "Delete “\(pendingDelete?.name ?? "")”?",
            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } })
        ) {
            Button("Delete", role: .destructive) {
                if let pendingDelete { labels.deleteClass(pendingDelete) }
                pendingDelete = nil
            }
            Button("Cancel", role: .cancel) { pendingDelete = nil }
        } message: {
            Text("Sorting records for \(counts[pendingDelete?.id ?? UUID()] ?? 0) photos in this class will be removed. Your photos and the album in the Photos app stay as they are.")
        }
    }

    private func row(_ photoClass: PhotoClass) -> some View {
        let count = counts[photoClass.id] ?? 0
        let required = settings.minSamplesPerClass
        return HStack(spacing: 12) {
            ClassGlyph(photoClass)
                .font(.body.weight(.medium))
                .frame(width: 40, height: 40)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.rule, lineWidth: 1))
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: photoClass.name).font(.body.weight(.semibold))
                if count >= required {
                    Text("\(count) samples")
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(Theme.muted)
                } else {
                    HStack(spacing: 8) {
                        TickCounter(count: count, total: required, width: 40)
                        Text("Samples: \(count)/\(required) · Getting ready to auto-sort")
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundStyle(Theme.muted)
                    }
                }
            }
            Spacer()
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
        .contentShape(Rectangle())
    }

    private var footer: String {
        if purchases.isPro {
            return String(localized: "Renaming a class also renames its album in the Photos app.")
        }
        return String(localized: "The free plan includes up to \(AppConfig.Free.maxClasses) classes. Pro is unlimited.")
    }

    private func move(from source: IndexSet, to destination: Int) {
        var ordered = classes
        ordered.move(fromOffsets: source, toOffset: destination)
        labels.reorderClasses(ordered)
    }
}
