//
//  MCPCommandDispatcher.swift
//  Freelancer
//

import Foundation
import SwiftData

#if os(macOS)

struct MCPCommandError: Error, LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

@MainActor
final class MCPCommandDispatcher {
    private let context: ModelContext
    private let isoFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()
    private let isoFormatterNoFraction: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()
    
    init(context: ModelContext) {
        self.context = context
    }
    
    func handle(tool: String, arguments: [String: MCPJSONValue]) throws -> MCPJSONValue {
        ModelIDBackfill.run(in: context)
        
        switch tool {
        case "list_clients": return try listClients(arguments)
        case "get_client": return try getClient(arguments)
        case "create_client": return try createClient(arguments)
        case "update_client": return try updateClient(arguments)
        case "delete_client": return try deleteClient(arguments)
            
        case "list_projects": return try listProjects(arguments)
        case "get_project": return try getProject(arguments)
        case "create_project": return try createProject(arguments)
        case "update_project": return try updateProject(arguments)
        case "delete_project": return try deleteProject(arguments)
            
        case "list_tasks": return try listTasks(arguments)
        case "get_task": return try getTask(arguments)
        case "create_task": return try createTask(arguments)
        case "update_task": return try updateTask(arguments)
        case "delete_task": return try deleteTask(arguments)
            
        case "list_billables": return try listBillables(arguments)
        case "get_billable": return try getBillable(arguments)
        case "create_billable": return try createBillable(arguments)
        case "update_billable": return try updateBillable(arguments)
        case "delete_billable": return try deleteBillable(arguments)
            
        case "list_invoices": return try listInvoices(arguments)
        case "get_invoice": return try getInvoice(arguments)
        case "create_invoice": return try createInvoice(arguments)
        case "update_invoice": return try updateInvoice(arguments)
        case "mark_invoice_paid": return try markInvoicePaid(arguments)
        case "mark_invoice_unpaid": return try markInvoiceUnpaid(arguments)
        case "delete_invoice": return try deleteInvoice(arguments)
            
        case "list_rates": return try listRates()
        case "create_rate": return try createRate(arguments)
        case "update_rate": return try updateRate(arguments)
        case "delete_rate": return try deleteRate(arguments)
            
        case "list_taxes": return try listTaxes()
        case "create_tax": return try createTax(arguments)
        case "update_tax": return try updateTax(arguments)
        case "delete_tax": return try deleteTax(arguments)
            
        case "get_settings": return try getSettings()
        case "update_settings": return try updateSettings(arguments)
            
        default:
            throw MCPCommandError(message: "Unknown tool '\(tool)'.")
        }
    }
    
    // MARK: - Clients
    
    private func listClients(_ arguments: [String: MCPJSONValue]) throws -> MCPJSONValue {
        var clients = try fetch(Client.self).sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        if let status = optionalString(arguments, "status") {
            clients = clients.filter { $0.status.rawValue == status }
        }
        if let query = optionalString(arguments, "query")?.lowercased(), !query.isEmpty {
            clients = clients.filter {
                $0.name.lowercased().contains(query) || $0.details.lowercased().contains(query)
            }
        }
        return .array(clients.map(encodeClient))
    }
    
    private func getClient(_ arguments: [String: MCPJSONValue]) throws -> MCPJSONValue {
        encodeClient(try client(id: try requiredUUID(arguments, "id")))
    }
    
    private func createClient(_ arguments: [String: MCPJSONValue]) throws -> MCPJSONValue {
        let name = try requiredNonEmptyString(arguments, "name")
        let client = Client(
            timestamp: Date(),
            name: name,
            details: optionalString(arguments, "details") ?? "",
            status: try optionalEnum(arguments, "status", as: Client.ClientStatus.self) ?? .pending,
            address: optionalString(arguments, "address") ?? "",
            paymentTermsDays: max(optionalInt(arguments, "payment_terms_days") ?? 30, 0),
            projects: [],
            tasks: []
        )
        context.insert(client)
        try save()
        return encodeClient(client)
    }
    
    private func updateClient(_ arguments: [String: MCPJSONValue]) throws -> MCPJSONValue {
        let client = try client(id: try requiredUUID(arguments, "id"))
        if let name = optionalString(arguments, "name") {
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { throw MCPCommandError(message: "Client name cannot be empty.") }
            client.name = trimmed
        }
        if arguments["details"] != nil { client.details = optionalString(arguments, "details") ?? "" }
        if arguments["address"] != nil { client.address = optionalString(arguments, "address") ?? "" }
        if let status = try optionalEnum(arguments, "status", as: Client.ClientStatus.self) {
            client.status = status
        }
        if let days = optionalInt(arguments, "payment_terms_days") {
            client.paymentTermsDays = max(days, 0)
        }
        try save()
        return encodeClient(client)
    }
    
