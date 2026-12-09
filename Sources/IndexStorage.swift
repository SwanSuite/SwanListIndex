//
//  IndexStorage.swift
//  SwanListIndex
//
//  Copyright © 2026 SwanSuite. Licensed under the MIT License.
//

import SwanCore
import SwanList
import SwanTree

final class IndexStorage<Item: Sendable, Key: Comparable & Sendable>: @unchecked Sendable {
    // Buckets store element identities. Lookups read payloads under the list lock.
    fileprivate enum Bucket: @unchecked Sendable {
        case single(ListElement<Item>)
        case multiple([ListElement<Item>])
    }

    private let tree: BinarySearchTree<Key, Bucket, RWLock>

    init(balancing: any TreeBalancingStrategy) {
        self.tree = BinarySearchTree(balancing: balancing)
    }

    func values(forKey key: Key) -> [Item] {
        tree.value(forKey: key)?.values() ?? []
    }

    func firstValue(forKey key: Key) -> Item? {
        tree.value(forKey: key).map { $0.firstValue }
    }

    func insert(_ element: ListElement<Item>, forKey key: Key) {
        tree.updateValue(forKey: key, inserting: .single(element)) { bucket in
            bucket.append(element)
            return false
        }
    }

    func remove(_ element: ListElement<Item>, forKey key: Key) {
        tree.updateValue(forKey: key, removeIf: { $0.remove(element) })
    }
}

extension IndexStorage.Bucket {
    mutating func append(_ element: ListElement<Item>) {
        switch self {
        case .single(let first):
            var elements: [ListElement<Item>] = []
            elements.reserveCapacity(2)
            elements.append(first)
            elements.append(element)
            self = .multiple(elements)
        case .multiple(var elements):
            // Release the enum's buffer reference to avoid a copy-on-write copy during append.
            self = .single(element)
            elements.append(element)
            self = .multiple(elements)
        }
    }

    /// Returns true when the key no longer has any matches.
    mutating func remove(_ element: ListElement<Item>) -> Bool {
        switch self {
        case .single(let existing):
            return existing === element
        case .multiple(var elements):
            guard let position = elements.firstIndex(where: { $0 === element }) else { return false }
            // Release the bucket's reference to the array buffer before mutating it to avoid a copy-on-write copy.
            self = .single(elements[0])
            let last = elements.removeLast()
            // If the match was last, removeLast() already removed it. Otherwise, fill its slot
            // with the former last element. Bucket order is unspecified.
            if position < elements.count {
                elements[position] = last
            }
            self = elements.count == 1 ? .single(elements[0]) : .multiple(elements)
            return false
        }
    }

    var firstValue: Item {
        switch self {
        case .single(let element):
            element.object
        case .multiple(let elements):
            elements[0].object
        }
    }

    func values() -> [Item] {
        switch self {
        case .single(let element):
            [element.object]
        case .multiple(let elements):
            elements.map(\.object)
        }
    }
}
