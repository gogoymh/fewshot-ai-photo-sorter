import Foundation
import SwiftData
import UIKit

/// 사용자가 미리 지정해 두는 분류 클래스 (예: 가족, 음식, 스크린샷)
@Model
final class PhotoClass {
    @Attribute(.unique) var id: UUID
    var name: String
    /// 클래스 아이콘. SF Symbol 이름 (예전 버전에서 만든 클래스는 이모지)
    var emoji: String
    /// 예전 버전의 클래스 색. 흑백 디자인에서는 쓰지 않는다.
    var colorIndex: Int
    var sortOrder: Int
    /// 사진 앱에 만든 앨범의 localIdentifier
    var albumIdentifier: String?
    var createdAt: Date

    init(name: String, emoji: String, colorIndex: Int, sortOrder: Int) {
        self.id = UUID()
        self.name = name
        self.emoji = emoji
        self.colorIndex = colorIndex
        self.sortOrder = sortOrder
        self.albumIdentifier = nil
        self.createdAt = .now
    }
}

extension PhotoClass {
    /// 온보딩에서 제안하는 클래스 (사용자 언어로 이름을 만든다). 아이콘은 SF Symbol 이름이다.
    static var suggestions: [(name: String, emoji: String)] {
        [
            (String(localized: "Family", comment: "Suggested photo class"), "figure.2.and.child.holdinghands"),
            (String(localized: "Friends", comment: "Suggested photo class"), "person.2"),
            (String(localized: "Food", comment: "Suggested photo class"), "fork.knife"),
            (String(localized: "Scenery", comment: "Suggested photo class (landscapes, nature)"), "mountain.2"),
            (String(localized: "Pets", comment: "Suggested photo class"), "pawprint"),
            (String(localized: "Selfies", comment: "Suggested photo class"), "person.crop.square"),
            (String(localized: "Screenshots", comment: "Suggested photo class"), "iphone"),
            (String(localized: "Documents", comment: "Suggested photo class"), "doc.text"),
            (String(localized: "Travel", comment: "Suggested photo class"), "airplane"),
            (String(localized: "Baby", comment: "Suggested photo class"), "stroller"),
            (String(localized: "Workout", comment: "Suggested photo class"), "figure.run"),
            (String(localized: "Shopping", comment: "Suggested photo class"), "bag"),
        ]
    }

    /// 클래스 아이콘으로 고를 수 있는 SF Symbol
    static let symbolChoices: [String] = [
        "figure.2.and.child.holdinghands", "person.2", "fork.knife", "mountain.2", "pawprint", "cat",
        "person.crop.square", "iphone", "doc.text", "airplane", "stroller", "figure.run",
        "bag", "party.popper", "car", "house", "camera.macro", "cup.and.saucer",
        "paintpalette", "books.vertical", "gamecontroller", "briefcase", "heart", "star",
    ]

    /// 저장된 아이콘 값(SF Symbol 이름 또는 예전 이모지)을 보여 줄 SF Symbol 이름으로 바꾼다.
    static func symbolName(for stored: String) -> String? {
        if UIImage(systemName: stored) != nil { return stored }
        return legacyEmojiSymbols[stored]
    }

    /// 예전 버전이 저장한 이모지 → 같은 뜻의 SF Symbol
    private static let legacyEmojiSymbols: [String: String] = [
        "👨‍👩‍👧": "figure.2.and.child.holdinghands", "🧑‍🤝‍🧑": "person.2", "🍜": "fork.knife", "🏞️": "mountain.2",
        "🐶": "pawprint", "🐱": "cat", "🤳": "person.crop.square", "📱": "iphone", "📄": "doc.text",
        "✈️": "airplane", "👶": "stroller", "🏃": "figure.run", "🛍️": "bag", "🎉": "party.popper",
        "🚗": "car", "🏠": "house", "🌸": "camera.macro", "☕️": "cup.and.saucer", "🎨": "paintpalette",
        "📚": "books.vertical", "🎮": "gamecontroller", "💼": "briefcase", "❤️": "heart", "⭐️": "star",
    ]
}