    private func deleteClient(_ arguments: [String: MCPJSONValue]) throws -> MCPJSONValue {
        let client = try client(id: try requiredUUID(arguments, "id"))
        let id = client.id
        context.delete(client)
        try save()
        return .object(["deleted": .bool(true), "id": .string(id.uuidString)])
    }
    
    // MARK: - Projects
    
    private func listProjects(_ arguments: [String: MCPJSONValue]) throws -> MCPJSONValue {
        var projects = try fetch(Project.self)
        if let clientID = try optionalUUID(arguments, "client_id") {
            projects = projects.filter { $0.client?.id == clientID }
        }
        if let status = optionalString(arguments, "status") {
            projects = projects.filter { $0.status.rawValue == status }
        }
        projects.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        return .array(projects.map(encodeProject))
    }
    
    private func getProject(_ arguments: [String: MCPJSONValue]) throws -> MCPJSONValue {
        encodeProject(try project(id: try requiredUUID(arguments, "id")))
    }
    
    private func createProject(_ arguments: [String: MCPJSONValue]) throws -> MCPJSONValue {
        let name = try requiredNonEmptyString(arguments, "name")
        let client = try client(id: try requiredUUID(arguments, "client_id"))
        let project = Project(
            timestamp: Date(),
            name: name,
            status: try optionalEnum(arguments, "status", as: Project.ProjectStatus.self) ?? .pending,
            client: client,
            details: optionalString(arguments, "details") ?? "",
            tasks: [],
            billables: []
        )
        project.startDate = try optionalDate(arguments, "start_date")
        project.endDate = try optionalDate(arguments, "end_date")
        context.insert(project)
        try save()
        return encodeProject(project)
    }
    
    private func updateProject(_ arguments: [String: MCPJSONValue]) throws -> MCPJSONValue {
        let project = try project(id: try requiredUUID(arguments, "id"))
        if let name = optionalString(arguments, "name") {
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { throw MCPCommandError(message: "Project name cannot be empty.") }
            project.name = trimmed
        }
        if arguments["details"] != nil { project.details = optionalString(arguments, "details") ?? "" }
        if let status = try optionalEnum(arguments, "status", as: Project.ProjectStatus.self) {
            project.status = status
        }
        if arguments["start_date"] != nil { project.startDate = try optionalDate(arguments, "start_date") }
        if arguments["end_date"] != nil { project.endDate = try optionalDate(arguments, "end_date") }
        if let clientID = try optionalUUID(arguments, "client_id") {
            project.client = try client(id: clientID)
        }
        try save()
        return encodeProject(project)
    }
    
    private func deleteProject(_ arguments: [String: MCPJSONValue]) throws -> MCPJSONValue {
        let project = try project(id: try requiredUUID(arguments, "id"))
        let id = project.id
        context.delete(project)
        try save()
        return .object(["deleted": .bool(true), "id": .string(id.uuidString)])
    }
    
    // MARK: - Tasks
    
    private func listTasks(_ arguments: [String: MCPJSONValue]) throws -> MCPJSONValue {
        var tasks = try fetch(Task.self)
        if let clientID = try optionalUUID(arguments, "client_id") {
            tasks = tasks.filter { $0.client?.id == clientID }
        }
        if let projectID = try optionalUUID(arguments, "project_id") {
            tasks = tasks.filter { $0.project?.id == projectID }
        }
        if let status = optionalString(arguments, "status") {
            tasks = tasks.filter { $0.status.rawValue == status }
        }
        tasks.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        return .array(tasks.map(encodeTask))
    }
    
    private func getTask(_ arguments: [String: MCPJSONValue]) throws -> MCPJSONValue {
        encodeTask(try task(id: try requiredUUID(arguments, "id")))
    }
    
