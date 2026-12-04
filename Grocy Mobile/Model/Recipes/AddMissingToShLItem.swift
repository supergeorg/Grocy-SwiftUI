//
//  AddMissingToShLItem.swift
//  Grocy Mobile
//
//  Created by Georg Meißner on 29.03.26.
//

import Foundation

struct AddMissingToShLItem: Identifiable {
    let id: Int
    var label: String
    var isChecked: Bool

    init(id: Int, label: String, isChecked: Bool = true) {
        self.id = id
        self.label = label
        self.isChecked = isChecked
    }
}
