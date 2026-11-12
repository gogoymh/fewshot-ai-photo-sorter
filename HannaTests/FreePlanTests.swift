import Foundation
import SwiftData
import Testing
@testable import Hanna

/// 무료 플랜의 하루 자동 분류 한도: 오늘 확정한 장수 세기와, 한도를 넘친 예측 나누기
@MainActor
struct FreePlanTests {
    private func makeContext() throws -> ModelContext {
        let container = try ModelContainer(
            for: PhotoClass.self, AssetRecord.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        return ModelContext(container)
    }

    private func insert(_ context: ModelContext, source: LabelSource?, labeledAt: Date?) {
        let record = AssetRecord(assetID: UUID().uuidString, isVideo: false, assetCreationDate: nil)
        if let source {
            record.applyLabel(UUID(), source: source)
            record.labeledAt = labeledAt
        }
        context.insert(record)
    }

    @Test func countsOnlyTodaysAutoLabels() throws {
        let context = try makeContext()
        let start = Calendar.current.startOfDay(for: .now)
        // 오늘 AI가 확정한 3장만 센다. 어제 확정한 것, 사람이 고른 것, 라벨 없는 것은 빼야 한다.
        for minutes in [1, 30, 90] { insert(context, source: .auto, labeledAt: start.addingTimeInterval(Double(minutes) * 60)) }
        insert(context, source: .auto, labeledAt: start.addingTimeInterval(-60))
        insert(context, source: .manual, labeledAt: start.addingTimeInterval(120))
        insert(context, source: .reviewAccepted, labeledAt: start.addingTimeInterval(180))
        insert(context, source: nil, labeledAt: nil)
        try context.save()

        #expect(ClassificationEngine.autoSortedCount(since: start, upTo: 10, in: context) == 3)
        // 한도까지만 센다 (Pro였던 사용자는 오늘 수천 장일 수 있다)
        #expect(ClassificationEngine.autoSortedCount(since: start, upTo: 2, in: context) == 2)
    }

    @Test func correctedAutoLabelFreesQuota() throws {
        let context = try makeContext()
        let start = Calendar.current.startOfDay(for: .now)
        insert(context, source: .auto, labeledAt: start.addingTimeInterval(60))
        insert(context, source: .auto, labeledAt: start.addingTimeInterval(120))
        try context.save()
        #expect(ClassificationEngine.autoSortedCount(since: start, upTo: 10, in: context) == 2)

        // 사용자가 AI가 틀린 사진을 다른 클래스로 고치면 한도에서 빠진다.
        let records = try context.fetch(FetchDescriptor<AssetRecord>())
        records[0].applyLabel(UUID(), source: .manual)
        try context.save()
        #expect(ClassificationEngine.autoSortedCount(since: start, upTo: 10, in: context) == 1)
    }

    @Test func splitsPredictionsAtLimit() {
        let sorted = [0.95, 0.9, 0.8, 0.7]
        #expect(LabelStore.splitForAutoApply(sorted, limit: nil) == (sorted, []))
        #expect(LabelStore.splitForAutoApply(sorted, limit: 3) == ([0.95, 0.9, 0.8], [0.7]))
        #expect(LabelStore.splitForAutoApply(sorted, limit: 0) == ([], sorted))
        #expect(LabelStore.splitForAutoApply(sorted, limit: 10) == (sorted, []))
        #expect(LabelStore.splitForAutoApply(sorted, limit: -1) == ([], sorted))
    }
}

/// 첫날 한도: AI가 처음 자동 분류한 날만 넉넉하게, 다음 날부터 하루 한도
struct FreePlanLimitTests {
    private let calendar = Calendar(identifier: .gregorian)

    @Test func firstDayGetsLargerLimit() throws {
        let now = try #require(calendar.date(from: DateComponents(year: 2026, month: 11, day: 2, hour: 15)))
        let today = calendar.startOfDay(for: now)
        let yesterday = try #require(calendar.date(byAdding: .day, value: -1, to: today))
        let first = AppConfig.Free.firstDayAutoSortLimit
        let daily = AppConfig.Free.dailyAutoSortLimit
        #expect(first > daily)
        // 아직 자동 분류한 적이 없으면 첫날 한도
        #expect(AppConfig.Free.autoSortLimit(firstAutoSortDay: nil, now: now, calendar: calendar) == first)
        // 처음 자동 분류한 날 안에서는 첫날 한도
        #expect(AppConfig.Free.autoSortLimit(firstAutoSortDay: today, now: now, calendar: calendar) == first)
        // 다음 날부터, 또는 예전에 이미 자동 분류한 적이 있으면 하루 한도
        #expect(AppConfig.Free.autoSortLimit(firstAutoSortDay: yesterday, now: now, calendar: calendar) == daily)
        #expect(AppConfig.Free.autoSortLimit(firstAutoSortDay: .distantPast, now: now, calendar: calendar) == daily)
    }
}

/// 보상형 광고: 볼 때마다 오늘 한도가 늘고, 날이 바뀌면 다시 0부터
struct RewardedAutoSortTests {
    private let calendar = Calendar(identifier: .gregorian)

    @Test func rewardsAddUpTodayAndResetTomorrow() throws {
        let settings = AppSettings(defaults: UserDefaults(suiteName: "test-\(UUID().uuidString)")!)
        let morning = try #require(calendar.date(from: DateComponents(year: 2026, month: 11, day: 2, hour: 9)))
        let night = try #require(calendar.date(from: DateComponents(year: 2026, month: 11, day: 2, hour: 23)))
        let tomorrow = try #require(calendar.date(from: DateComponents(year: 2026, month: 11, day: 3, hour: 8)))
        let bonus = AppConfig.Free.rewardedAutoSorts

        #expect(settings.rewardedAutoSorts(on: morning, calendar: calendar) == 0)
        settings.addRewardedAutoSorts(bonus, on: morning, calendar: calendar)
        settings.addRewardedAutoSorts(bonus, on: night, calendar: calendar)
        // 하루에 볼 수 있는 횟수는 제한하지 않는다.
        #expect(settings.rewardedAutoSorts(on: night, calendar: calendar) == bonus * 2)
        // 다음 날에는 남은 보상이 이어지지 않는다.
        #expect(settings.rewardedAutoSorts(on: tomorrow, calendar: calendar) == 0)
        settings.addRewardedAutoSorts(bonus, on: tomorrow, calendar: calendar)
        #expect(settings.rewardedAutoSorts(on: tomorrow, calendar: calendar) == bonus)
    }
}

/// 네이티브 광고 로드가 실패하면 기다렸다가 다시 요청한다. (전에는 첫 요청이 실패하면 앱을 다시 열 때까지 광고가 나오지 않았다)
@MainActor
struct NativeAdRetryTests {
    @Test func retryDelayDoublesUpToTenMinutes() {
        let delays = (1...8).map { AdManager.nativeRetryDelay(afterFailures: $0) }
        #expect(delays == [30, 60, 120, 240, 480, 600, 600, 600])
    }
}
