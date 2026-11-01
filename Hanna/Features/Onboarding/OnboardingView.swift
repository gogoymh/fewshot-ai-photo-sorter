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
        GeometryReader { proxy in
            pages
                // iPad에서 iPhone 앱 창으로 열리면 위쪽 안전 영역이 없어서 왼쪽 위 창 버튼이 눈금자를 가린다.
                // (iPhone은 상태 막대 때문에 항상 20pt 이상이다)
                .padding(.top, proxy.safeAreaInsets.top < 20 ? 20 : 0)
        }
    }

    private var pages: some View {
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
        VStack(spacing: 0) {
            ViewThatFits(in: .vertical) {
                introContent(showsFigure: true)
                // 낮은 화면(iPad에서 열린 iPhone 앱 창은 375×667pt)에서는 그림을 빼서 글과 단계가 한 화면에 모두 보이게 한다.
                introContent(showsFigure: false)
                ScrollView { introContent(showsFigure: false) }
                    .scrollBounceBehavior(.basedOnSize)
            }
            primaryButton("Get Started") { step = 1 }
        }
        .padding(.horizontal, 24)
    }

    private func introContent(showsFigure: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if showsFigure {
                // 남는 높이만큼 그림이 커진다(최대 260).
                EmbeddingFigure()
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: 140, maxHeight: 260)
                    .layoutPriority(1)
            }
            Text("Swipe to organize your photos")
                .font(.display(.title))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 20)
            // 스토어 이름("사진 5장만 분류")과 같은 숫자를 쓴다. 설정에서 바꾸면 문구도 따라 바뀐다.
            Text("Sort just \(settings.minSamplesPerClass) photos per class yourself,\nand AI takes care of the rest")
                .font(.body)
                .foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8)
            Text("It may make mistakes at first, but the more you sort, the more accurate it gets.")
                .font(.footnote)
                .foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 6)
            VStack(alignment: .leading, spacing: 0) {
                stepRow(1, "Look at photos one by one and tap a class", "Swipe up to skip")
                stepRow(2, "Once each class has \(settings.minSamplesPerClass) photos, the AI learns", "Everything runs on your device")
                stepRow(3, "Swipe through the AI's picks to review them", "The more you review, the smarter it gets")
            }
            .padding(.top, 24)
            Spacer(minLength: 16)
        }
    }

    private func stepRow(_ number: Int, _ title: LocalizedStringKey, _ detail: LocalizedStringKey) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            Text(number, format: .number)
                .font(.display(.subheadline))
                .monospacedDigit()
                .frame(width: 16, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
                Text(detail).font(.caption).foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 12)
        .overlay(alignment: .top) { Rectangle().fill(Theme.rule).frame(height: 1) }
    }

    // MARK: - 2. 권한

    private var permission: some View {
        VStack(spacing: 0) {
            fitting {
                VStack(alignment: .leading, spacing: 16) {
                    Spacer(minLength: 0)
                    Image(systemName: "photo.on.rectangle.angled")
                        .font(.system(size: 44, weight: .ultraLight))
                    Text("Photo Library Access")
                        .font(.display(.title2))
                    Text("Access is needed to show and sort the photos and videos in your library.\nYour photos never leave your device.")
                        .font(.subheadline)
                        .foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                    privacyPromise
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            // 버튼은 시스템 권한 창을 띄우기만 하고, 허용하든 거부하든 다음 단계로 넘어간다.
            // 거부한 뒤 다시 허용해 달라고 하거나 버튼에 '허용'을 쓰면 심사에서 반려된다. (가이드라인 5.1.1(iv), 2026-10-30)
            primaryButton("Continue") {
                Task {
                    if library.authorization == .notDetermined {
                        await library.requestAccess()
                    }
                    step = 2
                }
            }
        }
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
        VStack(spacing: 0) {
            fitting {
                VStack(alignment: .leading, spacing: 16) {
                    Spacer(minLength: 0)
                    Image(systemName: "cpu")
                        .font(.system(size: 44, weight: .ultraLight))
                    Text("Get the AI Model")
                        .font(.display(.title2))
                    // 심사에서 '제3자 AI 서비스로 데이터를 보낸다'고 오해하지 않도록, 모델을 어디서 받고 사진이 어디로도 가지 않는다는 것을 밝힌다.
                    // (가이드라인 5.1.1(i)·5.1.2(i), 2026-10-30)
                    Text("Auto-sorting uses Google's EmbeddingGemma 2 model (\(ModelDownloadCard.sizeText)), downloaded once from Hugging Face. The model runs only on this device, so your photos are never sent to Google, Hugging Face, or any other AI service.")
                        .font(.subheadline)
                        .foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                    privacyPromise
                    ModelDownloadCard()
                        .padding(.top, 8)
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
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

    /// 화면에 다 들어가면 그대로 두고, 넘치면(작은 화면, 큰 글자) 스크롤한다. 아래 버튼은 스크롤 밖에 둔다.
    private func fitting<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        let content = content()
        return ViewThatFits(in: .vertical) {
            content
            ScrollView { content }
                .scrollBounceBehavior(.basedOnSize)
        }
    }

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
