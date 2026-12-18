import Foundation

/// A type-erased JSON value that can safely cross actor boundaries.
/// The underlying Foundation containers are immutable by convention once
/// handed to this wrapper, so `@unchecked Sendable` is safe here.
public struct JSONPayload: @unchecked Sendable {
    public let value: Any

    public init(_ value: Any) {
        self.value = value
    }

    public var dictionary: [String: Any]? { value as? [String: Any] }
    public var array: [JSONPayload]? { (value as? [Any])?.map(JSONPayload.init) }

    public subscript(key: String) -> JSONPayload? {
        guard let dictionary, let value = dictionary[key] else { return nil }
        return JSONPayload(value)
    }

    public func value(at key: String) -> JSONPayload? { self[key] }

    public var string: String? {
        switch value {
        case let string as String:
            return string
        case let number as NSNumber:
            return number.stringValue
        case is NSNull:
            return nil
        default:
            return nil
        }
    }

    public var int: Int? {
        switch value {
        case let int as Int:
            return int
        case let number as NSNumber:
            return number.intValue
        case let string as String:
            return Int(string)
        case let double as Double:
            return Int(double)
        default:
            return nil
        }
    }

    public var double: Double? {
        switch value {
        case let double as Double:
            return double
        case let number as NSNumber:
            return number.doubleValue
        case let string as String:
            return Double(string)
        default:
            return nil
        }
    }

    public var bool: Bool? {
        switch value {
        case let bool as Bool: return bool
        case let number as NSNumber: return number.boolValue
        case let string as String: return (string as NSString).boolValue
        default: return nil
        }
    }

    public var isEmpty: Bool {
        if let dictionary { return dictionary.isEmpty }
        if let array { return array.isEmpty }
        if let string { return string.isEmpty }
        return value is NSNull
    }

    public func firstNonEmptyString(_ keys: String...) -> String? {
        for key in keys {
            if let value = self[key]?.string?.trimmingCharacters(in: .whitespacesAndNewlines),
               !value.isEmpty {
                return value
            }
        }
        return nil
    }

    public func firstInt(_ keys: String...) -> Int? {
        for key in keys {
            if let value = self[key]?.int { return value }
        }
        return nil
    }

    public func firstDouble(_ keys: String...) -> Double? {
        for key in keys {
            if let value = self[key]?.double { return value }
        }
        return nil
    }
}

public enum SynologyJSON {
    public static func object(from data: Data) throws -> JSONPayload {
        do {
            let value = try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
            return JSONPayload(value)
        } catch {
            throw SynologyError.malformedResponse(error.localizedDescription)
        }
    }

    /// Extracts `data` from a Synology envelope while validating `success`.
    public static func data(from response: JSONPayload) throws -> JSONPayload {
        guard let dictionary = response.dictionary else {
            throw SynologyError.malformedResponse(String(localized: "Response is not a JSON object", bundle: .module, locale: AppLocalization.locale(for: .module)))
        }
        if let success = dictionary["success"] as? Bool, success == false {
            let error = JSONPayload(dictionary["error"] ?? [:])
            let code = error["code"]?.int ?? -1
            throw SynologyError.api(code: code, message: SynologyError.message(forAPICode: code))
        }
        return JSONPayload(dictionary["data"] ?? [:])
    }
}