    private func createTask(_ arguments: [String: MCPJSONValue]) throws -> MCPJSONValue {
        let name = try requiredNonEmptyString(arguments, "name")
        let clientID = try optionalUUID(arguments, "client_id")
        let projectID = try optionalUUID(arguments, "project_id")
        guard clientID != nil || projectID != nil else {
            throw MCPCommandError(message: "create_task requires client_id or project_id.")
        }
        
        let dueDate = try optionalDate(arguments, "due_date")
        let hasDueDate = optionalBool(arguments, "has_due_date") ?? (dueDate != nil)
        let task = Task(
            name: name,
            details: optionalString(arguments, "details") ?? "",
            hasDueDate: hasDueDate,
            dueDate: hasDueDate ? (dueDate ?? Date()) : nil,
            priority: try optionalEnum(arguments, "priority", as: TaskPriority.self) ?? .low,
            status: try optionalEnum(arguments, "status", as: TaskStatus.self) ?? .pending,
            timestamp: Date()
        )
        
        if let projectID {
            let project = try project(id: projectID)
            task.project = project
            task.client = project.client
        } else if let clientID {
            task.client = try client(id: clientID)
        }
        
        context.insert(task)
        try save()
        return encodeTask(task)
    }
    
    private func updateTask(_ arguments: [String: MCPJSONValue]) throws -> MCPJSONValue {
        let task = try task(id: try requiredUUID(arguments, "id"))
        if let name = optionalString(arguments, "name") {
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { throw MCPCommandError(message: "Task name cannot be empty.") }
            task.name = trimmed
        }
        if arguments["details"] != nil { task.details = optionalString(arguments, "details") ?? "" }
        if let status = try optionalEnum(arguments, "status", as: TaskStatus.self) {
            task.status = status
        }
        if let priority = try optionalEnum(arguments, "priority", as: TaskPriority.self) {
            task.priority = priority
        }
        if arguments["due_date"] != nil {
            task.dueDate = try optionalDate(arguments, "due_date")
            task.hasDueDate = task.dueDate != nil
        }
        if let hasDueDate = optionalBool(arguments, "has_due_date") {
            task.hasDueDate = hasDueDate
            if !hasDueDate { task.dueDate = nil }
        }
        if let projectID = try optionalUUID(arguments, "project_id") {
            let project = try project(id: projectID)
            task.project = project
            task.client = project.client
        } else if let clientID = try optionalUUID(arguments, "client_id") {
            task.client = try client(id: clientID)
            task.project = nil
        }
        try save()
        return encodeTask(task)
    }
    
    private func deleteTask(_ arguments: [String: MCPJSONValue]) throws -> MCPJSONValue {
        let task = try task(id: try requiredUUID(arguments, "id"))
        let id = task.id
        context.delete(task)
        try save()
        return .object(["deleted": .bool(true), "id": .string(id.uuidString)])
    }
    
    // MARK: - Billables
    
    private func listBillables(_ arguments: [String: MCPJSONValue]) throws -> MCPJSONValue {
        var billables = try fetch(Billable.self)
        if let projectID = try optionalUUID(arguments, "project_id") {
            billables = billables.filter { $0.project?.id == projectID }
        }
        if let status = optionalString(arguments, "status") {
            billables = billables.filter { ($0.status ?? .new).rawValue == status }
        }
        billables.sort { $0.start < $1.start }
        return .array(billables.map(encodeBillable))
    }
    
    private func getBillable(_ arguments: [String: MCPJSONValue]) throws -> MCPJSONValue {
        encodeBillable(try billable(id: try requiredUUID(arguments, "id")))
    }
    
    private func createBillable(_ arguments: [String: MCPJSONValue]) throws -> MCPJSONValue {
        let project = try project(id: try requiredUUID(arguments, "project_id"))
        let details = try requiredNonEmptyString(arguments, "details")
        let kind = try optionalEnum(arguments, "kind", as: BillableKind.self) ?? .time
        let start = try optionalDate(arguments, "start") ?? Date()
        let end = try optionalDate(arguments, "end") ?? start
        let billable = Billable(start: start, end: end, details: details, project: project, kind: kind)
        try applyBillableFields(billable, arguments: arguments, kind: kind, isCreate: true)
        context.insert(billable)
        if !project.billables.contains(where: { $0.id == billable.id }) {
            project.billables.append(billable)
        }
        try save()
        return encodeBillable(billable)
    }
    
    private func updateBillable(_ arguments: [String: MCPJSONValue]) throws -> MCPJSONValue {
        let billable = try billable(id: try requiredUUID(arguments, "id"))
        if let details = optionalString(arguments, "details") {
            let trimmed = details.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { throw MCPCommandError(message: "Billable details cannot be empty.") }
            billable.details = trimmed
        }
        if let start = try optionalDate(arguments, "start") { billable.start = start }
        if let end = try optionalDate(arguments, "end") { billable.end = end }
        let kind = try optionalEnum(arguments, "kind", as: BillableKind.self) ?? billable.resolvedKind
        try applyBillableFields(billable, arguments: arguments, kind: kind, isCreate: false)
        if let status = try optionalEnum(arguments, "status", as: BillableStatus.self) {
            billable.status = status
            if status == .new || status == .cancelled {
                billable.invoice = nil
            }
        }
        try save()
        return encodeBillable(billable)
    }
    
