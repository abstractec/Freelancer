//
//  MCPCommandDispatcherTests.swift
//  FreelancerTests
//

import XCTest
import SwiftData
@testable import Freelancer

#if os(macOS)

@MainActor
final class MCPCommandDispatcherTests: XCTestCase {
    private var container: ModelContainer!
    private var dispatcher: MCPCommandDispatcher!
    
    override func setUpWithError() throws {
        // FreelancerTests also compiles the model sources, so qualify the app
        // module types that MCPCommandDispatcher actually reads and writes.
        let schema = Schema([
            Freelancer.Client.self,
            Freelancer.Project.self,
            Freelancer.Task.self,
            Freelancer.Billable.self,
            Freelancer.Rate.self,
            Freelancer.Tax.self,
            Freelancer.UserSettings.self,
            Freelancer.Invoice.self,
        ])
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        container = try ModelContainer(for: schema, configurations: [configuration])
        dispatcher = MCPCommandDispatcher(context: container.mainContext)
        _ = Freelancer.UserSettingsStore.shared(in: container.mainContext)
    }
    
    func testCreateListAndUpdateClient() throws {
        let created = try dispatcher.handle(tool: "create_client", arguments: [
            "name": .string("Acme"),
            "address": .string("1 High Street"),
        ])
        let id = try XCTUnwrap(created.objectValue?["id"]?.stringValue)
        
        let listed = try dispatcher.handle(tool: "list_clients", arguments: [:])
        XCTAssertEqual(listed.arrayValue?.count, 1)
        
        let updated = try dispatcher.handle(tool: "update_client", arguments: [
            "id": .string(id),
            "status": .string("won"),
            "payment_terms_days": .number(14),
        ])
        XCTAssertEqual(updated.objectValue?["status"]?.stringValue, "won")
        XCTAssertEqual(updated.objectValue?["payment_terms_days"]?.intValue, 14)
    }
    
    func testUnknownClientIdFails() throws {
        XCTAssertThrowsError(
            try dispatcher.handle(tool: "get_client", arguments: [
                "id": .string(UUID().uuidString),
            ])
        )
    }
    
    func testCreateClientRequiresName() throws {
        XCTAssertThrowsError(
            try dispatcher.handle(tool: "create_client", arguments: [
                "name": .string("   "),
            ])
        )
    }
    
    func testInvoiceIssueAndPay() throws {
        let client = try dispatcher.handle(tool: "create_client", arguments: ["name": .string("Acme")])
        let clientID = try XCTUnwrap(client.objectValue?["id"]?.stringValue)
        let project = try dispatcher.handle(tool: "create_project", arguments: [
            "client_id": .string(clientID),
            "name": .string("Website"),
        ])
        let projectID = try XCTUnwrap(project.objectValue?["id"]?.stringValue)
        let rate = try dispatcher.handle(tool: "create_rate", arguments: [
            "name": .string("Hourly"),
            "amount": .number(100),
            "currency": .string("GBP"),
            "time_interval": .string("hour"),
            "time_unit": .number(1),
        ])
        let rateID = try XCTUnwrap(rate.objectValue?["id"]?.stringValue)
        let billable = try dispatcher.handle(tool: "create_billable", arguments: [
            "project_id": .string(projectID),
            "details": .string("Build homepage"),
            "kind": .string("time"),
            "rate_id": .string(rateID),
            "start": .string("2026-01-01T09:00:00Z"),
            "end": .string("2026-01-01T11:00:00Z"),
        ])
        let billableID = try XCTUnwrap(billable.objectValue?["id"]?.stringValue)
        
        let invoice = try dispatcher.handle(tool: "create_invoice", arguments: [
            "project_id": .string(projectID),
            "billable_ids": .array([.string(billableID)]),
        ])
        XCTAssertEqual(invoice.objectValue?["status"]?.stringValue, "invoiced")
        let invoiceID = try XCTUnwrap(invoice.objectValue?["id"]?.stringValue)
        
        let paid = try dispatcher.handle(tool: "mark_invoice_paid", arguments: [
            "id": .string(invoiceID),
        ])
        XCTAssertEqual(paid.objectValue?["status"]?.stringValue, "paid")
        
        let unpaid = try dispatcher.handle(tool: "mark_invoice_unpaid", arguments: [
            "id": .string(invoiceID),
        ])
        XCTAssertEqual(unpaid.objectValue?["status"]?.stringValue, "invoiced")
    }
    
    func testInvoiceRejectsClosedBillable() throws {
        let client = try dispatcher.handle(tool: "create_client", arguments: ["name": .string("Acme")])
        let clientID = try XCTUnwrap(client.objectValue?["id"]?.stringValue)
        let project = try dispatcher.handle(tool: "create_project", arguments: [
            "client_id": .string(clientID),
            "name": .string("Website"),
        ])
        let projectID = try XCTUnwrap(project.objectValue?["id"]?.stringValue)
        let billable = try dispatcher.handle(tool: "create_billable", arguments: [
            "project_id": .string(projectID),
            "details": .string("Fixed fee"),
            "kind": .string("fixed"),
            "fixed_amount": .number(500),
            "currency": .string("GBP"),
        ])
        let billableID = try XCTUnwrap(billable.objectValue?["id"]?.stringValue)
        _ = try dispatcher.handle(tool: "update_billable", arguments: [
            "id": .string(billableID),
            "status": .string("cancelled"),
        ])
        
        XCTAssertThrowsError(
            try dispatcher.handle(tool: "create_invoice", arguments: [
                "project_id": .string(projectID),
                "billable_ids": .array([.string(billableID)]),
            ])
        )
    }
    
    func testTimeBillableRequiresRate() throws {
        let client = try dispatcher.handle(tool: "create_client", arguments: ["name": .string("Acme")])
        let clientID = try XCTUnwrap(client.objectValue?["id"]?.stringValue)
        let project = try dispatcher.handle(tool: "create_project", arguments: [
            "client_id": .string(clientID),
            "name": .string("Website"),
        ])
        let projectID = try XCTUnwrap(project.objectValue?["id"]?.stringValue)
        
        XCTAssertThrowsError(
            try dispatcher.handle(tool: "create_billable", arguments: [
                "project_id": .string(projectID),
                "details": .string("Hours"),
                "kind": .string("time"),
            ])
        )
    }
    
    func testDeleteClient() throws {
        let created = try dispatcher.handle(tool: "create_client", arguments: ["name": .string("Acme")])
        let id = try XCTUnwrap(created.objectValue?["id"]?.stringValue)
        _ = try dispatcher.handle(tool: "delete_client", arguments: ["id": .string(id)])
        let listed = try dispatcher.handle(tool: "list_clients", arguments: [:])
        XCTAssertEqual(listed.arrayValue?.count, 0)
    }
}

#endif
