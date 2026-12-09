//
//  ListIndex.swift
//  SwanListIndex
//
//  Copyright © 2026 SwanSuite. Licensed under the MIT License.
//

import SwanCore
@_spi(ListObservation) import SwanList
import SwanTree

/// A live index over a field in a list. Equal keys can map to multiple elements.
///
/// Modify indexed fields through the list's `modifyValue(of:_:)` operation.
/// Direct edits to element links or indexed fields bypass index maintenance.
/// The result order among equal keys is unspecified.
///
/// List mutations update the index synchronously under the list's write lock.
/// Lookups hold the list's read lock while reading the indexed values.
/// Do not query an index from a callback that holds the list's lock.
public final class ListIndex<Item: Sendable, Key: Comparable & Sendable, Lock: RWLocking>: @unchecked Sendable {
    /// The list element referenced by an index entry.
    public typealias Element = ListElement<Item>

    private let list: List<Item, Lock>
    private let storage: IndexStorage<Item, Key>
    private var keyObservation: ListKeyObservation<Element, Key>?

    fileprivate init(
        list: List<Item, Lock>, keyPath: KeyPath<Item, Key>,
        balancing: any TreeBalancingStrategy
    ) {
        self.list = list
        self.storage = IndexStorage(balancing: balancing)
        list.lock.readLock()
        defer { list.lock.unlock() }

        var element = list.head
        while let current = element {
            storage.insert(current, forKey: current.object[keyPath: keyPath])
            element = current.next
        }
        keyObservation = list.observeKey(
            keyPath,
            onInsert: { [weak self] element, key in self?.storage.insert(element, forKey: key) },
            onRemove: { [weak self] element, key in self?.storage.remove(element, forKey: key) },
            onChange: { [weak self] element, oldValue, newValue in
                guard let self else { return }
                storage.remove(element, forKey: oldValue)
                storage.insert(element, forKey: newValue)
            }
        )
    }

    /// Returns the values that match the key.
    public func values(forKey key: Key) -> [Item] {
        list.lock.readLock()
        defer { list.lock.unlock() }
        return storage.values(forKey: key)
    }

    /// Returns one match without allocating an array, or nil if no record matches.
    public func firstValue(forKey key: Key) -> Item? {
        list.lock.readLock()
        defer { list.lock.unlock() }
        return storage.firstValue(forKey: key)
    }
}

extension List {
    /// Builds a live index over the specified field of the existing list.
    /// Builds the tree and registers the index under a single list read lock.
    public func makeIndex<Key: Comparable & Sendable>(
        by keyPath: KeyPath<Item, Key>,
        balancing: any TreeBalancingStrategy = .avl
    ) -> ListIndex<Item, Key, Lock> {
        ListIndex(list: self, keyPath: keyPath, balancing: balancing)
    }
}
