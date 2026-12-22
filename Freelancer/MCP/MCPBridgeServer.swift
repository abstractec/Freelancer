//
//  MCPBridgeServer.swift
//  Freelancer
//

import Darwin
import Foundation
import Security
import SwiftData

#if os(macOS)

@MainActor
final class MCPBridgeController: ObservableObject {
    static let shared = MCPBridgeController()
    
    @Published private(set) var isEnabled: Bool
    @Published private(set) var isListening = false
    @Published private(set) var statusMessage = "MCP is off."
    @Published private(set) var lastError: String?
    
    private var container: ModelContainer?
    private var server: MCPBridgeServer?
    
    private init() {
        if UserDefaults.standard.object(forKey: MCPBridgeConstants.enabledDefaultsKey) == nil {
            UserDefaults.standard.set(true, forKey: MCPBridgeConstants.enabledDefaultsKey)
        }
        isEnabled = UserDefaults.standard.bool(forKey: MCPBridgeConstants.enabledDefaultsKey)
    }
    
    var helperPath: String {
        Bundle.main.bundleURL
            .appendingPathComponent("Contents/MacOS/FreelancerMCP")
            .path
    }
    
    var cursorConfigJSON: String {
        let escaped = helperPath
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        return """
        {
          "mcpServers": {
            "freelancer": {
              "command": "\(escaped)",
              "args": []
            }
          }
        }
        """
    }
    
    func start(container: ModelContainer) {
        self.container = container
        applyEnabledState()
    }
    
    func setEnabled(_ enabled: Bool) {
        isEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: MCPBridgeConstants.enabledDefaultsKey)
        applyEnabledState()
    }
    
    private func applyEnabledState() {
        guard isEnabled else {
            stopServer()
            statusMessage = "MCP is off. Enable it to let Cursor or Claude reach this Mac app."
            return
        }
        guard let container else { return }
        if server == nil {
            server = MCPBridgeServer(container: container)
        }
        do {
            try server?.start()
            isListening = true
            lastError = nil
            statusMessage = "Listening. Keep Freelancer open while an agent is connected."
        } catch {
            isListening = false
            lastError = error.localizedDescription
            statusMessage = "Could not start MCP: \(error.localizedDescription)"
        }
    }
    
    private func stopServer() {
        server?.stop()
        isListening = false
    }
}

final class MCPBridgeServer: @unchecked Sendable {
    private let container: ModelContainer
    private let queue = DispatchQueue(label: "com.abstractec.Freelancer.mcp-bridge")
    private var listenFD: Int32 = -1
    private var acceptSource: DispatchSourceRead?
    private var running = false
    
    init(container: ModelContainer) {
        self.container = container
    }
    
    func start() throws {
        if running { return }
        guard let socketURL = MCPAppGroup.socketURL(), let tokenURL = MCPAppGroup.tokenURL() else {
            throw MCPCommandError(message: "The Freelancer App Group container is unavailable.")
        }
        
        try ensureToken(at: tokenURL)
        unlink(socketURL.path)
        
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else {
            throw MCPCommandError(message: "Could not create the MCP socket.")
        }
        
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let path = socketURL.path
        let pathBytes = path.utf8CString
        guard pathBytes.count <= MemoryLayout.size(ofValue: addr.sun_path) else {
            close(fd)
            throw MCPCommandError(message: "The MCP socket path is too long.")
        }
        withUnsafeMutableBytes(of: &addr.sun_path) { raw in
            pathBytes.withUnsafeBytes { source in
                raw.copyBytes(from: source)
            }
        }
        
        let bindResult = withUnsafePointer(to: &addr) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPointer in
                Darwin.bind(fd, sockaddrPointer, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard bindResult == 0, listen(fd, 8) == 0 else {
            close(fd)
            throw MCPCommandError(message: "Could not bind the MCP socket.")
        }
        
        listenFD = fd
        running = true
        
        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        source.setEventHandler { [weak self] in
            self?.acceptClient()
        }
        source.setCancelHandler {
            close(fd)
        }
        acceptSource = source
        source.resume()
    }
    
    func stop() {
        running = false
        acceptSource?.cancel()
        acceptSource = nil
        listenFD = -1
        if let socketURL = MCPAppGroup.socketURL() {
            unlink(socketURL.path)
        }
    }
    
    private func acceptClient() {
        guard listenFD >= 0 else { return }
        let clientFD = accept(listenFD, nil, nil)
        guard clientFD >= 0 else { return }
        queue.async { [weak self] in
            self?.handleClient(clientFD)
        }
    }
    
    private func handleClient(_ fd: Int32) {
        defer { close(fd) }
        do {
            let payload = try MCPBridgeIO.readMessage(from: fd)
            let request = try JSONDecoder().decode(MCPBridgeRequest.self, from: payload)
            let response = process(request)
            let data = try JSONEncoder().encode(response)
            try MCPBridgeIO.writeMessage(data, to: fd)
        } catch {
            let response = MCPBridgeResponse.failure(error.localizedDescription)
            if let data = try? JSONEncoder().encode(response) {
                try? MCPBridgeIO.writeMessage(data, to: fd)
            }
        }
    }
    
    private func process(_ request: MCPBridgeRequest) -> MCPBridgeResponse {
        guard let tokenURL = MCPAppGroup.tokenURL(),
              let expected = try? String(contentsOf: tokenURL, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines),
              !expected.isEmpty else {
            return .failure("MCP token is missing. Restart Freelancer and try again.")
        }
        guard request.token == expected else {
            return .failure("MCP token was rejected.")
        }
        guard UserDefaults.standard.bool(forKey: MCPBridgeConstants.enabledDefaultsKey) else {
            return .failure(MCPBridgeConstants.appUnavailableMessage)
        }
        
        let box = MCPBridgeResponseBox()
        let semaphore = DispatchSemaphore(value: 0)
        let container = self.container
        _Concurrency.Task { @MainActor in
            let dispatcher = MCPCommandDispatcher(context: container.mainContext)
            do {
                let result = try dispatcher.handle(tool: request.tool, arguments: request.arguments)
                box.response = .success(result)
            } catch {
                box.response = .failure(error.localizedDescription)
            }
            semaphore.signal()
        }
        semaphore.wait()
        return box.response
    }
    
    private func ensureToken(at url: URL) throws {
        if let existing = try? String(contentsOf: url, encoding: .utf8),
           !existing.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return
        }
        var bytes = [UInt8](repeating: 0, count: 32)
        let status = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        guard status == errSecSuccess else {
            throw MCPCommandError(message: "Could not create an MCP token.")
        }
        let token = bytes.map { String(format: "%02x", $0) }.joined()
        try token.write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}

private final class MCPBridgeResponseBox: @unchecked Sendable {
    var response = MCPBridgeResponse.failure("MCP request failed.")
}

#endif
