import AVFoundation
import SwiftData
import SwiftUI

/// 세컨드 카메라: 클래스를 먼저 고르고 찍으면, 사진이 그 클래스로 분류된 채 보관함에 저장된다.
struct CameraTabView: View {
    @Environment(PurchaseManager.self) private var purchases
    @Query(sort: \PhotoClass.sortOrder) private var classes: [PhotoClass]

    @State private var target: PhotoClass?
    /// 이번 실행에서 클래스별로 찍어 저장한 장수
    @State private var savedCounts: [UUID: Int] = [:]
    @State private var showCameraDenied = false
    @State private var showClassEditor = false
    @State private var showPaywall = false

    private let isCameraAvailable = UIImagePickerController.isSourceTypeAvailable(.camera)
    private let columns = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Pick a class and shoot. Your photos are saved to your library already sorted.")
                        .font(.subheadline)
                        .foregroundStyle(Theme.muted)
                    if !isCameraAvailable {
                        Label("This device doesn't have a camera.", systemImage: "camera.badge.ellipsis")
                            .font(.footnote.weight(.semibold))
                    }
                    LazyVGrid(columns: columns, spacing: 10) {
                        ForEach(classes) { photoClass in
                            classTile(photoClass)
                                .tutorialTarget(photoClass.id == classes.first?.id ? .firstCameraTile : nil)
                        }
                        addTile
                    }
                    .tutorialTarget(.cameraClasses)
                }
                .padding(16)
            }
            .navigationTitle("Camera")
            .navigationBarTitleDisplayMode(.inline)
        }
        .fullScreenCover(item: $target) { photoClass in
            ClassCameraView(photoClass: photoClass) {
                savedCounts[photoClass.id, default: 0] += 1
            }
        }
        .alert("Camera access is off", isPresented: $showCameraDenied) {
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Taking photos into a class uses the camera. You can change this anytime in Settings.")
        }
        .sheet(isPresented: $showClassEditor) { ClassEditorView(photoClass: nil) }
        .sheet(isPresented: $showPaywall) { PaywallView() }
    }

    private func classTile(_ photoClass: PhotoClass) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.panelRadius, style: .continuous)
        return Button {
            open(photoClass)
        } label: {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    ClassGlyph(photoClass)
                        .font(.title3.weight(.light))
                    Spacer()
                    Image(systemName: "camera")
                        .font(.footnote)
                        .foregroundStyle(Theme.muted)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: photoClass.name)
                        .font(.display(.headline))
                        .lineLimit(1)
                    Group {
                        if let saved = savedCounts[photoClass.id], saved > 0 {
                            Text("\(saved) saved")
                        } else {
                            Text(verbatim: " ")
                        }
                    }
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(Theme.muted)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(shape.fill(Theme.surface))
            .overlay(shape.strokeBorder(Theme.rule, lineWidth: 1))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .disabled(!isCameraAvailable)
        .opacity(isCameraAvailable ? 1 : 0.4)
    }

    private var addTile: some View {
        Button {
            if !purchases.isPro, classes.count >= AppConfig.Free.maxClasses {
                showPaywall = true
            } else {
                showClassEditor = true
            }
        } label: {
            VStack(spacing: 8) {
                Image(systemName: "plus")
                    .font(.title3.weight(.light))
                Text("Add Class")
                    .font(.footnote.weight(.semibold))
            }
            .foregroundStyle(Theme.muted)
            .frame(maxWidth: .infinity, minHeight: 104)
            .background(
                RoundedRectangle(cornerRadius: Theme.panelRadius, style: .continuous)
                    .strokeBorder(Theme.rule, style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
            )
        }
        .buttonStyle(.plain)
    }

    private func open(_ photoClass: PhotoClass) {
        Task {
            switch AVCaptureDevice.authorizationStatus(for: .video) {
            case .authorized:
                target = photoClass
            case .notDetermined:
                // 방금 시스템 창에서 거부했다면 그 선택을 존중하고 아무것도 띄우지 않는다. (가이드라인 5.1.1(iv))
                if await AVCaptureDevice.requestAccess(for: .video) {
                    target = photoClass
                }
            default:
                // 이미 꺼 둔 상태에서 카메라를 쓰려고 할 때만, 왜 열리지 않는지와 설정 위치를 알린다.
                showCameraDenied = true
            }
        }
    }
}

/// 고른 클래스로 바로 저장되는 카메라.
/// 기본 카메라 화면을 그대로 쓰고, 한 장 저장할 때마다 카메라를 새로 열어 계속 찍을 수 있게 한다.
private struct ClassCameraView: View {
    let photoClass: PhotoClass
    let onSaved: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(PhotoLibrary.self) private var library
    @Environment(LabelStore.self) private var labels

    /// 바뀔 때마다 카메라를 새로 만든다. ('사진 사용' 확인 화면을 닫고 바로 다음 촬영으로)
    @State private var generation = 0
    @State private var savedCount = 0
    @State private var errorMessage: String?

    var body: some View {
        SystemCameraView(onCapture: handle, onCancel: { dismiss() })
            .id(generation)
            .ignoresSafeArea()
            .background(Color.black)
            .overlay(alignment: .top) { destinationLabel }
            .sensoryFeedback(.success, trigger: savedCount)
            .alert("Couldn't save to your photo library.", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
    }

    /// 찍은 사진이 들어갈 클래스. 저장할 때마다 장수가 올라간다.
    private var destinationLabel: some View {
        HStack(spacing: 6) {
            Image(systemName: savedCount > 0 ? "checkmark" : "arrow.down.to.line")
            ClassGlyph(photoClass)
            Text(verbatim: photoClass.name)
            if savedCount > 0 {
                Text(savedCount, format: .number)
                    .monospacedDigit()
                    .opacity(0.7)
            }
        }
        .font(.footnote.weight(.semibold))
        .foregroundStyle(.white)
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(.black.opacity(0.55)))
        .padding(.top, 60)
        .allowsHitTesting(false)
        .contentTransition(.numericText())
        .animation(.snappy, value: savedCount)
    }

    private func handle(_ capture: CameraCapture) {
        generation += 1
        Task {
            do {
                let asset = try await library.save(capture)
                labels.setLabel(asset: asset, classID: photoClass.id, source: .manual)
                savedCount += 1
                onSaved()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}
