import SwiftUI
import FinanceCore

/// Manage PAN holders and groups such as "Family".
struct ProfilesView: View {
    @Environment(AppModel.self) private var model
    @State private var newName = ""
    @State private var newPAN = ""
    @State private var newGroupName = ""
    @State private var groupMembers: Set<UUID> = []
    @State private var confirmDelete: Profile?

    var body: some View {
        Form {
            Section("PAN holders") {
                ForEach(model.portfolio.profiles) { p in
                    ProfileRow(profile: p, onDelete: { confirmDelete = p })
                }
                HStack {
                    TextField("Name", text: $newName)
                    TextField("PAN", text: $newPAN)
                        .font(.body.monospaced())
                        .onChange(of: newPAN) { newPAN = String(newPAN.uppercased().prefix(10)) }
                    Button("Add") {
                        model.update { _ = $0.addProfile(name: newName.trimmingCharacters(in: .whitespaces), pan: newPAN) }
                        newName = ""; newPAN = ""
                    }
                    .disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty || !Profile.isValidPAN(newPAN) || model.portfolio.profile(pan: newPAN) != nil)
                }
                if !newPAN.isEmpty && !Profile.isValidPAN(newPAN) {
                    Text("A PAN looks like ABCDE1234F.").font(.caption).foregroundStyle(.secondary)
                }
            }

            Section("Groups") {
                ForEach(model.portfolio.groups) { g in
                    HStack {
                        Image(systemName: "person.2.fill").foregroundStyle(.tint)
                        Text(g.name).font(.headline)
                        Text(g.profileIDs.compactMap { model.portfolio.profile(id: $0)?.name }.joined(separator: ", ")).foregroundStyle(.secondary)
                        Spacer()
                        Button(role: .destructive) {
                            model.update { $0.groups.removeAll { $0.id == g.id } }
                            if model.scope == .group(g.id) { model.scope = .all }
                        } label: { Image(systemName: "trash") }
                        .buttonStyle(.borderless)
                    }
                }
                TextField("New group name (e.g. Family)", text: $newGroupName)
                ForEach(model.portfolio.profiles) { p in
                    Toggle(p.name, isOn: Binding(get: { groupMembers.contains(p.id) }, set: { if $0 { groupMembers.insert(p.id) } else { groupMembers.remove(p.id) } }))
                }
                Button("Create group") {
                    model.update { $0.groups.append(ProfileGroup(name: newGroupName, profileIDs: Array(groupMembers))) }
                    newGroupName = ""; groupMembers = []
                }
                .disabled(newGroupName.isEmpty || groupMembers.count < 1)
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Profiles & PANs")
        .confirmationDialog("Delete \(confirmDelete?.name ?? "")?", isPresented: Binding(get: { confirmDelete != nil }, set: { if !$0 { confirmDelete = nil } }), presenting: confirmDelete) { p in
            Button("Delete profile and all its holdings", role: .destructive) {
                model.update { $0.deleteProfile(id: p.id) }
                model.scope = .all
            }
        } message: { _ in
            Text("This removes the PAN's holdings from every check-in. It can't be undone.")
        }
    }
}

private struct ProfileRow: View {
    @Environment(AppModel.self) private var model
    let profile: Profile
    var onDelete: () -> Void
    @State private var name = ""

    var body: some View {
        HStack {
            Circle().fill(Theme.color(profile.colorIndex + 3)).frame(width: 12, height: 12)
            TextField("Name", text: $name)
                .textFieldStyle(.plain)
                .font(.headline)
                .onSubmit {
                    var p = profile; p.name = name
                    model.update { portfolio in
                        if let i = portfolio.profiles.firstIndex(where: { $0.id == p.id }) { portfolio.profiles[i] = p }
                    }
                }
            Text(profile.maskedPAN).font(.body.monospaced()).foregroundStyle(.secondary)
            Spacer()
            if let latest = model.portfolio.latestCheckIn {
                Text(INRFormat.compact(latest.total(in: [profile.id]))).monospacedDigit()
            }
            Button(role: .destructive, action: onDelete) { Image(systemName: "trash") }.buttonStyle(.borderless)
        }
        .onAppear { name = profile.name }
    }
}
