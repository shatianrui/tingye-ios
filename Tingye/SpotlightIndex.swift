import Foundation
import CoreSpotlight
import UniformTypeIdentifiers

/// 将本机可见书籍索引到系统 Spotlight（隐藏书籍不纳入索引，保护隐私）。
enum SpotlightIndex {
    static let domainIdentifier = "com.shatianrui.tingye.books"
    static let identifierPrefix = "tingye.book."

    static func uniqueIdentifier(for bookID: String) -> String {
        identifierPrefix + bookID
    }

    static func bookID(from activity: NSUserActivity) -> String? {
        guard activity.activityType == CSSearchableItemActionType,
              let identifier = activity.userInfo?[CSSearchableItemActivityIdentifier] as? String,
              identifier.hasPrefix(identifierPrefix) else { return nil }
        let id = String(identifier.dropFirst(identifierPrefix.count))
        return Book.validID(id) ? id : nil
    }

    static func item(for entry: ShelfEntry, coverData: Data? = nil) -> CSSearchableItem? {
        guard entry.local, !entry.isHidden else { return nil }
        let attributes = CSSearchableItemAttributeSet(contentType: .text)
        attributes.title = entry.title
        attributes.displayName = entry.title
        if !entry.author.isEmpty {
            attributes.authorNames = [entry.author]
        }
        var descriptionParts: [String] = []
        if !entry.author.isEmpty { descriptionParts.append(entry.author) }
        if !entry.format.isEmpty { descriptionParts.append(entry.format) }
        if let intro = entry.intro, !intro.isEmpty { descriptionParts.append(intro) }
        if !descriptionParts.isEmpty {
            attributes.contentDescription = descriptionParts.joined(separator: " · ")
        }
        var keywords = [entry.title, entry.format, "听页", "阅读", "听书"]
        if !entry.author.isEmpty { keywords.append(entry.author) }
        if let group = entry.group, !group.isEmpty { keywords.append(group) }
        attributes.keywords = keywords
        if let coverData {
            attributes.thumbnailData = coverData
        }
        return CSSearchableItem(
            uniqueIdentifier: uniqueIdentifier(for: entry.id),
            domainIdentifier: domainIdentifier,
            attributeSet: attributes
        )
    }

    static func sync(entries: [ShelfEntry], coverData: [String: Data] = [:]) {
        let visibleItems = entries.compactMap { item(for: $0, coverData: coverData[$0.id]) }
        let hiddenIDs = entries.filter { !$0.local || $0.isHidden }.map { uniqueIdentifier(for: $0.id) }
        let index = CSSearchableIndex.default()
        if !hiddenIDs.isEmpty {
            index.deleteSearchableItems(withIdentifiers: hiddenIDs, completionHandler: nil)
        }
        if !visibleItems.isEmpty {
            index.indexSearchableItems(visibleItems, completionHandler: nil)
        }
    }

    static func remove(bookIDs: [String]) {
        guard !bookIDs.isEmpty else { return }
        let ids = bookIDs.map(uniqueIdentifier(for:))
        CSSearchableIndex.default().deleteSearchableItems(withIdentifiers: ids, completionHandler: nil)
    }
}