    private func deleteBillable(_ arguments: [String: MCPJSONValue]) throws -> MCPJSONValue {
        let billable = try billable(id: try requiredUUID(arguments, "id"))
        let id = billable.id
        if let project = billable.project, let index = project.billables.firstIndex(where: { $0.id == id }) {
            project.billables.remove(at: index)
        }
        context.delete(billable)
        try save()
        return .object(["deleted": .bool(true), "id": .string(id.uuidString)])
    }
    
    private func applyBillableFields(_ billable: Billable, arguments: [String: MCPJSONValue], kind: BillableKind, isCreate: Bool) throws {
        billable.resolvedKind = kind
        if billable.status == nil {
            billable.status = .new
        }
        
        switch kind {
        case .time:
            if let rateID = try optionalUUID(arguments, "rate_id") {
                billable.rate = try rate(id: rateID)
            } else if isCreate || billable.rate == nil {
                throw MCPCommandError(message: "Time-based billables require rate_id.")
            }
            billable.fixedAmount = 0
            billable.currency = billable.rate?.currency ?? optionalString(arguments, "currency") ?? ""
        case .fixed:
            billable.rate = nil
            if let amount = optionalDouble(arguments, "fixed_amount") {
                billable.fixedAmount = amount
            } else if isCreate {
                throw MCPCommandError(message: "Fixed-cost billables require fixed_amount.")
            }
            if arguments["currency"] != nil || isCreate {
                billable.currency = optionalString(arguments, "currency") ?? billable.currency
            }
        }
    }
    
    // MARK: - Invoices
    
    private func listInvoices(_ arguments: [String: MCPJSONValue]) throws -> MCPJSONValue {
        var invoices = try fetch(Invoice.self)
        if let projectID = try optionalUUID(arguments, "project_id") {
            invoices = invoices.filter { $0.project?.id == projectID }
        }
        if let status = optionalString(arguments, "status") {
            invoices = invoices.filter { $0.status.rawValue == status }
        }
        if optionalBool(arguments, "past_due") == true {
            invoices = invoices.filter(\.isPastDue)
        }
        invoices.sort { ($0.issuedAt ?? $0.start) > ($1.issuedAt ?? $1.start) }
        return .array(invoices.map(encodeInvoice))
    }
    
    private func getInvoice(_ arguments: [String: MCPJSONValue]) throws -> MCPJSONValue {
        encodeInvoice(try invoice(id: try requiredUUID(arguments, "id")))
    }
    
    private func createInvoice(_ arguments: [String: MCPJSONValue]) throws -> MCPJSONValue {
        let project = try project(id: try requiredUUID(arguments, "project_id"))
        let billableIDs = try requiredUUIDArray(arguments, "billable_ids")
        let selected = try selectableBillables(ids: billableIDs, on: project, existingInvoice: nil)
        let invoice = Invoice(
            start: selected.map(\.start).min() ?? Date(),
            end: selected.map(\.end).max() ?? Date(),
            details: "",
            project: project
        )
        context.insert(invoice)
        project.invoices.append(invoice)
        try applyInvoiceSelection(invoice, project: project, selected: selected, arguments: arguments)
        invoice.markIssued()
        try save()
        return encodeInvoice(invoice)
    }
    
    private func updateInvoice(_ arguments: [String: MCPJSONValue]) throws -> MCPJSONValue {
        let invoice = try invoice(id: try requiredUUID(arguments, "id"))
        guard let project = invoice.project else {
            throw MCPCommandError(message: "Invoice is not attached to a project.")
        }
        if arguments["billable_ids"] != nil {
            let selected = try selectableBillables(
                ids: try requiredUUIDArray(arguments, "billable_ids"),
                on: project,
                existingInvoice: invoice
            )
            try applyInvoiceSelection(invoice, project: project, selected: selected, arguments: arguments)
        } else {
            try applyInvoiceMetadata(invoice, arguments: arguments)
        }
        try save()
        return encodeInvoice(invoice)
    }
    
    private func markInvoicePaid(_ arguments: [String: MCPJSONValue]) throws -> MCPJSONValue {
        let invoice = try invoice(id: try requiredUUID(arguments, "id"))
        invoice.markPaid()
        try save()
        return encodeInvoice(invoice)
    }
    
