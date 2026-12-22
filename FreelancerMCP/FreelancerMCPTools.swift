//
//  FreelancerMCPTools.swift
//  FreelancerMCP
//

import Foundation
import MCP

struct FreelancerMCPTool {
    let definition: Tool
}

enum FreelancerMCPTools {
    static let all: [FreelancerMCPTool] = [
        tool("list_clients", "List clients, optionally filtered by status or a name/details query.", [
            "status": string("Client status: pending, won, lost, or expired."),
            "query": string("Case-insensitive search in name and details."),
        ]),
        tool("get_client", "Get one client by id.", ["id": string("Client UUID.")], required: ["id"]),
        tool("create_client", "Create a client. Name is required.", [
            "name": string("Client name."),
            "details": string("Client notes."),
            "address": string("Billing address."),
            "status": string("pending, won, lost, or expired."),
            "payment_terms_days": integer("Days until an invoice is due. Default 30."),
        ], required: ["name"]),
        tool("update_client", "Update a client.", [
            "id": string("Client UUID."),
            "name": string("Client name."),
            "details": string("Client notes."),
            "address": string("Billing address."),
            "status": string("pending, won, lost, or expired."),
            "payment_terms_days": integer("Days until an invoice is due."),
        ], required: ["id"]),
        tool("delete_client", "Delete a client. Related projects and tasks are unlinked.", [
            "id": string("Client UUID."),
        ], required: ["id"]),
        
        tool("list_projects", "List projects, optionally filtered by client or status.", [
            "client_id": string("Client UUID."),
            "status": string("pending, won, lost, or expired."),
        ]),
        tool("get_project", "Get one project by id.", ["id": string("Project UUID.")], required: ["id"]),
        tool("create_project", "Create a project for a client.", [
            "client_id": string("Client UUID."),
            "name": string("Project name."),
            "details": string("Project notes."),
            "status": string("pending, won, lost, or expired."),
            "start_date": string("ISO-8601 start date."),
            "end_date": string("ISO-8601 end date."),
        ], required: ["client_id", "name"]),
        tool("update_project", "Update a project.", [
            "id": string("Project UUID."),
            "client_id": string("Move the project to this client."),
            "name": string("Project name."),
            "details": string("Project notes."),
            "status": string("pending, won, lost, or expired."),
            "start_date": string("ISO-8601 start date."),
            "end_date": string("ISO-8601 end date."),
        ], required: ["id"]),
        tool("delete_project", "Delete a project. Related tasks, billables, and invoices are unlinked.", [
            "id": string("Project UUID."),
        ], required: ["id"]),
        
        tool("list_tasks", "List tasks, optionally filtered by client, project, or status.", [
            "client_id": string("Client UUID."),
            "project_id": string("Project UUID."),
            "status": string("pending, done, or cancelled."),
        ]),
        tool("get_task", "Get one task by id.", ["id": string("Task UUID.")], required: ["id"]),
        tool("create_task", "Create a task on a client or project.", [
            "name": string("Task name."),
            "details": string("Task notes."),
            "client_id": string("Client UUID. Required unless project_id is set."),
            "project_id": string("Project UUID. Required unless client_id is set."),
            "status": string("pending, done, or cancelled."),
            "priority": string("high, medium, or low."),
            "has_due_date": boolean("Whether the task has a due date."),
            "due_date": string("ISO-8601 due date."),
        ], required: ["name"]),
        tool("update_task", "Update a task.", [
            "id": string("Task UUID."),
            "name": string("Task name."),
            "details": string("Task notes."),
            "client_id": string("Attach the task to this client."),
            "project_id": string("Attach the task to this project."),
            "status": string("pending, done, or cancelled."),
            "priority": string("high, medium, or low."),
            "has_due_date": boolean("Whether the task has a due date."),
            "due_date": string("ISO-8601 due date, or null to clear."),
        ], required: ["id"]),
        tool("delete_task", "Delete a task.", ["id": string("Task UUID.")], required: ["id"]),
        
        tool("list_billables", "List billables, optionally filtered by project or status.", [
            "project_id": string("Project UUID."),
            "status": string("new, cancelled, invoiced, or paid."),
        ]),
        tool("get_billable", "Get one billable by id.", ["id": string("Billable UUID.")], required: ["id"]),
        tool("create_billable", "Create a time or fixed-cost billable on a project.", [
            "project_id": string("Project UUID."),
            "details": string("Billable description."),
            "kind": string("time or fixed. Default time."),
            "start": string("ISO-8601 start."),
            "end": string("ISO-8601 end."),
            "rate_id": string("Rate UUID. Required for time billables."),
            "fixed_amount": number("Amount for a fixed-cost billable."),
            "currency": string("Currency code or label."),
        ], required: ["project_id", "details"]),
        tool("update_billable", "Update a billable.", [
            "id": string("Billable UUID."),
            "details": string("Billable description."),
            "kind": string("time or fixed."),
            "start": string("ISO-8601 start."),
            "end": string("ISO-8601 end."),
            "rate_id": string("Rate UUID."),
            "fixed_amount": number("Amount for a fixed-cost billable."),
            "currency": string("Currency code or label."),
            "status": string("new, cancelled, invoiced, or paid."),
        ], required: ["id"]),
        tool("delete_billable", "Delete a billable.", ["id": string("Billable UUID.")], required: ["id"]),
        
        tool("list_invoices", "List invoices, optionally filtered by project, status, or past due.", [
            "project_id": string("Project UUID."),
            "status": string("new, cancelled, invoiced, or paid."),
            "past_due": boolean("If true, only past-due invoices."),
        ]),
        tool("get_invoice", "Get one invoice by id.", ["id": string("Invoice UUID.")], required: ["id"]),
        tool("create_invoice", "Create and issue an invoice from open billables on a project.", [
            "project_id": string("Project UUID."),
            "billable_ids": uuidArray("Open billable UUIDs to include."),
            "tax_id": string("Optional tax UUID."),
            "sequence": integer("Optional invoice number. Defaults to the next company number."),
        ], required: ["project_id", "billable_ids"]),
        tool("update_invoice", "Update an invoice's billables, tax, or number.", [
            "id": string("Invoice UUID."),
            "billable_ids": uuidArray("Billable UUIDs that should remain on the invoice."),
            "tax_id": string("Tax UUID, or empty to clear tax."),
            "sequence": integer("Invoice number."),
        ], required: ["id"]),
        tool("mark_invoice_paid", "Mark an invoice and its billables as paid.", [
            "id": string("Invoice UUID."),
        ], required: ["id"]),
        tool("mark_invoice_unpaid", "Mark a paid invoice as unpaid/outstanding.", [
            "id": string("Invoice UUID."),
        ], required: ["id"]),
        tool("delete_invoice", "Delete an invoice and reopen its billables.", [
            "id": string("Invoice UUID."),
        ], required: ["id"]),
        
        tool("list_rates", "List billing rates.", [:]),
        tool("create_rate", "Create a billing rate.", [
            "name": string("Rate name."),
            "amount": integer("Amount charged per time unit."),
            "currency": string("Currency code or label."),
            "time_interval": string("minute, hour, or day."),
            "time_unit": integer("Number of intervals in one billed unit. Default 1."),
        ], required: ["name"]),
        tool("update_rate", "Update a billing rate.", [
            "id": string("Rate UUID."),
            "name": string("Rate name."),
            "amount": integer("Amount charged per time unit."),
            "currency": string("Currency code or label."),
            "time_interval": string("minute, hour, or day."),
            "time_unit": integer("Number of intervals in one billed unit."),
        ], required: ["id"]),
        tool("delete_rate", "Delete a billing rate.", ["id": string("Rate UUID.")], required: ["id"]),
        
        tool("list_taxes", "List taxes.", [:]),
        tool("create_tax", "Create a tax.", [
            "name": string("Tax name."),
            "rate": number("Tax percentage."),
        ], required: ["name"]),
        tool("update_tax", "Update a tax.", [
            "id": string("Tax UUID."),
            "name": string("Tax name."),
            "rate": number("Tax percentage."),
        ], required: ["id"]),
        tool("delete_tax", "Delete a tax.", ["id": string("Tax UUID.")], required: ["id"]),
        
        tool("get_settings", "Get company invoice settings.", [:]),
        tool("update_settings", "Update company invoice settings.", [
            "company_name": string("Company name printed on invoices."),
            "address": string("Company address."),
            "bank_details": string("Bank details printed on invoices."),
            "invoice_sequence": integer("Next invoice number."),
        ]),
    ]
    
    private static func tool(
        _ name: String,
        _ description: String,
        _ properties: [String: Value],
        required: [String] = []
    ) -> FreelancerMCPTool {
        var schema: [String: Value] = [
            "type": "object",
            "properties": .object(properties),
        ]
        if !required.isEmpty {
            schema["required"] = .array(required.map { .string($0) })
        }
        return FreelancerMCPTool(
            definition: Tool(name: name, description: description, inputSchema: .object(schema))
        )
    }
    
    private static func string(_ description: String) -> Value {
        .object(["type": "string", "description": .string(description)])
    }
    
    private static func integer(_ description: String) -> Value {
        .object(["type": "integer", "description": .string(description)])
    }
    
    private static func number(_ description: String) -> Value {
        .object(["type": "number", "description": .string(description)])
    }
    
    private static func boolean(_ description: String) -> Value {
        .object(["type": "boolean", "description": .string(description)])
    }
    
    private static func uuidArray(_ description: String) -> Value {
        .object([
            "type": "array",
            "description": .string(description),
            "items": .object(["type": "string"]),
        ])
    }
}
