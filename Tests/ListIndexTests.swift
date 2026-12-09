//
//  ListIndexTests.swift
//  SwanListIndex
//
//  Copyright © 2026 SwanSuite. Licensed under the MIT License.
//

import Dispatch
import Foundation
import SwanCore
import SwanListIndex
import SwanList
import SwanTree
import Testing
import os

struct ListIndexTests {
    private struct Record: Sendable {
        let id: Int
        var group: String
    }

    @Test
    func buildingAnIndexAcquiresOneListReadLock() {
        let list = List<Record, CountingReadLock>()
        for id in 0..<3 {
            list.pushBack(Record(id: id, group: "a"))
        }

        let index = list.makeIndex(by: \.id)

        #expect(list.lock.readCount == 1)
        #expect(index.firstValue(forKey: 2)?.id == 2)
    }

    @Test
    func maintainsSeveralFieldsOnAnExistingList() throws {
        let list = List<Record, RWLock>()
        let one = ListElement(Record(id: 1, group: "a"))
        let two = ListElement(Record(id: 2, group: "a"))
        list.pushBack(one)
        list.pushBack(two)

        let byID = list.makeIndex(by: \.id)
        let byGroup = list.makeIndex(by: \.group)
        #expect(byID.firstValue(forKey: 2)?.id == 2)
        #expect(byGroup.values(forKey: "a").map(\.id).sorted() == [1, 2])

        list.pushFront(Record(id: 3, group: "a"))
        let middle = try #require(list.insert(Record(id: 4, group: "a"), before: two))
        list.modifyValue(of: one) { $0.group = "b" }
        #expect(byGroup.values(forKey: "a").map(\.id).sorted() == [2, 3, 4])
        #expect(byGroup.values(forKey: "b").map(\.id) == [1])
        #expect(byID.values(forKey: 1).first?.group == "b")

        let poppedFirst: Record? = list.popFront()
        let poppedLast: Record? = list.popBack()
        #expect(poppedFirst?.id == 3)
        #expect(poppedLast?.id == 2)
        #expect(byGroup.values(forKey: "a").map(\.id) == [4])
        list.remove([one, middle])
        #expect(byGroup.values(forKey: "a").isEmpty)
        #expect(byGroup.values(forKey: "b").isEmpty)
        #expect(byID.values(forKey: 4).isEmpty)
    }

    @Test
    func prefixIndexTracksDuplicatesAndChangedKeys() {
        let list = List<Record, RWLock>()
        let first = ListElement(Record(id: 1, group: "Мар"))
        let second = ListElement(Record(id: 2, group: "Мар"))
        list.pushBack(first)
        list.pushBack(second)
        list.pushBack(Record(id: 3, group: "Мария"))
        list.pushBack(Record(id: 4, group: ""))

        let index = list.makePrefixIndex(by: \.group)
        #expect(index.values(withPrefix: "Мар").map(\.id).sorted() == [1, 2, 3])
        #expect(index.values(withPrefix: "").map(\.id).sorted() == [1, 2, 3, 4])
        #expect(index.values(withPrefix: "мар").isEmpty)

        list.pushFront(Record(id: 5, group: "Марта"))
        list.modifyValue(of: first) { $0.group = "Анна" }
        #expect(index.values(withPrefix: "Мар").map(\.id).sorted() == [2, 3, 5])
        #expect(index.values(withPrefix: "Ан").map(\.id) == [1])

        list.remove(second)
        #expect(index.values(withPrefix: "Мар").map(\.id).sorted() == [3, 5])
        list.remove(first)
        #expect(index.values(withPrefix: "Ан").isEmpty)
    }

    @Test
    func prefixIndexMatchesCanonicallyEquivalentCharactersAfterAnEdit() {
        let list = List<String, RWLock>()
        let element = ListElement("éclair")
        list.pushBack(element)
        let index = list.makePrefixIndex(by: \.self)

        list.modifyValue(of: element) { $0 = "e\u{301}clair" }
        #expect(index.values(withPrefix: "e\u{301}c") == ["éclair"])
        #expect(index.values(withPrefix: "e").isEmpty)

        list.remove(element)
        #expect(index.values(withPrefix: "é").isEmpty)
    }

