//
//  AppBridgeClient.swift
//  FreelancerMCP
//

import Darwin
import Foundation

enum AppBridgeClient {
    static func call(tool: String, arguments: [String: MCPJSONValue]) throws -> MCPJSONValue {
        guard let socketURL = MCPAppGroup.socketURL(), let tokenURL = MCPAppGroup.tokenURL() else {
            throw BridgeClientError.appUnavailable
        }
        guard FileManager.default.fileExists(atPath: socketURL.path) else {
            throw BridgeClientError.appUnavailable
        }
        guard let token = try? String(contentsOf: tokenURL, encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines),
              !token.isEmpty else {
            throw BridgeClientError.appUnavailable
        }
        
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else {
            throw BridgeClientError.appUnavailable
        }
        defer { close(fd) }
        
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let pathBytes = socketURL.path.utf8CString
        guard pathBytes.count <= MemoryLayout.size(ofValue: addr.sun_path) else {
            throw BridgeClientError.appUnavailable
        }
        withUnsafeMutableBytes(of: &addr.sun_path) { raw in
            pathBytes.withUnsafeBytes { source in
                raw.copyBytes(from: source)
            }
        }
        
        let connected = withUnsafePointer(to: &addr) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPointer in
                Darwin.connect(fd, sockaddrPointer, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard connected == 0 else {
            throw BridgeClientError.appUnavailable
        }
        
        let request = MCPBridgeRequest(token: token, tool: tool, arguments: arguments)
        let payload = try JSONEncoder().encode(request)
        try MCPBridgeIO.writeMessage(payload, to: fd)
        let responseData = try MCPBridgeIO.readMessage(from: fd)
        let response = try JSONDecoder().decode(MCPBridgeResponse.self, from: responseData)
        if response.ok, let result = response.result {
            return result
        }
        throw BridgeClientError.server(response.error ?? "Freelancer returned an error.")
    }
}

enum BridgeClientError: Error, LocalizedError {
    case appUnavailable
    case server(String)
    
    var errorDescription: String? {
        switch self {
        case .appUnavailable:
            return MCPBridgeConstants.appUnavailableMessage
        case .server(let message):
            return message
        }
    }
}
