import Combine
import Foundation

/// Значение, которое умеет лежать в UserDefaults.
protocol Storable: Sendable {
    static func restored(from raw: Any) -> Self?
    var raw: Any? { get }
}

extension Storable {
    static func restored(from raw: Any) -> Self? { raw as? Self }
    var raw: Any? { self }
}

extension Bool: Storable {}
extension Int: Storable {}
extension Double: Storable {}
extension CGFloat: Storable {}

extension URL: Storable {
    static func restored(from raw: Any) -> URL? { (raw as? String).map { URL(fileURLWithPath: $0) } }
    var raw: Any? { path }
}

extension Storable where Self: RawRepresentable, RawValue == String {
    static func restored(from raw: Any) -> Self? { (raw as? String).flatMap(Self.init) }
    var raw: Any? { rawValue }
}

/// Составное значение, хранится одним куском JSON.
protocol JSONStorable: Storable, Codable {}

extension JSONStorable {
    static func restored(from raw: Any) -> Self? { (raw as? Data).flatMap { try? JSONDecoder().decode(Self.self, from: $0) } }
    var raw: Any? { try? JSONEncoder().encode(self) }
}

/// Настройка: читается из UserDefaults один раз, пишется при каждом изменении и сообщает о нём окну настроек.
@propertyWrapper
struct Stored<Value: Storable> {
    private let key: String
    private let initial: Value
    private var value: Value?

    init(wrappedValue: Value, _ key: String) {
        self.key = key
        initial = wrappedValue
    }

    @available(*, unavailable, message: "Работает только внутри Settings")
    var wrappedValue: Value {
        get { fatalError() }
        set { fatalError() }
    }

    @MainActor
    static subscript(_enclosingInstance settings: Settings, wrapped _: ReferenceWritableKeyPath<Settings, Value>,
                     storage storage: ReferenceWritableKeyPath<Settings, Self>) -> Value {
        get {
            let me = settings[keyPath: storage]
            if let value = me.value { return value }
            let value = settings.defaults?.object(forKey: me.key).flatMap(Value.restored) ?? me.initial
            settings[keyPath: storage].value = value
            return value
        }
        set {
            settings.objectWillChange.send()
            settings[keyPath: storage].value = newValue
            settings.defaults?.set(newValue.raw, forKey: settings[keyPath: storage].key)
        }
    }
}
