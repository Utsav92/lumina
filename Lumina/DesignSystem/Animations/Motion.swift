import SwiftUI

enum Motion {
    static func spring(reduce: Bool) -> Animation? { reduce ? nil : .spring(response: 0.42, dampingFraction: 0.82) }
}
