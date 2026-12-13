import SwiftUI
import LCARSControls

// MARK: - Profiles manager sheet

struct LCARSProfilesView: View {
    @EnvironmentObject private var model: TerminalSessionModel
    @EnvironmentObject private var profiles: ProfileStore
    @Environment(\.dismiss) private var dismiss

    @State private var selectedID: UUID?
    @State private var draft: TerminalProfile?
    @State private var confirmDelete = false
    @State private var dirty = false

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().background(LCARS.dim)
            HStack(spacing: 0) {
                profileList
                    .frame(width: 220)
                Divider().background(LCARS.dim)
                editorPane
            }
        }
        .frame(width: 720, height: 520)
        .background(LCARS.panel)
        .preferredColorScheme(.dark)
        .onAppear {
            if selectedID == nil {
                let preferred = model.selectedProfileID
                selectedID = profiles.profile(id: preferred) != nil
                    ? preferred
                    : profiles.defaultProfileID
            }
            loadDraft(commitCurrent: false)
        }
        .onChange(of: selectedID) { _ in
            // Save prior draft (still held in `draft`) before loading the new selection.
            commitDraft()
            if let id = selectedID, let profile = profiles.profile(id: id) {
                draft = profile
                dirty = false
            } else {
                draft = nil
                dirty = false
            }
        }
        .alert("Delete profile?", isPresented: $confirmDelete) {
            Button("Cancel", role: .cancel) {}
            Button("Delete", role: .destructive) {
                performDelete()
            }
        } message: {
            Text("This removes the profile from the library. Running sessions keep their launch snapshot until restarted.")
        }
    }

    private var header: some View {
        HStack {
            Text("PROFILES")
                .font(.system(size: 16, weight: .bold, design: .rounded))
                .tracking(1.2)
                .foregroundStyle(LCARSColors.orange)
            if dirty {
                Text("• UNSAVED")
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .foregroundStyle(LCARS.alertYellow)
            }
            Spacer()
            Button("NEW TAB") {
                commitDraft()
                if let id = selectedID, profiles.profile(id: id) != nil {
                    model.selectedProfileID = id
                    model.newTab(profileID: id)
                }
                dismiss()
            }
            .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.cyan))
            .help("Open a new tab with the selected profile")

            Button("CLOSE") {
                commitDraft()
                model.reconcileProfiles()
                dismiss()
            }
            .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.orange))
            .keyboardShortcut(.cancelAction)
        }
        .padding(16)
    }

    private var profileList: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("LIBRARY")
                .font(.system(size: 10, weight: .bold, design: .rounded))
                .tracking(1)
                .foregroundStyle(LCARS.dim)
                .padding(.horizontal, 12)

            List(selection: $selectedID) {
                ForEach(profiles.profiles) { profile in
                    HStack(spacing: 8) {
                        Circle()
                            .fill(profile.accentColor)
                            .frame(width: 10, height: 10)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(profile.displayName.uppercased())
                                .font(.system(size: 11, weight: .bold, design: .rounded))
                                .foregroundStyle(selectedID == profile.id ? .black : LCARSColors.amber)
                            Text(shellSummary(profile))
                                .font(.system(size: 9, design: .monospaced))
                                .foregroundStyle(selectedID == profile.id ? .black.opacity(0.7) : LCARS.dim)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 0)
                        if profile.id == profiles.defaultProfileID {
                            Text("★")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(selectedID == profile.id ? .black : LCARSColors.orange)
                        }
                    }
                    .padding(.vertical, 4)
                    .tag(profile.id)
                    .listRowBackground(
                        (selectedID == profile.id ? profile.accentColor : Color.clear)
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                    )
                }
                .onMove(perform: profiles.moveProfiles)
            }
            .listStyle(.sidebar)
            .scrollContentBackground(.hidden)

            HStack(spacing: 6) {
                Button("ADD") {
                    commitDraft()
                    let created = profiles.addProfile(basedOn: draft)
                    selectedID = created.id
                    loadDraft(commitCurrent: false)
                }
                .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.orange))

                Button("DUP") {
                    commitDraft()
                    if let draft {
                        let created = profiles.addProfile(basedOn: draft)
                        selectedID = created.id
                        loadDraft(commitCurrent: false)
                    }
                }
                .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.amber))
                .disabled(draft == nil)

                Button("DEL") {
                    confirmDelete = true
                }
                .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.salmon))
                .disabled(profiles.profiles.count <= 1)
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 12)
        }
        .padding(.top, 8)
        .background(LCARS.black)
    }

    private var editorPane: some View {
        Group {
            if let binding = draftBinding {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        editorFields(binding)
                        actionRow(binding.wrappedValue)
                    }
                    .padding(20)
                }
            } else {
                Text("Select a profile")
                    .foregroundStyle(LCARS.dim)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(LCARS.panel)
    }

    private var draftBinding: Binding<TerminalProfile>? {
        guard draft != nil else { return nil }
        return Binding(
            get: { draft! },
            set: {
                draft = $0
                dirty = true
            }
        )
    }

    private func editorFields(_ profile: Binding<TerminalProfile>) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            labeled("NAME") {
                TextField("Profile name", text: profile.name)
                    .textFieldStyle(.roundedBorder)
            }

            labeled("SHELL") {
                HStack {
                    TextField("$SHELL or path", text: profile.shellPath)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12, design: .monospaced))
                    Menu {
                        Button("System $SHELL") { profile.wrappedValue.shellPath = ""; dirty = true }
                        Button("/bin/zsh") { profile.wrappedValue.shellPath = "/bin/zsh"; dirty = true }
                        Button("/bin/bash") { profile.wrappedValue.shellPath = "/bin/bash"; dirty = true }
                        Button("/bin/sh") { profile.wrappedValue.shellPath = "/bin/sh"; dirty = true }
                        if FileManager.default.isExecutableFile(atPath: "/opt/homebrew/bin/fish") {
                            Button("/opt/homebrew/bin/fish") {
                                profile.wrappedValue.shellPath = "/opt/homebrew/bin/fish"
                                dirty = true
                            }
                        }
                        if FileManager.default.isExecutableFile(atPath: "/usr/local/bin/fish") {
                            Button("/usr/local/bin/fish") {
                                profile.wrappedValue.shellPath = "/usr/local/bin/fish"
                                dirty = true
                            }
                        }
                    } label: {
                        Text("PRESETS")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(LCARSColors.blue, in: Capsule())
                    }
                }
            }

            labeled("DIRECTORY") {
                HStack {
                    TextField("~ or absolute path", text: profile.workingDirectory)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12, design: .monospaced))
                    Button("HOME") {
                        profile.wrappedValue.workingDirectory = ""
                        dirty = true
                    }
                    .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.cyan))
                }
            }

            HStack(spacing: 24) {
                labeled("LOGIN SHELL") {
                    Toggle("", isOn: profile.loginShell)
                        .toggleStyle(.switch)
                        .labelsHidden()
                }
                .frame(maxWidth: 180, alignment: .leading)

                labeled("FONT") {
                    HStack {
                        Slider(
                            value: Binding(
                                get: { profile.wrappedValue.fontSize },
                                set: {
                                    profile.wrappedValue.fontSize = $0
                                    dirty = true
                                }
                            ),
                            in: 0...28,
                            step: 1
                        )
                        .frame(maxWidth: 160)
                        Text(profile.wrappedValue.fontSize > 0
                             ? "\(Int(profile.wrappedValue.fontSize)) pt"
                             : "DEFAULT")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(LCARSColors.amber)
                            .frame(width: 64, alignment: .trailing)
                    }
                }
            }

            labeled("COLOR") {
                HStack(spacing: 6) {
                    ForEach(Array(LCARS.sidebarColors.enumerated()), id: \.offset) { index, color in
                        Button {
                            profile.wrappedValue.colorIndex = index
                            dirty = true
                        } label: {
                            Circle()
                                .fill(color)
                                .frame(width: 18, height: 18)
                                .overlay(
                                    Circle()
                                        .stroke(Color.white.opacity(profile.wrappedValue.colorIndex == index ? 0.9 : 0), lineWidth: 2)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            labeled("STARTUP") {
                TextField("Optional command after launch", text: profile.startupCommand)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12, design: .monospaced))
            }

            labeled("ENV VARS") {
                VStack(alignment: .leading, spacing: 4) {
                    Text("One KEY=value per line")
                        .font(.system(size: 10))
                        .foregroundStyle(LCARS.dim)
                    TextEditor(text: profile.environmentText)
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(LCARSColors.amber)
                        .scrollContentBackground(.hidden)
                        .padding(8)
                        .frame(minHeight: 90, maxHeight: 140)
                        .background(LCARS.black)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .stroke(LCARS.dim.opacity(0.5), lineWidth: 1)
                        )
                }
            }
        }
    }

    private func actionRow(_ profile: TerminalProfile) -> some View {
        HStack(spacing: 8) {
            Button("SAVE") {
                commitDraft()
            }
            .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.orange))
            .disabled(!dirty)

            Button(profiles.defaultProfileID == profile.id ? "DEFAULT ★" : "MAKE DEFAULT") {
                commitDraft()
                profiles.setDefaultProfile(id: profile.id)
                model.selectedProfileID = profile.id
            }
            .buttonStyle(LCARSToolbarButtonStyle(
                color: profiles.defaultProfileID == profile.id ? LCARSColors.purple : LCARSColors.lavender
            ))

            Button("USE FOR NEW TABS") {
                commitDraft()
                model.selectedProfileID = profile.id
                model.statusMessage = "PROFILE \(profile.shortLabel) — ARMED"
            }
            .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.cyan))

            Spacer()

            Text(summaryLine(profile))
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(LCARS.dim)
                .lineLimit(1)
        }
        .padding(.top, 4)
    }

    private func labeled<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 10, weight: .bold, design: .rounded))
                .tracking(0.8)
                .foregroundStyle(LCARSColors.peach)
            content()
        }
    }

    private func shellSummary(_ profile: TerminalProfile) -> String {
        let shell = profile.shellPath.isEmpty ? "$SHELL" : (profile.shellPath as NSString).lastPathComponent
        let login = profile.loginShell ? "login" : "interactive"
        return "\(shell) · \(login)"
    }

    private func summaryLine(_ profile: TerminalProfile) -> String {
        let shell = (profile.resolvedShell as NSString).lastPathComponent
        let dir = profile.workingDirectory.isEmpty ? "~" : profile.workingDirectory
        return "\(shell) @ \(dir)"
    }

    private func loadDraft(commitCurrent: Bool) {
        if commitCurrent {
            commitDraft()
        }
        if let id = selectedID, let profile = profiles.profile(id: id) {
            draft = profile
            dirty = false
        } else if let first = profiles.profiles.first {
            selectedID = first.id
            draft = first
            dirty = false
        } else {
            draft = nil
            dirty = false
        }
    }

    private func commitDraft() {
        guard let draft else { return }
        profiles.updateProfile(draft)
        self.draft = profiles.profile(id: draft.id)
        dirty = false
    }

    private func performDelete() {
        guard let id = selectedID else { return }
        commitDraft()
        guard let fallback = profiles.deleteProfile(id: id) else { return }
        if model.selectedProfileID == id {
            model.selectedProfileID = fallback
        }
        model.reconcileProfiles()
        selectedID = fallback
        loadDraft(commitCurrent: false)
    }
}

