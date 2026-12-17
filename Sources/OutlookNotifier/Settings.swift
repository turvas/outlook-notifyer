import AppKit
import SwiftUI

// MARK: - Settings window (Microsoft Graph IDs for New Outlook mode)

struct SettingsView: View {
    let onSave: (_ idsChanged: Bool) -> Void
    let onCancel: () -> Void

    @State private var clientID = UserDefaults.standard.string(forKey: "GraphClientID") ?? builtInGraphClientID
    @State private var tenantID = UserDefaults.standard.string(forKey: "GraphTenantID") ?? builtInGraphTenantID

    private var trimmedClientID: String { clientID.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var trimmedTenantID: String { tenantID.trimmingCharacters(in: .whitespacesAndNewlines) }
    // Empty client ID falls back to the built-in one (if any); otherwise it must be a GUID.
    private var clientIDValid: Bool { trimmedClientID.isEmpty || UUID(uuidString: trimmedClientID) != nil }
    private var tenantIDValid: Bool { !trimmedTenantID.isEmpty && !trimmedTenantID.contains(" ") }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Microsoft 365 (New Outlook)").font(.headline)
            Text("Used only when Outlook runs in New Outlook mode. Get these IDs from your IT admin's app registration in Microsoft Entra.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)

            Form {
                TextField("Application (client) ID:", text: $clientID, prompt: Text("00000000-0000-0000-0000-000000000000"))
                TextField("Directory (tenant) ID:", text: $tenantID, prompt: Text("organizations"))
            }
            .textFieldStyle(.roundedBorder)

            if !clientIDValid { Text("Client ID must be a GUID.").foregroundStyle(.red).font(.callout) }
            if !tenantIDValid { Text("Tenant ID must be a GUID, a domain like contoso.com, or \"organizations\".").foregroundStyle(.red).font(.callout) }

            GroupBox("For the admin's app registration") {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Platform: Public client/native (mobile & desktop)")
                    Text("Redirect URI: \(graphRedirectURI)")
                    Text("Delegated permission: Microsoft Graph → Calendars.ReadWrite")
                }
                .font(.callout).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(4)
            }

            Text("Changing the IDs signs you out of Microsoft 365.").font(.footnote).foregroundStyle(.secondary)

            HStack {
                Spacer()
                Button("Cancel", action: onCancel).keyboardShortcut(.cancelAction)
                Button("Save") {
                    let oldClient = graphClientID, oldTenant = graphTenantID
                    if trimmedClientID.isEmpty { UserDefaults.standard.removeObject(forKey: "GraphClientID") }
                    else { UserDefaults.standard.set(trimmedClientID, forKey: "GraphClientID") }
                    UserDefaults.standard.set(trimmedTenantID, forKey: "GraphTenantID")
                    // A saved login belongs to the old app registration / tenant
                    onSave(graphClientID != oldClient || graphTenantID != oldTenant)
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!clientIDValid || !tenantIDValid)
            }
        }
        .padding(20)
        .frame(width: 480)
    }
}
