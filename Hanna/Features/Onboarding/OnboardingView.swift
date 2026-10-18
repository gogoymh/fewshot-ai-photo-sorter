import Photos
import SwiftData
import SwiftUI

/// 첫 실행: 소개 → 사진 권한 → 클래스 만들기 → (선택) 모델 받기
struct OnboardingView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(PhotoLibrary.self) private var library
    @Environment(LabelStore.self) private var labels
    @Environment(EmbeddingModelStore.self) private var modelStore
    @Query(sort: \PhotoClass.sortOrder) private var classes: [PhotoClass]

    @State private var step = 0
    @State private var selected: [String] = []
    @State private var customName = ""

    var body: some View {
        VStack(spacing: 0) {
            // 4단계를 눈금자의 긴 눈금 4칸으로 보여 준다.
            GraduatedScale(value: Double(step + 1) / 4, ticks: 40, majorEvery: 10)
                .padding(.horizontal, 24)
                .padding(.top, 12)

            Group {
                switch step {
                case 0: intro
                case 1: permission
                case 2: classPicker
                default: modelStep
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .opacity))
        }
        .animation(.snappy, value: step)
    }

    // MARK: - 1. 소개

    private var intro: some View {
        VStack(alignment: .leading, spacing: 0) {
            EmbeddingFigure()
                .frame(maxWidth: .infinity)
                .frame(height: 260)
            Text("Swipe to organize your photos")
                .font(.display(.title))
                .padding(.top, 20)
            // 스토어 이름("사진 5장만 분류")과 같은 숫자를 쓴다. 설정에서 바꾸면 문구도 따라 바뀐다.
            Text("Sort just \(settings.minSamplesPerClass) photos per class yourself,\nand AI takes care of the rest")
                .font(.body)
                .foregroundStyle(Theme.muted)
                .padding(.top, 8)
            Text("It may make mistakes at first, but the more you sort, the more accurate it gets.")
                .font(.footnote)
                .foregroundStyle(Theme.muted)
                .padding(.top, 6)
            VStack(alignment: .leading, spacing: 0) {
                stepRow(1, "Look at photos one by one and tap a class", "Swipe up to skip")
                stepRow(2, "Once each class has \(settings.minSamplesPerClass) photos, the AI learns", "Everything runs on your device")
                stepRow(3, "Swipe through the AI's picks to review them", "The more you review, the smarter it gets")
            }
            .padding(.top, 24)
            Spacer(minLength: 16)
            primaryButton("Get Started") { step = 1 }
        }
        .padding(.horizontal, 24)
    }

    private func stepRow(_ number: Int, _ title: LocalizedStringKey, _ detail: LocalizedStringKey) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            Text(number, format: .number)
                .font(.display(.subheadline))
                .monospacedDigit()
                .frame(width: 16, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(detail).font(.caption).foregroundStyle(Theme.muted)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 12)
        .overlay(alignment: .top) { Rectangle().fill(Theme.rule).frame(height: 1) }
    }

    // MARK: - 2. 권한

    private var permission: some View {
        VStack(alignment: .leading, spacing: 16) {
            Spacer()
            Image(systemName: "photo.on.rectangle.angled")
                .font(.system(size: 44, weight: .ultraLight))
            Text("Photo Library Access")
                .font(.display(.title2))
            Text("Access is needed to show and sort the photos and videos in your library.\nYour photos never leave your device.")
                .font(.subheadline)
                .foregroundStyle(Theme.muted)
            privacyPromise
            if library.authorization == .denied || library.authorization == .restricted {
                Button("Allow in Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                }
                .buttonStyle(.ruleCompact)
            } else if library.isLimited {
                // '선택한 사진만 허용'도 진행은 되지만, 보관함 전체를 정리하려면 전체 접근이 필요하다고 분명히 알린다.
                Text("You allowed only some photos, so only those can be sorted. Allow full access in Settings to sort your whole library.")
                    .font(.footnote.weight(.semibold))
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                }
                .buttonStyle(.ruleCompact)
            }
            Spacer()
            if library.canRead {
                primaryButton("Next") { step = 2 }
            } else {
                primaryButton("Allow Photo Access") {
                    Task {
                        await library.requestAccess()
                        if library.canRead { step = 2 }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 24)
    }

    // MARK: - 3. 클래스

    private var classPicker: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 6) {
                Text("How do you want to sort?")
                    .font(.display(.title2))
                Text("Pick 2 or more. You can change them anytime.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.muted)
            }
            .padding(.top, 24)
            .padding(.horizontal, 24)

            ScrollView {
                FlowLayout(spacing: 8, lineSpacing: 8, alignment: .leading) {
                    ForEach(Array(allChoices.enumerated()), id: \.element.name) { position, choice in
                        let isSelected = selected.contains(choice.name)
                        let shape = RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous)
                        Button {
                            toggle(choice.name)
                        } label: {
                            HStack(spacing: 8) {
                                ClassGlyph(stored: choice.emoji)
                                    .font(.subheadline.weight(.medium))
                                Text(verbatim: choice.name)
                            }
                            .font(.body.weight(.semibold))
                            .padding(.horizontal, 14)
                            .frame(height: 46)
                            .foregroundStyle(isSelected ? Theme.paper : Theme.ink)
                            .background(shape.fill(isSelected ? Theme.ink : Theme.surface))
                            .overlay(shape.strokeBorder(Theme.rule, lineWidth: isSelected ? 0 : 1))
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("suggestion.\(position)")
                    }
                }
                .padding(.horizontal, 24)

                HStack {
                    TextField("Add your own", text: $customName)
                        .textFieldStyle(.roundedBorder)
                        .submitLabel(.done)
                        .onSubmit(addCustom)
                    Button("Add", action: addCustom)
                        .buttonStyle(.ruleCompact)
                        .disabled(customName.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                .padding(24)
            }

            Group {
                if selected.count > AppConfig.Free.maxClasses {
                    Text("The free plan includes up to \(AppConfig.Free.maxClasses) classes. Get Pro for more.")
                } else {
                    Text("\(selected.count) selected")
                }
            }
            .font(.footnote.weight(selected.count > AppConfig.Free.maxClasses ? .semibold : .regular))
            .monospacedDigit()
            .padding(.horizontal, 24)
            .foregroundStyle(selected.count > AppConfig.Free.maxClasses ? Theme.ink : Theme.muted)

            primaryButton("Next", disabled: selected.count < 2 || selected.count > AppConfig.Free.maxClasses) {
                createClasses()
                step = 3
            }
            .padding(.horizontal, 24)
        }
        .onAppear {
            if selected.isEmpty { selected = classes.map(\.name) }
        }
    }

    @State private var customChoices: [(name: String, emoji: String)] = []

    private var allChoices: [(name: String, emoji: String)] {
        PhotoClass.suggestions + customChoices
    }

    private func toggle(_ name: String) {
        if let index = selected.firstIndex(of: name) {
            selected.remove(at: index)
        } else {
            selected.append(name)
        }
    }

    private func addCustom() {
        let name = customName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        if !allChoices.contains(where: { $0.name == name }) {
            customChoices.append((name, "star"))
        }
        if !selected.contains(name) { selected.append(name) }
        customName = ""
    }

    private func createClasses() {
        let existing = Set(classes.map(\.name))
        for name in selected where !existing.contains(name) {
            let emoji = allChoices.first { $0.name == name }?.emoji ?? "star"
            let colorIndex = selected.firstIndex(of: name) ?? 0
            _ = labels.addClass(name: name, emoji: emoji, colorIndex: colorIndex)
        }
    }

    // MARK: - 4. 모델

    private var modelStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            Spacer()
            Image(systemName: "cpu")
                .font(.system(size: 44, weight: .ultraLight))
            Text("Get the AI Model")
                .font(.display(.title2))
            Text("Auto-sorting uses Google's EmbeddingGemma 2 model (\(ModelDownloadCard.sizeText)). Download it now so auto-sorting can start as soon as you've sorted a few photos.")
                .font(.subheadline)
                .foregroundStyle(Theme.muted)
            privacyPromise
            ModelDownloadCard()
                .padding(.top, 8)
            Spacer()
            // 자동 분류가 앱의 핵심이라 모델 다운로드는 건너뛸 수 없다. (용량은 위에서 알린다)
            // 다운로드는 백그라운드로 이어지므로 그동안 직접 분류를 시작할 수 있다.
            if modelStore.state == .notDownloaded {
                primaryButton("Download and Start") {
                    modelStore.startDownload()
                    settings.hasCompletedOnboarding = true
                }
            } else {
                primaryButton("Start") { settings.hasCompletedOnboarding = true }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 24)
    }

    /// 사진이 기기 밖으로 나가지 않고 AI도 기기 안에서 돈다는 약속 (권한·모델 화면)
    private var privacyPromise: some View {
        Label {
            Text("Your photos never leave your phone, and the AI runs entirely on it.")
                .font(.footnote.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: "lock.shield.fill")
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Theme.panelRadius, style: .continuous).fill(Theme.surface))
    }

    // MARK: -

    private func primaryButton(_ title: LocalizedStringKey, disabled: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
        }
        .buttonStyle(.ink)
        .disabled(disabled)
        .accessibilityIdentifier("onboarding.primary")
        .padding(.bottom, 16)
    }
}
