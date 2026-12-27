import Foundation

/// One recorded message as the inbox sees it.
public struct InboxItem<ID: Hashable & Sendable>: Identifiable, Sendable {
    public var id: ID
    public var key: LearningKey?
    public var category: String
    public var bucket: Bucket
    public var needsAnswer: Bool
    /// False for an unreadable message whose amount is still unknown. It has to be asked
    /// about even when its wording is familiar.
    public var hasAmount: Bool
    /// The person chose something for this one alone, so an answer about another never moves it.
    public var isSetApart: Bool

    public init(id: ID, key: LearningKey?, category: String, bucket: Bucket, needsAnswer: Bool, hasAmount: Bool = true, isSetApart: Bool = false) {
        self.id = id
        self.key = key
        self.category = category
        self.bucket = bucket
        self.needsAnswer = needsAnswer
        self.hasAmount = hasAmount
        self.isSetApart = isSetApart
    }
}

public enum AnswerReach: Sendable {
    case justThis
    /// This shop or person from now on, and what was already recorded from them.
    case everyTime
}

public struct AnswerOutcome<ID: Hashable & Sendable>: Sendable {
    /// Every message the answer now applies to, the asked one first.
    public var changed: [ID]
    /// What to remember, replacing any saved rule where `replaces(rule)` is true.
    public var learned: MerchantRule?
}

/// Turns one tap into everything that follows from it.
public enum InboxLearner {
    /// Messages waiting for an answer, one group per question. Every purchase from the same
    /// shop is one question. Each transfer is its own, because a person can send money for a
    /// different reason every time.
    public static func questions<ID>(_ items: [InboxItem<ID>]) -> [[ID]] {
        var groups: [[ID]] = []
        var places: [LearningKey: Int] = [:]
        for item in items where item.needsAnswer {
            guard let key = item.key, !key.isPerson, item.hasAmount else {
                groups.append([item.id])
                continue
            }
            if let place = places[key] {
                groups[place].append(item.id)
            } else {
                places[key] = groups.count
                groups.append([item.id])
            }
        }
        return groups
    }

    /// Applies an answer, or a correction of an earlier one.
    ///
    /// With `.everyTime`, unanswered messages from the same shop or person get it too. When it
    /// corrects something already filed, messages that had the same old answer follow, and
    /// ones the person had set apart on their own stay as they are.
    public static func answer<ID>(
        _ id: ID, category: String, bucket: Bucket, reach: AnswerReach, items: [InboxItem<ID>]
    ) -> AnswerOutcome<ID> {
        guard let target = items.first(where: { $0.id == id }) else { return AnswerOutcome(changed: [], learned: nil) }
        guard reach == .everyTime, let key = target.key else { return AnswerOutcome(changed: [id], learned: nil) }

        let rule = MerchantRule(keyword: key.name, category: category, bucket: bucket, scope: key.scope)
        let followers = items.filter { item in
            guard item.id != id, item.hasAmount, !item.isSetApart, let other = item.key, rule.matches(other) else { return false }
            if item.needsAnswer { return true }
            return !target.needsAnswer && item.category == target.category && item.bucket == target.bucket
        }
        return AnswerOutcome(changed: [id] + followers.map(\.id), learned: rule)
    }
}