    private func markInvoiceUnpaid(_ arguments: [String: MCPJSONValue]) throws -> MCPJSONValue {
        let invoice = try invoice(id: try requiredUUID(arguments, "id"))
        invoice.markUnpaid()
        try save()
        return encodeInvoice(invoice)
    }
    
    private func deleteInvoice(_ arguments: [String: MCPJSONValue]) throws -> MCPJSONValue {
        let invoice = try invoice(id: try requiredUUID(arguments, "id"))
        let id = invoice.id
        let linked = Array(invoice.billables)
        for billable in linked {
            billable.invoice = nil
            billable.status = .new
        }
        invoice.billables.removeAll()
        if let project = invoice.project, let index = project.invoices.firstIndex(where: { $0.id == invoice.id }) {
            project.invoices.remove(at: index)
        }
        context.delete(invoice)
        try save()
        return .object(["deleted": .bool(true), "id": .string(id.uuidString)])
    }
    
    private func selectableBillables(ids: [UUID], on project: Project, existingInvoice: Invoice?) throws -> [Billable] {
        guard !ids.isEmpty else {
            throw MCPCommandError(message: "Select at least one billable.")
        }
        var selected: [Billable] = []
        for id in ids {
            guard let billable = project.billables.first(where: { $0.id == id }) else {
                throw MCPCommandError(message: "Billable \(id.uuidString) is not on this project.")
            }
            let isOpen = (billable.status ?? .new) == .new
            let belongsToInvoice = existingInvoice.map { invoice in
                invoice.billables.contains { $0.id == billable.id }
            } ?? false
            guard isOpen || belongsToInvoice else {
                throw MCPCommandError(message: "Billable \(id.uuidString) is not open on this project.")
            }
            selected.append(billable)
        }
        return selected
    }
    
    private func applyInvoiceSelection(_ invoice: Invoice, project: Project, selected: [Billable], arguments: [String: MCPJSONValue]) throws {
        for billable in invoice.billables where !selected.contains(where: { $0.id == billable.id }) {
            billable.invoice = nil
            billable.status = .new
        }
        invoice.billables.removeAll()
        invoice.start = selected.map(\.start).min() ?? invoice.start
        invoice.end = selected.map(\.end).max() ?? invoice.end
        for billable in selected {
            billable.invoice = invoice
            billable.status = .invoiced
            invoice.billables.append(billable)
        }
        try applyInvoiceMetadata(invoice, arguments: arguments)
        if invoice.status == .new {
            invoice.markIssued()
        }
    }
    
    private func applyInvoiceMetadata(_ invoice: Invoice, arguments: [String: MCPJSONValue]) throws {
        let settings = UserSettingsStore.shared(in: context)
        if let sequence = optionalInt(arguments, "sequence") {
            invoice.sequence = sequence
            if sequence >= settings.invoiceSequence {
                settings.invoiceSequence = sequence + 1
            }
        } else if invoice.sequence == nil {
            invoice.sequence = settings.nextInvoiceSequence()
        }
        if arguments["tax_id"] != nil {
            if arguments["tax_id"]?.isNull == true || optionalString(arguments, "tax_id")?.isEmpty == true {
                invoice.tax = nil
            } else if let taxID = try optionalUUID(arguments, "tax_id") {
                invoice.tax = try tax(id: taxID)
            }
        }
    }
    
    // MARK: - Rates and taxes
    
