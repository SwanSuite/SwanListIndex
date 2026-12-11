# SwanListIndex

SwanListIndex — пакет Swift в составе SwanSuite для подключения живых поисковых индексов к существующим спискам. Пакет использует SwanList от 1.2 и SwanTree от 1.2 в пределах серии 1.x.

[![Swift 6](https://img.shields.io/badge/Swift-6-F49124.svg)](https://www.swift.org/)
[![Swift Package Manager](https://img.shields.io/badge/Swift_Package_Manager-compatible-52B1F4.svg)](https://www.swift.org/documentation/package-manager/)
[![Platforms](https://img.shields.io/badge/platforms-macOS_%7C_iOS_%7C_tvOS_%7C_watchOS-52B1F4.svg)](#требования)
![Repository Size](https://img.shields.io/github/repo-size/SwanSuite/SwanListIndex?color=lightgray)
[![GitHub release](https://img.shields.io/github/v/release/SwanSuite/SwanListIndex?color=52B1F4)](https://github.com/SwanSuite/SwanListIndex/releases)

[![English](https://img.shields.io/badge/Language-English-EBAC73.svg)](README.md)

## Требования

Swift 6.0 или новее.

| Платформа | Минимальная версия |
| --- | ---: |
| iOS | 16 |
| macOS | 13 |
| tvOS | 16 |
| watchOS | 9 |

## Подключение

Добавьте пакет в Xcode и подключите `SwanListIndex` либо добавьте зависимость в манифест Swift-пакета.

```swift
.package(url: "https://github.com/SwanSuite/SwanListIndex", from: "1.1.0")
```

## Индекс для существующего списка

Импортируйте SwanList и SwanListIndex, чтобы проиндексировать любое поле `Comparable & Sendable` у элементов `List`. Храните возвращённый индекс, пока он нужен. У одного списка может быть несколько индексов по разным полям.

```swift
import SwanCore
import SwanListIndex
import SwanList

struct Person: Sendable {
    let id: Int
    var name: String
}

let people = List<Person, RWLock>()
let person = ListElement(Person(id: 1, name: "Анна"))
people.pushBack(person)

let byID = people.makeIndex(by: \.id)
let byName = people.makeIndex(by: \.name)
people.modifyValue(of: person) { $0.name = "Мария" }

let updated = byID.firstValue(forKey: 1)
let matches = byName.values(forKey: "Мария")
```

Для уникального значения поля индекс хранит одну ссылку на элемент. При первом совпадении он выделяет буфер с запрошенной ёмкостью минимум два элемента. Когда остаётся одна запись, группа снова хранится как одна ссылка. Порядок результатов с одинаковым ключом не определён.

Если нужна одна запись, например при поиске по ID, используйте `firstValue(forKey:)`. Этот метод обходится без массива результатов.

При изменении списка каждый подключённый индекс обновляется синхронно до освобождения блокировки записи списка. Поиск по индексу видит состояние либо до изменения, либо после него. Регистрация и начальное построение индекса выполняются синхронно под одной блокировкой чтения списка. Поиск считывает значения под блокировкой чтения списка. Дерево использует собственную блокировку для поиска и балансировки.

Меняйте индексируемые поля через `modifyValue(of:_:)`, в том числе у объектов ссылочных типов. Прямые изменения элементов, связей или индексируемых полей обходят индекс. Чтение индексируемого поля выполняется под блокировкой списка, поэтому геттер не должен повторно обращаться к списку.

## Поиск по префиксу

Вызовите `makePrefixIndex(by:)` для поля типа `String`. Индекс ищет по префиксному дереву SwanTree и отслеживает вставки, удаления и изменения через `modifyValue(of:_:)`.

```swift
let byNamePrefix = people.makePrefixIndex(by: \.name)
let matchesByPrefix = byNamePrefix.values(withPrefix: "Мар")
```

По умолчанию поиск учитывает регистр и сравнивает символы Swift. Пустой префикс после нормализации возвращает все значения, включая значения с пустым ключом. Если ключ встречается несколько раз, индекс возвращает все совпадения. Порядок результатов не определён.

Для поиска без учёта регистра нормализуйте ключи и префиксы с одной и той же локалью. В примере запрос «мар» находит «Мария».

```swift
import Foundation

let byNameIgnoringCase = people.makePrefixIndex(by: \.name) {
    $0.folding(options: .caseInsensitive, locale: Locale(identifier: "ru_RU"))
}
let matchesIgnoringCase = byNameIgnoringCase.values(withPrefix: "мар")
```
