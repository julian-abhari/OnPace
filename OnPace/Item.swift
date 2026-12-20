//
//  Item.swift
//  OnPace
//
//  Created by Julian Abhari on 12/20/26.
//

import Foundation
import SwiftData

@Model
final class Item {
    var timestamp: Date
    
    init(timestamp: Date) {
        self.timestamp = timestamp
    }
}
