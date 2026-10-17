import Foundation

/// 앱 전역 상수. 앱 이름/번들 ID/AdMob ID는 `Config/App.xcconfig`에서 바꾼다.
nonisolated enum AppConfig {
    static var bundleID: String { Bundle.main.bundleIdentifier ?? "com.minhyeong.albumate" }

    static var backgroundTaskID: String { "\(bundleID).classify" }

    enum Products {
        static var monthly: String { "\(AppConfig.bundleID).pro.monthly" }
        static var yearly: String { "\(AppConfig.bundleID).pro.yearly" }
        static var lifetime: String { "\(AppConfig.bundleID).pro.lifetime" }
        static var all: [String] { [monthly, yearly, lifetime] }
    }

    /// 앱 밖 문서. 개인정보처리방침·지원 페이지는 `release/site`를 GitHub Pages로 올린 것이다.
    enum Links {
        static let site = URL(string: "https://goyo-drive.github.io/albumate/")!
        static let privacyPolicy = URL(string: "https://goyo-drive.github.io/albumate/privacy/")!
        static let support = URL(string: "https://goyo-drive.github.io/albumate/support/")!
        /// 구독 이용약관은 Apple 표준 EULA를 쓴다.
        static let termsOfUse = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!
        static let contactEmail = "12ymh12@gmail.com"
    }

    enum Ads {
        /// Google 공식 테스트 네이티브 광고 단위. Info.plist 값이 비어 있을 때만 쓴다.
        static let testNativeAdUnitID = "ca-app-pub-3940256099942544/3986624511"

        static var nativeAdUnitID: String {
            let value = Bundle.main.object(forInfoDictionaryKey: "HannaNativeAdUnitID") as? String
            guard let value, !value.isEmpty, !value.hasPrefix("$(") else { return testNativeAdUnitID }
            return value
        }

        /// 사진 카드 몇 장마다 광고 카드를 끼워 넣을지
        static let cardInterval = 12
        /// 미리 로드해 둘 네이티브 광고 수
        static let preloadCount = 2
    }

    /// 무료 사용자 제한
    enum Free {
        static let maxClasses = 4
        /// AI가 분류해 검토를 기다리는 사진을 최대 몇 장까지 쌓아 두는지. 검토하면 다시 채운다.
        static let maxPendingReview = 100
        /// 검토 대기가 이만큼 줄면 다시 채운다.
        static let pendingRefillBatch = 10
    }

    enum Model {
        static let displayName = "EmbeddingGemma 2 (text + vision, 440M)"
        static let fileName = "embeddinggemma-2-text-vision-440m.litertlm"
        static let downloadURL = URL(string: "https://huggingface.co/litert-community/embeddinggemma-2-text-vision-440m-litert-lm/resolve/main/embeddinggemma-2-text-vision-440m.litertlm")!
        static let expectedBytes: Int64 = 387_710_976
        /// 모델이나 전처리를 바꾸면 올린다. 캐시된 임베딩이 무효화된다.
        static let embeddingVersion = 1
        /// 동영상에서 뽑을 최대 프레임 수 (1초당 1프레임, 길면 균등 간격)
        static let maxVideoFrames = 4
        /// 임베딩에 넣을 이미지의 긴 변 픽셀 수
        static let inputImageMaxSide: CGFloat = 768
    }

    enum Classification {
        static let defaultMinSamplesPerClass = 5
        static let minSamplesRange = 3...20
        /// 새 라벨이 이만큼 쌓이면 대기 중인 예측을 다시 계산한다.
        static let refreshEveryNewLabels = 5
    }
}
