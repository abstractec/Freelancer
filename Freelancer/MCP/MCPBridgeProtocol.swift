//
//  MCPBridgeProtocol.swift
//  Freelancer
//

#if os(macOS)
import Darwin
import Foundation

enum MCPBridgeConstants {
    static let appGroupInfoKey = "FreelancerAppGroup"
    static let socketFileName = "mcp.sock"
    static let tokenFileName = "mcp.token"
    static let enabledDefaultsKey = "mcpServerEnabled"
    static let maxMessageBytes = 8 * 1024 * 1024
    static let appUnavailableMessage = "Open Freelancer on this Mac and try again. The MCP server only works while the Mac app is running and MCP is enabled in Settings."
}

struct MCPBridgeRequest: Codable {
    var token: String
    var tool: String
    var arguments: [String: MCPJSONValue]
}

struct MCPBridgeResponse: Codable {
    var ok: Bool
    var result: MCPJSONValue?
    var error: String?
    
    static func success(_ result: MCPJSONValue) -> MCPBridgeResponse {
        MCPBridgeResponse(ok: true, result: result, error: nil)
    }
    
    static func failure(_ message: String) -> MCPBridgeResponse {
        MCPBridgeResponse(ok: false, result: nil, error: message)
    }
}

enum MCPJSONValue: Codable, Equatable {
    case string(String)
    case number(Double)
    case bool(Bool)
    case object([String: MCPJSONValue])
    case array([MCPJSONValue])
    case null
    
    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Int.self) {
            self = .number(Double(value))
        } else if let value = try? container.decode(Double.self) {
            self = .number(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode([String: MCPJSONValue].self) {
            self = .object(value)
        } else if let value = try? container.decode([MCPJSONValue].self) {
            self = .array(value)
        } else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unsupported JSON value")
        }
    }
    
    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .string(let value):
            try container.encode(value)
        case .number(let value):
            if value.rounded() == value, value >= Double(Int.min), value <= Double(Int.max) {
                try container.encode(Int(value))
            } else {
                try container.encode(value)
            }
        case .bool(let value):
            try container.encode(value)
        case .object(let value):
            try container.encode(value)
        case .array(let value):
            try container.encode(value)
        case .null:
            try container.encodeNil()
        }
    }
    
    var stringValue: String? {
        if case .string(let value) = self { return value }
        return nil
    }
    
    var boolValue: Bool? {
        if case .bool(let value) = self { return value }
        return nil
    }
    
    var doubleValue: Double? {
        if case .number(let value) = self { return value }
        if case .string(let value) = self { return Double(value) }
        return nil
    }
    
    var intValue: Int? {
        guard let value = doubleValue, value.rounded() == value else { return nil }
        return Int(value)
    }
    
    var objectValue: [String: MCPJSONValue]? {
        if case .object(let value) = self { return value }
        return nil
    }
    
    var arrayValue: [MCPJSONValue]? {
        if case .array(let value) = self { return value }
        return nil
    }
    
    var isNull: Bool {
        if case .null = self { return true }
        return false
    }
}

enum MCPBridgeFraming {
    static func encode(_ payload: Data) -> Data {
        var length = UInt32(payload.count).bigEndian
        var framed = Data(bytes: &length, count: 4)
        framed.append(payload)
        return framed
    }
    
    static func payloadLength(from header: Data) -> UInt32? {
        guard header.count == 4 else { return nil }
        return header.withUnsafeBytes { raw in
            UInt32(bigEndian: raw.loadUnaligned(as: UInt32.self))
        }
    }
}

enum MCPAppGroup {
    static func identifier(from bundle: Bundle = .main) -> String? {
        if let value = bundle.object(forInfoDictionaryKey: MCPBridgeConstants.appGroupInfoKey) as? String {
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty, !trimmed.contains("$(") {
                return trimmed
            }
        }
        return candidateIdentifiers(from: bundle).first { identifier in
            FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: identifier) != nil
        }
    }
    
    static func candidateIdentifiers(from bundle: Bundle = .main) -> [String] {
        var identifiers: [String] = []
        if let value = bundle.object(forInfoDictionaryKey: MCPBridgeConstants.appGroupInfoKey) as? String {
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty, !trimmed.contains("$(") {
                identifiers.append(trimmed)
            }
        }
        // Team-prefixed macOS App Group used by Freelancer.entitlements.
        identifiers.append("SM33J5TYWZ.com.abstractec.Freelancer")
        var seen = Set<String>()
        return identifiers.filter { seen.insert($0).inserted }
    }
    
    static func containerURL(from bundle: Bundle = .main) -> URL? {
        guard let identifier = identifier(from: bundle) else { return nil }
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: identifier)
    }
    
    static func socketURL(from bundle: Bundle = .main) -> URL? {
        containerURL(from: bundle)?.appendingPathComponent(MCPBridgeConstants.socketFileName)
    }
    
    static func tokenURL(from bundle: Bundle = .main) -> URL? {
        containerURL(from: bundle)?.appendingPathComponent(MCPBridgeConstants.tokenFileName)
    }
}

enum MCPBridgeIO {
    static func writeAll(_ data: Data, to fd: Int32) throws {
        try data.withUnsafeBytes { raw in
            guard let base = raw.bindMemory(to: UInt8.self).baseAddress else { return }
            var sent = 0
            while sent < data.count {
                let written = Darwin.write(fd, base.advanced(by: sent), data.count - sent)
                if written <= 0 {
                    throw MCPBridgeIOError.writeFailed
                }
                sent += written
            }
        }
    }
    
    static func readExact(_ fd: Int32, count: Int) throws -> Data {
        var data = Data(count: count)
        try data.withUnsafeMutableBytes { raw in
            guard let base = raw.bindMemory(to: UInt8.self).baseAddress else { return }
            var received = 0
            while received < count {
                let n = Darwin.read(fd, base.advanced(by: received), count - received)
                if n <= 0 {
                    throw MCPBridgeIOError.readFailed
                }
                received += n
            }
        }
        return data
    }
    
    static func writeMessage(_ payload: Data, to fd: Int32) throws {
        guard payload.count <= MCPBridgeConstants.maxMessageBytes else {
            throw MCPBridgeIOError.messageTooLarge
        }
        try writeAll(MCPBridgeFraming.encode(payload), to: fd)
    }
    
    static func readMessage(from fd: Int32) throws -> Data {
        let header = try readExact(fd, count: 4)
        guard let length = MCPBridgeFraming.payloadLength(from: header) else {
            throw MCPBridgeIOError.readFailed
        }
        guard length > 0, length <= MCPBridgeConstants.maxMessageBytes else {
            throw MCPBridgeIOError.messageTooLarge
        }
        return try readExact(fd, count: Int(length))
    }
}

enum MCPBridgeIOError: Error {
    case writeFailed
    case readFailed
    case messageTooLarge
}

#endif
