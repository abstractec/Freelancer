//
//  MCPValueBridge.swift
//  FreelancerMCP
//

import Foundation
import MCP

enum MCPValueBridge {
    static func jsonObject(from arguments: [String: Value]) throws -> [String: MCPJSONValue] {
        let data = try JSONEncoder().encode(arguments)
        return try JSONDecoder().decode([String: MCPJSONValue].self, from: data)
    }
    
    static func prettyJSON(_ value: MCPJSONValue) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(value)
        return String(decoding: data, as: UTF8.self)
    }
}
