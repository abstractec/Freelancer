# Freelancer

Freelancer is a small SwiftUI app for tracking freelance work: clients, projects, tasks, billable time, and invoices.

You must accept full responsibility for using this software to manage finances. This is a research project, not a production-ready product. It does not replace accounting software, and it does not file taxes or send invoices for you.

## What you can do

- Keep a sidebar of clients, with projects nested under each client.
- Track tasks for a client or a project, and see every task in one list.
- Record billables on a project as either time (a rate plus a start and end) or a fixed cost (an amount, currency, and a start and end).
- Build an invoice by choosing open billables and an optional tax. Payment terms on the client set the due date, and past-due invoices are marked in the sidebar.
- Open **Reports** to see money over time, with a separate chart for each currency. Filter by duration and show the chart by day, week, or month. Totals are invoiced billable amounts before tax, dated by when the work started, and split into invoiced and paid.
- Export an invoice to PDF. The page uses your company name, address, logo, and bank details, plus the client address.
- On the Mac, let Cursor or Claude read and write this data through MCP while the app is open.

On the Mac, company details, rates, taxes, and MCP live in **Settings** (the app’s Settings window). On iPhone and iPad, open **Settings** from the gear in the sidebar.

## Requirements

- Xcode 16 or later to build the app. The Mac MCP helper needs Xcode 26.2 or later.
- macOS 14 or later, or iOS 17 or later. The MCP helper itself requires macOS 15.
- A free Apple ID is enough to run it locally

Open `Freelancer.xcodeproj`, select the **Freelancer** scheme, choose My Mac or an iOS destination, and run.

The same target builds for macOS, iPhone, and iPad. The bundle identifier is `com.abstractec.Freelancer`. MCP is compiled and embedded only in Mac builds.

## Data storage

The app stores everything in a **local SwiftData** database on that device. A free Personal Team cannot enable iCloud, so sync between a Mac and an iPhone is off unless you turn it on as below.

Company settings and the invoice logo are part of that store (`UserSettings`).

### Turning on Mac and iOS sync

CloudKit sync needs a **paid Apple Developer Program** membership. Then:

1. In Xcode, under Signing & Capabilities, add **iCloud** with **CloudKit**, using the container `iCloud.com.abstractec.Freelancer`.
2. Add the matching CloudKit entitlement keys to `Freelancer/Freelancer.entitlements` and `Freelancer/Freelancer-iOS.entitlements`.
3. Set `cloudKitSyncEnabled = true` in `Freelancer/FreelancerApp.swift`.
4. Sign in with the same Apple ID on each device and leave the app running long enough for the first sync.

If the CloudKit store cannot be opened, the app falls back to the local store and prints the error.

## MCP on the Mac

MCP is Mac-only. The iPhone and iPad apps do not start a server and do not ship the helper.

1. Run the Mac app and leave it open.
2. Open **Settings** and confirm **Enable MCP server** is on.
3. Click **Copy Cursor config** and paste it into your Cursor MCP settings.
4. Ask the agent to list clients, add a task, or draft an invoice.

The helper is embedded at `Freelancer.app/Contents/MacOS/FreelancerMCP`. Cursor or Claude launches that helper over stdio. The helper talks to the running Mac app; it does not open the SwiftData store itself. If the app is closed or MCP is turned off, tools return an error asking you to open Freelancer on this Mac.