    @Test
    func prefixIndexNormalizesKeysAndQueriesAcrossMutations() {
        let list = List<String, RWLock>()
        let first = ListElement("Мария")
        list.pushBack(first)
        let index = list.makePrefixIndex(by: \.self) {
            $0.folding(options: .caseInsensitive, locale: Locale(identifier: "ru_RU"))
        }
        let second = ListElement("МАРИЯ")
        list.pushBack(second)
        #expect(index.values(withPrefix: "мАр").sorted() == ["МАРИЯ", "Мария"])

        list.modifyValue(of: first) { $0 = "мария" }
        #expect(index.values(withPrefix: "МАР").sorted() == ["МАРИЯ", "мария"])
        list.modifyValue(of: first) { $0 = "Анна" }
        #expect(index.values(withPrefix: "мар") == ["МАРИЯ"])
        #expect(index.values(withPrefix: "АН") == ["Анна"])
        list.remove(second)
        #expect(index.values(withPrefix: "мар").isEmpty)
    }

    @Test
    func keepsTheIndexEntryWhenOnlyAnotherFieldChanges() {
        let list = List<Record, RWLock>()
        let element = ListElement(Record(id: 1, group: "old"))
        list.pushBack(element)
        let strategy = CountingRemovals()
        let index = list.makeIndex(by: \.id, balancing: strategy)
        #expect(index.firstValue(forKey: 1)?.group == "old")

        list.modifyValue(of: element) { $0.group = "new" }

        #expect(index.firstValue(forKey: 1)?.group == "new")
        #expect(strategy.count.withLock { $0 } == 0)
    }

    @Test
    func releasingAnIndexLeavesTheOtherIndexesActive() {
        let list = List<Record, RWLock>()
        var byID: ListIndex<Record, Int, RWLock>? = list.makeIndex(by: \.id)
        let byGroup = list.makeIndex(by: \.group)
        list.pushBack(Record(id: 1, group: "a"))
        #expect(byID?.firstValue(forKey: 1)?.id == 1)

        weak var released: ListIndex<Record, Int, RWLock>?
        released = byID
        byID = nil
        #expect(released == nil)

        list.pushBack(Record(id: 2, group: "a"))
        #expect(byGroup.values(forKey: "a").map(\.id).sorted() == [1, 2])
    }

    @Test
    func concurrentInsertionsWithTheSameKeyKeepEveryMatch() {
        let list = List<Record, RWLock>()
        let index = list.makeIndex(by: \.group)
        DispatchQueue.concurrentPerform(iterations: 100) { id in
            list.pushBack(Record(id: id, group: "shared"))
        }
        #expect(index.values(forKey: "shared").map(\.id).sorted() == Array(0..<100))
    }

    @Test
    func concurrentEditsKeepOnlyTheFinalKey() {
        let list = List<Int, RWLock>()
        list.pushBack(0)
        let index = list.makeIndex(by: \.self)

        DispatchQueue.concurrentPerform(iterations: 100) { _ in
            // The element stays linked throughout the test.
            guard let element = list.head else { return }
            list.modifyValue(of: element) { $0 += 1 }
        }

        #expect(index.values(forKey: 100) == [100])
        #expect((0..<100).allSatisfy { index.values(forKey: $0).isEmpty })
    }

    @Test
    func balancingHoldsTheListWriteLockUntilTheIndexIsUpdated() async throws {
        let entered = DispatchSemaphore(value: 0)
        let resume = DispatchSemaphore(value: 0)
        let finished = DispatchSemaphore(value: 0)
        defer { resume.signal() }

        let list = List<Record, RWLock>()
        let index = list.makeIndex(by: \.id, balancing: PausedInsertion(entered: entered, resume: resume))

        DispatchQueue.global().async {
            list.pushBack(Record(id: 1, group: "a"))
            finished.signal()
        }

        try #require(await wait(for: entered, timeout: .seconds(5)))
        let canRead = list.lock.tryReadLock()
        #expect(!canRead)
        if canRead {
            list.lock.unlock()
        }
        let canWrite = list.lock.tryWriteLock()
        #expect(!canWrite)
        if canWrite {
            list.lock.unlock()
        }
        #expect(!(await wait(for: finished, timeout: .milliseconds(50))))
        resume.signal()

        try #require(await wait(for: finished, timeout: .seconds(5)))
        #expect(index.firstValue(forKey: 1)?.id == 1)
    }