// MARK: - Compact profile menu (sidebar / tab bar)

struct ProfilePickerMenu: View {
    @EnvironmentObject private var model: TerminalSessionModel
    @EnvironmentObject private var profiles: ProfileStore
    @Environment(\.lcarsMetrics) private var metrics

    var body: some View {
        Menu {
            ForEach(profiles.profiles) { profile in
                Button {
                    model.selectedProfileID = profile.id
                    model.statusMessage = "PROFILE \(profile.shortLabel) — ARMED"
                } label: {
                    HStack {
                        Text(profile.displayName)
                        if profile.id == model.selectedProfileID {
                            Text("✓")
                        }
                        if profile.id == profiles.defaultProfileID {
                            Text("(default)")
                        }
                    }
                }
            }
            Divider()
            Button("New Tab with Selected…") {
                model.newTab()
            }
            Button("Manage Profiles…") {
                model.showProfiles = true
            }
        } label: {
            Text(model.selectedProfile.shortLabel)
                .font(metrics.font(9, weight: .bold))
                .tracking(0.5)
                .foregroundStyle(.black)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.vertical, metrics.scaled(5))
                .padding(.horizontal, metrics.scaled(8))
                .background(model.selectedProfile.accentColor)
                .clipShape(Capsule())
        }
        .menuStyle(.borderlessButton)
        .help("Profile for new tabs")
    }
}
