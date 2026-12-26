import Foundation

/// Decodes an `Int` from either a JSON number or a numeric string.
///
/// The Wallhaven API is inconsistent here: `meta.per_page` is normally a number
/// but is sometimes serialised as `"24"`. Since a strict `Int` decode would fail
/// the whole page, every numeric metadata field goes through this type.
@propertyWrapper
struct FlexibleInt: Decodable, Hashable, Sendable {
    var wrappedValue: Int?

    init(wrappedValue: Int? = nil) {
        self.wrappedValue = wrappedValue
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()

        if container.decodeNil() {
            wrappedValue = nil
            return
        }
        if let int = try? container.decode(Int.self) {
            wrappedValue = int
            return
        }
        if let double = try? container.decode(Double.self) {
            wrappedValue = Int(double)
            return
        }
        if let string = try? container.decode(String.self) {
            wrappedValue = Int(string.trimmingCharacters(in: .whitespaces))
            return
        }
        // Unknown shape: treat as absent rather than failing the whole response.
        wrappedValue = nil
    }
}

extension KeyedDecodingContainer {
    /// Decodes a `FlexibleInt` for the given key, returning nil when absent.
    func decodeFlexibleInt(forKey key: Key) -> Int? {
        (try? decode(FlexibleInt.self, forKey: key))?.wrappedValue
    }
}