    @Test
    func structuralObserversSeeTheUpdatedIndex() throws {
        let list = List<Int, RWLock>()
        let index = list.makeIndex(by: \.self)
        let observer = StructuralObserver(index: index)
        list.attachObserver(observer)

        list.pushBack(1)
        let anchor = try #require(list.head)
        let inserted = try #require(list.insert(2, after: anchor))
        list.pushFront(3)
        _ = list.popFront() as ListElement<Int>?
        list.remove([anchor, inserted])
        withExtendedLifetime(observer) {}
    }

    private func wait(for semaphore: DispatchSemaphore, timeout: DispatchTimeInterval) async -> Bool {
        await withCheckedContinuation { continuation in
            DispatchQueue.global().async {
                continuation.resume(returning: semaphore.wait(timeout: .now() + timeout) == .success)
            }
        }
    }

    private final class CountingReadLock: RWLocking {
        private let base = OSAllocatedUnfairLock()
        private let reads = OSAllocatedUnfairLock(initialState: 0)

        var readCount: Int { reads.withLock { $0 } }

        func readLock() {
            base.lock()
            reads.withLock { $0 += 1 }
        }

        func writeLock() { base.lock() }
        func unlock() { base.unlock() }
        func tryReadLock() -> Bool { base.lockIfAvailable() }
        func tryWriteLock() -> Bool { base.lockIfAvailable() }
    }

    private final class StructuralObserver: ListMutationObserver {
        private let index: ListIndex<Int, Int, RWLock>

        init(index: ListIndex<Int, Int, RWLock>) {
            self.index = index
        }

        func listDidInsert(_ element: ListElement<Int>) {
            #expect(index.values(forKey: element.object) == [element.object])
        }

        func listDidRemove(_ element: ListElement<Int>) {
            #expect(index.values(forKey: element.object).isEmpty)
        }
    }

    private struct CountingRemovals: TreeBalancingStrategy {
        let count = OSAllocatedUnfairLock(initialState: 0)
        private let base = UnbalancedTreeStrategy()

        func makeState() {}

        func insert<Key: Comparable, Value>(
            _ node: BinarySearchTreeNode<Key, Value, Void>, into root: BinarySearchTreeNode<Key, Value, Void>?,
            count: Int, state: inout Void
        ) -> BinarySearchTreeNode<Key, Value, Void> {
            base.insert(node, into: root, count: count, state: &state)
        }

        func remove<Key: Comparable, Value>(
            _ key: Key, from root: BinarySearchTreeNode<Key, Value, Void>,
            count: Int, state: inout Void
        ) -> BinarySearchTreeNode<Key, Value, Void>? {
            self.count.withLock { $0 += 1 }
            return base.remove(key, from: root, count: count, state: &state)
        }
    }

    private struct PausedInsertion: TreeBalancingStrategy {
        let entered: DispatchSemaphore
        let resume: DispatchSemaphore
        private let base = UnbalancedTreeStrategy()

        init(entered: DispatchSemaphore, resume: DispatchSemaphore) {
            self.entered = entered
            self.resume = resume
        }

        func makeState() -> Bool { false }

        func insert<Key: Comparable, Value>(
            _ node: BinarySearchTreeNode<Key, Value, Void>, into root: BinarySearchTreeNode<Key, Value, Void>?,
            count: Int, state: inout Bool
        ) -> BinarySearchTreeNode<Key, Value, Void> {
            if !state {
                state = true
                entered.signal()
                _ = resume.wait(timeout: .now() + .seconds(5))
            }
            var unusedState: Void = ()
            return base.insert(node, into: root, count: count, state: &unusedState)
        }

        func remove<Key: Comparable, Value>(
            _ key: Key, from root: BinarySearchTreeNode<Key, Value, Void>,
            count: Int, state: inout Bool
        ) -> BinarySearchTreeNode<Key, Value, Void>? {
            var unusedState: Void = ()
            return base.remove(key, from: root, count: count, state: &unusedState)
        }
    }

    @Test
    func reindexesAReferenceFieldEvenWhenTheEditThrows() {
        enum EditError: Error { case changed }
        final class Record: @unchecked Sendable {
            var key = 1
        }

        let list = List<Record, RWLock>()
        let element = ListElement(Record())
        list.pushBack(element)
        let index = list.makeIndex(by: \.key, balancing: .splay)

        #expect(throws: EditError.changed) {
            try list.modifyValue(of: element) {
                $0.key = 2
                throw EditError.changed
            }
        }
        #expect(index.values(forKey: 1).isEmpty)
        #expect(index.values(forKey: 2).count == 1)
        list.remove(element)
        #expect(index.values(forKey: 2).isEmpty)
    }
}
