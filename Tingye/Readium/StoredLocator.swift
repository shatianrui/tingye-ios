import Foundation
import ReadiumShared

/// Only this field is lossy. A corrupt optional Locator must never discard a catalog or archive.
@propertyWrapper
struct StoredLocator: Codable, Equatable, Sendable {
    var wrappedValue: JSONValue?
    init(wrappedValue: JSONValue? = nil) { self.wrappedValue = Self.validated(wrappedValue) }
    init(from decoder: Decoder) throws {
        wrappedValue = Self.validated(try? JSONValue(from: decoder))
    }
    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(Self.validated(wrappedValue))
    }
    private static func validatedPair(_ value: JSONValue?) -> (JSONValue, ReadiumShared.Locator)? {
        guard let value, let object = value.object,
              let href = object["href"]?.string, !href.isEmpty,
              object["type"]?.string != nil,
              let data = try? JSONEncoder().encode(value), data.count <= 256 * 1024,
              let json = String(data: data, encoding: .utf8),
              let shared = try? ReadiumShared.JSONValue(jsonString: json),
              let locator = try? ReadiumShared.Locator(json: shared, warnings: nil) else { return nil }
        if let locations = object["locations"] {
            guard let locations = locations.object else { return nil }
            for key in ["progression", "totalProgression"] {
                if let raw = locations[key] {
                    guard case .number(let number) = raw, number.isFinite, (0...1).contains(number) else { return nil }
                }
            }
            if let raw = locations["position"], integer(raw).map({ $0 >= 1 }) != true { return nil }
        }
        return (value, locator)
    }
    private static func validatedWebLocator(_ value: JSONValue?) -> JSONValue? {
        guard let value, let object = value.object, object["type"] == nil else { return nil }
        if case .number(let fraction)? = object["foliate"] {
            guard fraction.isFinite, (0...1).contains(fraction),
                  let data = try? JSONEncoder().encode(value), data.count <= 256 * 1024 else { return nil }
            return value
        }
        if let cfi = object["cfi"]?.string {
            // epub.js 以 CFI 恢复位置，href 用于目录映射；它不是 Readium Locator，不能走 type 校验。
            guard !cfi.isEmpty, object["href"]?.string != nil,
                  let data = try? JSONEncoder().encode(value), data.count <= 256 * 1024 else { return nil }
            return value
        }
        return nil
    }

    static func validated(_ value: JSONValue?) -> JSONValue? {
        if let web = validatedWebLocator(value) { return web }
        return validatedPair(value)?.0
    }
    static func integer(_ value: JSONValue?) -> Int? {
        guard let value, case .number(let number) = value, number.isFinite, number.rounded(.towardZero) == number else { return nil }
        return value.int
    }
    static func readium(_ value: JSONValue?) -> ReadiumShared.Locator? {
        validatedPair(value)?.1
    }
    static func json(_ locator: ReadiumShared.Locator) -> JSONValue? {
        guard let string = try? locator.jsonString(), let data = string.data(using: .utf8) else { return nil }
        return validated(try? JSONDecoder().decode(JSONValue.self, from: data))
    }
    /// 定位器的原始 JSON：不做合法性校验，只用来读可选字段（如 domRange）。
    /// `validated` 会因为 position < 1、progression 越界等原因把整条定位器丢掉，
    /// 读可选字段时不能走它——否则页码标记会退回不随翻页变化的旧口径。
    static func rawJSON(_ locator: ReadiumShared.Locator) -> JSONValue? {
        guard let string = try? locator.jsonString(), let data = string.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(JSONValue.self, from: data)
    }
}

extension KeyedDecodingContainer {
    func decode(_ type: StoredLocator.Type, forKey key: Key) throws -> StoredLocator {
        (try? decodeIfPresent(type, forKey: key)) ?? StoredLocator()
    }
}
extension KeyedEncodingContainer {
    mutating func encode(_ value: StoredLocator, forKey key: Key) throws {
        if value.wrappedValue != nil { try encodeIfPresent(value, forKey: key) }
    }
}
