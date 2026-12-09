//
//  ListPrefixIndex.swift
//  SwanListIndex
//
//  Copyright © 2026 SwanSuite. Licensed under the MIT License.
//

import SwanCore
@_spi(ListObservation) import SwanList
import SwanTree

/// A live prefix index over a string field. Equal keys can map to multiple elements.
///
/// List mutations update the index synchronously under the list's write lock.
/// Modify indexed fields through `modifyValue(of:_:)`. Direct edits bypass maintenance.
/// Do not query the index from a callback that holds the list's lock.
public final class ListPrefixIndex<Item: Sendable, Lock: RWLocking>: @unchecked Sendable {
    private let list: List<Item, Lock>
    // The list lock guards both the trie and its buckets.
    private let trie: Trie<String, Bucket, VoidLock>
    private var keyObservation: ListKeyObservation<ListElement<Item>, String>?

    fileprivate init(
        list: List<Item, Lock>, keyPath: KeyPath<Item, String>,
        normalize: @escaping @Sendable (String) -> String
    ) {
        self.list = list
        self.trie = Trie(normalize: normalize)
        list.lock.readLock()
        defer { list.lock.unlock() }

        var element = list.head
        while let current = element {
            insert(current, forKey: current.object[keyPath: keyPath])
            element = current.next
        }
        keyObservation = list.observeKey(
            keyPath,
            onInsert: { [weak self] element, key in self?.insert(element, forKey: key) },
            onRemove: { [weak self] element, key in self?.remove(element, forKey: key) },
            onChange: { [weak self] element, oldKey, newKey in
                guard let self else { return }
                remove(element, forKey: oldKey)
                insert(element, forKey: newKey)
            }
        )
    }

    /// Returns values whose normalized keys begin with the normalized prefix,
    /// matching Swift characters. An empty normalized prefix matches every element.
    /// Order is unspecified.
    /// Holds the list's read lock while reading the indexed values.
    public func values(withPrefix prefix: String) -> [Item] {
        list.lock.readLock()
        defer { list.lock.unlock() }
        return trie.values(withPrefix: prefix).flatMap { $0.elements.values.lazy.map(\.object) }
    }

    private func insert(_ element: ListElement<Item>, forKey key: String) {
        let bucket: Bucket
        if let existing = trie.value(forKey: key) {
            bucket = existing
        } else {
            bucket = Bucket()
            trie.updateValue(bucket, forKey: key)
        }
        bucket.elements[ObjectIdentifier(element)] = element
    }

    private func remove(_ element: ListElement<Item>, forKey key: String) {
        guard let bucket = trie.value(forKey: key) else { return }
        bucket.elements.removeValue(forKey: ObjectIdentifier(element))
        if bucket.elements.isEmpty {
            trie.removeValue(forKey: key)
        }
    }

    private final class Bucket: @unchecked Sendable {
        var elements: [ObjectIdentifier: ListElement<Item>] = [:]
    }
}

extension List {
    /// Builds a live prefix index for the string field under a single list read lock.
    /// The transform applies to keys and prefixes and defaults to the identity.
    /// It must produce consistent results for equal strings, support concurrent calls,
    /// and avoid reentering the list because it runs under the list's lock.
    public func makePrefixIndex(
        by keyPath: KeyPath<Item, String>,
        normalize: @escaping @Sendable (String) -> String = { $0 }
    ) -> ListPrefixIndex<Item, Lock> {
        ListPrefixIndex(list: self, keyPath: keyPath, normalize: normalize)
    }
}
