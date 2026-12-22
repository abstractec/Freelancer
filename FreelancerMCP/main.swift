//
//  main.swift
//  FreelancerMCP
//

import Foundation
import MCP

let server = Server(
    name: "freelancer",
    version: "1.0.0",
    instructions: "Read and write Freelancer clients, projects, tasks, billables, invoices, rates, taxes, and company settings. The Freelancer Mac app must be open with MCP enabled."
)

for tool in FreelancerMCPTools.all {
    await server.addTool(tool.definition) { arguments, _ in
        do {
            let jsonArguments = try MCPValueBridge.jsonObject(from: arguments)
            let result = try AppBridgeClient.call(tool: tool.definition.name, arguments: jsonArguments)
            return .text(try MCPValueBridge.prettyJSON(result))
        } catch {
            return .error(error.localizedDescription)
        }
    }
}

do {
    try await server.start(transport: StdioTransport())
    try await server.waitUntilFinished()
} catch {
    FileHandle.standardError.write(Data("FreelancerMCP: \(error)\n".utf8))
    exit(1)
}