    private func listRates() throws -> MCPJSONValue {
        .array(try fetch(Rate.self).sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }.map(encodeRate))
    }
    
    private func createRate(_ arguments: [String: MCPJSONValue]) throws -> MCPJSONValue {
        let rate = Rate(
            name: try requiredNonEmptyString(arguments, "name"),
            amount: optionalInt(arguments, "amount") ?? 0,
            currency: optionalString(arguments, "currency") ?? "",
            timeInterval: try optionalEnum(arguments, "time_interval", as: Rate.TimeInterval.self) ?? .hour,
            timeUnit: optionalInt(arguments, "time_unit") ?? 1,
            project: .emptyProject
        )
        context.insert(rate)
        try save()
        return encodeRate(rate)
    }
    
    private func updateRate(_ arguments: [String: MCPJSONValue]) throws -> MCPJSONValue {
        let rate = try rate(id: try requiredUUID(arguments, "id"))
        if let name = optionalString(arguments, "name") {
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { throw MCPCommandError(message: "Rate name cannot be empty.") }
            rate.name = trimmed
        }
        if let amount = optionalInt(arguments, "amount") { rate.amount = amount }
        if arguments["currency"] != nil { rate.currency = optionalString(arguments, "currency") ?? "" }
        if let interval = try optionalEnum(arguments, "time_interval", as: Rate.TimeInterval.self) {
            rate.timeInterval = interval
        }
        if let unit = optionalInt(arguments, "time_unit") { rate.timeUnit = unit }
        try save()
        return encodeRate(rate)
    }
    
    private func deleteRate(_ arguments: [String: MCPJSONValue]) throws -> MCPJSONValue {
        let rate = try rate(id: try requiredUUID(arguments, "id"))
        let id = rate.id
        context.delete(rate)
        try save()
        return .object(["deleted": .bool(true), "id": .string(id.uuidString)])
    }
    
    private func listTaxes() throws -> MCPJSONValue {
        .array(try fetch(Tax.self).sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }.map(encodeTax))
    }
    
    private func createTax(_ arguments: [String: MCPJSONValue]) throws -> MCPJSONValue {
        let tax = Tax(
            name: try requiredNonEmptyString(arguments, "name"),
            rate: optionalDouble(arguments, "rate") ?? 0
        )
        context.insert(tax)
        try save()
        return encodeTax(tax)
    }
    
    private func updateTax(_ arguments: [String: MCPJSONValue]) throws -> MCPJSONValue {
        let tax = try tax(id: try requiredUUID(arguments, "id"))
        if let name = optionalString(arguments, "name") {
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { throw MCPCommandError(message: "Tax name cannot be empty.") }
            tax.name = trimmed
        }
        if let rate = optionalDouble(arguments, "rate") { tax.rate = rate }
        try save()
        return encodeTax(tax)
    }
    
    private func deleteTax(_ arguments: [String: MCPJSONValue]) throws -> MCPJSONValue {
        let tax = try tax(id: try requiredUUID(arguments, "id"))
        let id = tax.id
        context.delete(tax)
        try save()
        return .object(["deleted": .bool(true), "id": .string(id.uuidString)])
    }
    
    // MARK: - Settings
    
    private func getSettings() throws -> MCPJSONValue {
        encodeSettings(UserSettingsStore.shared(in: context))
    }
    
    private func updateSettings(_ arguments: [String: MCPJSONValue]) throws -> MCPJSONValue {
        let settings = UserSettingsStore.shared(in: context)
        if arguments["company_name"] != nil { settings.companyName = optionalString(arguments, "company_name") ?? "" }
        if arguments["address"] != nil { settings.address = optionalString(arguments, "address") ?? "" }
        if arguments["bank_details"] != nil { settings.bankDetails = optionalString(arguments, "bank_details") ?? "" }
        if let sequence = optionalInt(arguments, "invoice_sequence") {
            settings.invoiceSequence = max(sequence, 0)
        }
        try save()
        return encodeSettings(settings)
    }
    
    // MARK: - Encoding
    
    private func encodeClient(_ client: Client) -> MCPJSONValue {
        .object([
            "id": .string(client.id.uuidString),
            "name": .string(client.name),
            "details": .string(client.details),
            "address": .string(client.address),
            "status": .string(client.status.rawValue),
            "payment_terms_days": .number(Double(client.paymentTermsDays)),
            "timestamp": encodeDate(client.timestamp),
            "project_ids": .array(client.projects.map { .string($0.id.uuidString) }),
            "task_ids": .array(client.tasks.map { .string($0.id.uuidString) }),
        ])
    }
    
    private func encodeProject(_ project: Project) -> MCPJSONValue {
        .object([
            "id": .string(project.id.uuidString),
            "name": .string(project.name),
            "details": .string(project.details),
            "status": .string(project.status.rawValue),
            "client_id": encodeOptionalUUID(project.client?.id),
            "client_name": encodeOptionalString(project.client?.name),
            "start_date": encodeOptionalDate(project.startDate),
            "end_date": encodeOptionalDate(project.endDate),
            "timestamp": encodeDate(project.timestamp),
            "task_ids": .array(project.tasks.map { .string($0.id.uuidString) }),
            "billable_ids": .array(project.billables.map { .string($0.id.uuidString) }),
            "invoice_ids": .array(project.invoices.map { .string($0.id.uuidString) }),
        ])
    }
    
    private func encodeTask(_ task: Task) -> MCPJSONValue {
        .object([
            "id": .string(task.id.uuidString),
            "name": .string(task.name),
            "details": .string(task.details),
            "status": .string(task.status.rawValue),
            "priority": .string(task.priority.rawValue),
            "has_due_date": .bool(task.hasDueDate),
            "due_date": encodeOptionalDate(task.dueDate),
            "timestamp": encodeDate(task.timestamp),
            "client_id": encodeOptionalUUID(task.client?.id),
            "project_id": encodeOptionalUUID(task.project?.id),
        ])
    }
    
    private func encodeBillable(_ billable: Billable) -> MCPJSONValue {
        let helper = BillableHelper()
        return .object([
            "id": .string(billable.id.uuidString),
            "details": .string(billable.details),
            "kind": .string(billable.resolvedKind.rawValue),
            "status": .string((billable.status ?? .new).rawValue),
            "start": encodeDate(billable.start),
            "end": encodeDate(billable.end),
            "project_id": encodeOptionalUUID(billable.project?.id),
            "rate_id": encodeOptionalUUID(billable.rate?.id),
            "fixed_amount": .number(billable.fixedAmount),
            "currency": .string(billable.currency),
            "invoice_id": encodeOptionalUUID(billable.invoice?.id),
            "amount": .number(helper.amount(for: billable)),
            "formatted_amount": .string(helper.formattedAmount(for: billable)),
        ])
    }
    
    private func encodeInvoice(_ invoice: Invoice) -> MCPJSONValue {
        .object([
            "id": .string(invoice.id.uuidString),
            "sequence": invoice.sequence.map { .number(Double($0)) } ?? .null,
            "status": .string(invoice.status.rawValue),
            "project_id": encodeOptionalUUID(invoice.project?.id),
            "start": encodeDate(invoice.start),
            "end": encodeDate(invoice.end),
            "issued_at": encodeOptionalDate(invoice.issuedAt),
            "paid_at": encodeOptionalDate(invoice.paidAt),
            "due_date": encodeOptionalDate(invoice.dueDate),
            "past_due": .bool(invoice.isPastDue),
            "tax_id": encodeOptionalUUID(invoice.tax?.id),
            "billable_ids": .array(invoice.billables.map { .string($0.id.uuidString) }),
        ])
    }
    
    private func encodeRate(_ rate: Rate) -> MCPJSONValue {
        .object([
            "id": .string(rate.id.uuidString),
            "name": .string(rate.name),
            "amount": .number(Double(rate.amount)),
            "currency": .string(rate.currency),
            "time_interval": .string(rate.timeInterval.rawValue),
            "time_unit": .number(Double(rate.timeUnit)),
        ])
    }
    
    private func encodeTax(_ tax: Tax) -> MCPJSONValue {
        .object([
            "id": .string(tax.id.uuidString),
            "name": .string(tax.name),
            "rate": .number(tax.rate),
        ])
    }
    
    private func encodeSettings(_ settings: UserSettings) -> MCPJSONValue {
        .object([
            "company_name": .string(settings.companyName),
            "address": .string(settings.address),
            "bank_details": .string(settings.bankDetails),
            "invoice_sequence": .number(Double(settings.invoiceSequence)),
            "has_logo": .bool(settings.hasLogo),
        ])
    }
    
    private func encodeDate(_ date: Date) -> MCPJSONValue {
        .string(isoFormatter.string(from: date))
    }
    
    private func encodeOptionalDate(_ date: Date?) -> MCPJSONValue {
        date.map(encodeDate) ?? .null
    }
    
    private func encodeOptionalUUID(_ id: UUID?) -> MCPJSONValue {
        id.map { .string($0.uuidString) } ?? .null
    }
    
    private func encodeOptionalString(_ value: String?) -> MCPJSONValue {
        value.map { .string($0) } ?? .null
    }
    
    // MARK: - Lookup
    
    private func fetch<T: PersistentModel>(_ type: T.Type) throws -> [T] {
        try context.fetch(FetchDescriptor<T>())
    }
    
    private func client(id: UUID) throws -> Client {
        guard let match = try fetch(Client.self).first(where: { $0.id == id }) else {
            throw MCPCommandError(message: "No client with id \(id.uuidString).")
        }
        return match
    }
    
    private func project(id: UUID) throws -> Project {
        guard let match = try fetch(Project.self).first(where: { $0.id == id }) else {
            throw MCPCommandError(message: "No project with id \(id.uuidString).")
        }
        return match
    }
    
    private func task(id: UUID) throws -> Task {
        guard let match = try fetch(Task.self).first(where: { $0.id == id }) else {
            throw MCPCommandError(message: "No task with id \(id.uuidString).")
        }
        return match
    }
    
    private func billable(id: UUID) throws -> Billable {
        guard let match = try fetch(Billable.self).first(where: { $0.id == id }) else {
            throw MCPCommandError(message: "No billable with id \(id.uuidString).")
        }
        return match
    }
    
    private func invoice(id: UUID) throws -> Invoice {
        guard let match = try fetch(Invoice.self).first(where: { $0.id == id }) else {
            throw MCPCommandError(message: "No invoice with id \(id.uuidString).")
        }
        return match
    }
    
    private func rate(id: UUID) throws -> Rate {
        guard let match = try fetch(Rate.self).first(where: { $0.id == id }) else {
            throw MCPCommandError(message: "No rate with id \(id.uuidString).")
        }
        return match
    }
    
    private func tax(id: UUID) throws -> Tax {
        guard let match = try fetch(Tax.self).first(where: { $0.id == id }) else {
            throw MCPCommandError(message: "No tax with id \(id.uuidString).")
        }
        return match
    }
    
    private func save() throws {
        try context.save()
    }
    
    // MARK: - Arguments
    
    private func requiredNonEmptyString(_ arguments: [String: MCPJSONValue], _ key: String) throws -> String {
        guard let value = optionalString(arguments, key)?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else {
            throw MCPCommandError(message: "Missing required argument '\(key)'.")
        }
        return value
    }
    
    private func optionalString(_ arguments: [String: MCPJSONValue], _ key: String) -> String? {
        guard let value = arguments[key], !value.isNull else { return nil }
        if let string = value.stringValue { return string }
        if let int = value.intValue { return String(int) }
        if let double = value.doubleValue { return String(double) }
        return nil
    }
    
    private func requiredUUID(_ arguments: [String: MCPJSONValue], _ key: String) throws -> UUID {
        guard let id = try optionalUUID(arguments, key) else {
            throw MCPCommandError(message: "Missing required argument '\(key)'.")
        }
        return id
    }
    
    private func optionalUUID(_ arguments: [String: MCPJSONValue], _ key: String) throws -> UUID? {
        guard let raw = optionalString(arguments, key), !raw.isEmpty else { return nil }
        guard let id = UUID(uuidString: raw) else {
            throw MCPCommandError(message: "Argument '\(key)' must be a UUID.")
        }
        return id
    }
    
    private func requiredUUIDArray(_ arguments: [String: MCPJSONValue], _ key: String) throws -> [UUID] {
        guard let values = arguments[key]?.arrayValue else {
            throw MCPCommandError(message: "Missing required argument '\(key)'.")
        }
        return try values.map { value in
            guard let raw = value.stringValue, let id = UUID(uuidString: raw) else {
                throw MCPCommandError(message: "Argument '\(key)' must be an array of UUIDs.")
            }
            return id
        }
    }
    
    private func optionalInt(_ arguments: [String: MCPJSONValue], _ key: String) -> Int? {
        arguments[key]?.intValue
    }
    
    private func optionalDouble(_ arguments: [String: MCPJSONValue], _ key: String) -> Double? {
        arguments[key]?.doubleValue
    }
    
    private func optionalBool(_ arguments: [String: MCPJSONValue], _ key: String) -> Bool? {
        if let value = arguments[key]?.boolValue { return value }
        if let raw = arguments[key]?.stringValue {
            switch raw.lowercased() {
            case "true", "yes", "1": return true
            case "false", "no", "0": return false
            default: return nil
            }
        }
        return nil
    }
    
    private func optionalEnum<T: RawRepresentable>(_ arguments: [String: MCPJSONValue], _ key: String, as type: T.Type) throws -> T? where T.RawValue == String {
        guard let raw = optionalString(arguments, key) else { return nil }
        guard let value = T(rawValue: raw) else {
            throw MCPCommandError(message: "Argument '\(key)' has an invalid value '\(raw)'.")
        }
        return value
    }
    
    private func optionalDate(_ arguments: [String: MCPJSONValue], _ key: String) throws -> Date? {
        guard let value = arguments[key], !value.isNull else { return nil }
        if let raw = value.stringValue {
            if let date = isoFormatter.date(from: raw) ?? isoFormatterNoFraction.date(from: raw) {
                return date
            }
            let day = DateFormatter()
            day.calendar = Calendar(identifier: .gregorian)
            day.locale = Locale(identifier: "en_US_POSIX")
            day.timeZone = TimeZone.current
            day.dateFormat = "yyyy-MM-dd"
            if let date = day.date(from: raw) {
                return date
            }
            throw MCPCommandError(message: "Argument '\(key)' must be an ISO-8601 date.")
        }
        if let timestamp = value.doubleValue {
            return Date(timeIntervalSince1970: timestamp)
        }
        throw MCPCommandError(message: "Argument '\(key)' must be an ISO-8601 date.")
    }
}

#endif
