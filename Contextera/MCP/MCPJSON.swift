import Foundation

/// Compact JSON for one MCP message. Encoded text never contains a newline, so stdio can split on lines.
enum MCPJSON {
    static func object(from line: String) -> [String: Any]? {
        guard let data = line.data(using: .utf8),
              let value = try? JSONSerialization.jsonObject(with: data),
              let object = value as? [String: Any] else { return nil }
        return object
    }

    static func line(_ object: [String: Any]) -> String {
        guard JSONSerialization.isValidJSONObject(object),
              let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]),
              let text = String(data: data, encoding: .utf8) else {
            return #"{"error":{"code":-32603,"message":"Could not encode the response"},"id":null,"jsonrpc":"2.0"}"#
        }
        return text
    }

    static func text(_ value: Any?) -> String? {
        guard let value, !(value is NSNull) else { return nil }
        if let text = value as? String { return text }
        return nil
    }
}
