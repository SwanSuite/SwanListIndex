# SwanListIndex

SwanListIndex is a Swift package in SwanSuite for attaching live search indexes to existing lists. It uses SwanList 1.2 or later and SwanTree 1.2 or later within their 1.x series.

[![Swift 6](https://img.shields.io/badge/Swift-6-F49124.svg)](https://www.swift.org/)
[![Swift Package Manager](https://img.shields.io/badge/Swift_Package_Manager-compatible-52B1F4.svg)](https://www.swift.org/documentation/package-manager/)
[![Platforms](https://img.shields.io/badge/platforms-macOS_%7C_iOS_%7C_tvOS_%7C_watchOS-52B1F4.svg)](#requirements)
![Repository Size](https://img.shields.io/github/repo-size/SwanSuite/SwanListIndex?color=lightgray)
[![GitHub release](https://img.shields.io/github/v/release/SwanSuite/SwanListIndex?color=52B1F4)](https://github.com/SwanSuite/SwanListIndex/releases)

[![Русский](https://img.shields.io/badge/Language-%D0%A0%D1%83%D1%81%D1%81%D0%BA%D0%B8%D0%B9-52B1F4.svg)](README.ru.md)

## Requirements

Swift 6.0 or later.

| Platform | Minimum version |
| --- | ---: |
| iOS | 16 |
| macOS | 13 |
| tvOS | 16 |
| watchOS | 9 |

## Installation

Add the package in Xcode and link `SwanListIndex`, or add it to your Swift package dependencies.

```swift
.package(url: "https://github.com/SwanSuite/SwanListIndex", from: "1.1.0")
```

## Index an existing list

Import SwanList and SwanListIndex to index any `Comparable & Sendable` field of a `List`. Keep the returned index alive for as long as it is needed. Several indexes can track different fields of the same list.

```swift
import SwanCore
import SwanListIndex
import SwanList

struct Person: Sendable {
    let id: Int
    var name: String
}

let people = List<Person, RWLock>()
let person = ListElement(Person(id: 1, name: "Anna"))
people.pushBack(person)

let byID = people.makeIndex(by: \.id)
let byName = people.makeIndex(by: \.name)
people.modifyValue(of: person) { $0.name = "Maria" }

let updated = byID.firstValue(forKey: 1)
let matches = byName.values(forKey: "Maria")
```

A unique field value uses a single list element reference. On the first collision, the index allocates a buffer with a requested minimum of two slots. When only one match remains, the group returns to a single reference. Matches for the same key have unspecified order.

Use `firstValue(forKey:)` when you only need one match, such as a lookup by ID.

List mutations update each attached index synchronously before releasing the list's write lock. Indexed lookups therefore see either the state before a mutation or the state after it. Creating an index registers it and builds its tree synchronously under a single list read lock. A lookup reads the indexed values under the list's read lock. The tree locks itself while searching or rebalancing.

Use `modifyValue(of:_:)` for edits to indexed fields, including edits to reference-type payloads. Direct changes to elements, links, or indexed fields bypass the index. Indexed getters run under the list's lock and must not reenter it.

## Search by prefix

Use `makePrefixIndex(by:)` on a `String` field. The index searches a SwanTree trie and tracks insertions, removals, and changes made through `modifyValue(of:_:)`.

```swift
let byNamePrefix = people.makePrefixIndex(by: \.name)
let matchesByPrefix = byNamePrefix.values(withPrefix: "Mar")
```

Matching is case-sensitive by default and compares Swift characters. An empty normalized prefix returns all values, including those with an empty key. Duplicate keys return every matching value. Result order is unspecified.

For case-insensitive search, fold keys and prefixes with the same locale. The example finds “Maria” using “mar”.

```swift
import Foundation

let byNameIgnoringCase = people.makePrefixIndex(by: \.name) {
    $0.folding(options: .caseInsensitive, locale: Locale(identifier: "en_US_POSIX"))
}
let matchesIgnoringCase = byNameIgnoringCase.values(withPrefix: "mar")
```
