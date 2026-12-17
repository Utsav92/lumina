/// Carries a non-Sendable framework object across an isolation boundary exactly once.
struct SendableBox<Value>: @unchecked Sendable {
    let value: Value
    init(_ value: Value) { self.value = value }
}
