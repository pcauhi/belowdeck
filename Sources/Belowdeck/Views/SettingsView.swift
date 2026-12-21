import AppKit
import BelowdeckCore
import ServiceManagement
import SwiftUI

enum SettingsPane: String, CaseIterable, Identifiable {
    case general, machines, checks, actions, about
    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: return "General"
        case .machines: return "Machines"
        case .checks: return "Checks"
        case .actions: return "Actions"
        case .about: return "About"
        }
    }

    /// Each pane's height, so the window fits its content without scrolling (macOS animates between them).
    var height: CGFloat {
        switch self {
        case .general: return 640
        case .machines: return 560
        case .checks: return 600
        case .actions: return 600
        case .about: return 620
        }
    }

    var symbol: String {
        switch self {
        case .general: return "gearshape"
        case .machines: return "desktopcomputer"
        case .checks: return "waveform.path.ecg"
        case .actions: return "lock.shield"
        case .about: return "info.circle"
        }
    }
}

/// config.json as the Settings window edits it. Every change is written straight back to the file (after one
/// backup per session), and the Store picks it up at once. Hand edits show up here the same way.
@MainActor
final class SettingsModel: ObservableObject {
    static let shared = SettingsModel()

    @Published private(set) var doc: ConfigDocument = .starter
    @Published private(set) var config = Config()
    @Published var error: String?
    @Published var notice: String?
    @Published var selectedMachine: String?
    @Published var pane: SettingsPane = Preferences.settingsPane {
        didSet { Preferences.settingsPane = pane }
    }
    private var backedUp = false

    var url: URL { Store.configURL }
    var isDemo: Bool { Store.shared.isDemo }

    func reload() {
        if isDemo {
            if doc == .starter { doc = Self.demoDocument(); config = (try? doc.config()) ?? Demo.config }
            return
        }
        do {
            doc = try ConfigFile.read(url)
            config = try doc.config()
            error = nil
        } catch {
            self.error = "config.json can't be read: \(Store.describe(error)). Fix it in a text editor; Settings will pick it up."
        }
        if selectedMachine == nil || !config.machines.contains(where: { $0.id == selectedMachine }) {
            selectedMachine = config.machines.first?.id
        }
    }

    /// Applies one change and saves it.
    func edit(_ change: (inout ConfigDocument) throws -> Void) {
        var next = doc
        do {
            try change(&next)
            let newConfig = try next.config()
            if !isDemo {
                if let backup = try ConfigFile.write(next, to: url, backup: &backedUp) {
                    notice = "Saved. The file as it was is kept as \(backup.lastPathComponent)."
                }
                Store.shared.reloadConfigNow()
            }
            doc = next
            config = newConfig
            error = nil
        } catch {
            self.error = "Not saved: \(Store.describe(error))"
        }
    }

    func machine(_ id: String?) -> Config.Machine? { config.machines.first { $0.id == id } }

    func updateMachine(_ id: String, _ change: @escaping (inout Config.Machine) -> Void) {
        edit { try $0.updateMachine(id: id, change) }
    }

    private static func demoDocument() -> ConfigDocument {
        let data = (try? JSONEncoder().encode(Demo.config)) ?? Data("{}".utf8)
        return (try? ConfigDocument(data: data)) ?? .starter
    }
}

/// The Settings window: a toolbar of panes, as in the system's own apps.
struct SettingsView: View {
    @ObservedObject private var model = SettingsModel.shared

    var body: some View {
        TabView(selection: $model.pane) {
            ForEach(SettingsPane.allCases) { pane in
                content(pane)
                    .frame(width: 640, height: pane.height)
                    .tabItem { Label(pane.title, systemImage: pane.symbol) }
                    .tag(pane)
            }
        }
        .onAppear { model.reload() }
        .onReceive(Store.shared.$config) { _ in model.reload() }
        .task(id: model.pane) {
            // AppKit focuses the pane's first text field and selects its text; a settings pane opens with nothing
            // focused, so a stray keystroke can't rename a check.
            try? await Task.sleep(for: .milliseconds(80))
            NSApp.windows.first { $0.identifier?.rawValue.hasPrefix("com_apple_SwiftUI_Settings") == true }?
                .makeFirstResponder(nil)
        }
    }

    @ViewBuilder private func content(_ pane: SettingsPane) -> some View {
        switch pane {
        case .general: GeneralPane()
        case .machines: MachinesPane()
        case .checks: ChecksPane()
        case .actions: ActionsPane()
        case .about: AboutPane()
        }
    }
}

/// Error or saved note at the foot of a pane.
private struct SaveStatus: View {
    @ObservedObject private var model = SettingsModel.shared

    var body: some View {
        if let e = model.error {
            Label(e, systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else if model.isDemo {
            Label("Demo mode: changes here are not saved.", systemImage: "info.circle")
                .font(.callout).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else if let n = model.notice {
            Label(n, systemImage: "checkmark.circle")
                .font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

// MARK: - General

private struct GeneralPane: View {
    @ObservedObject private var model = SettingsModel.shared
    @StateObject private var login = LoginItem()
    @State private var dock = Preferences.showInDock
    @State private var shortcut = Preferences.dashboardShortcut

    var body: some View {
        Form {
            Section {
                Toggle("Open at login", isOn: Binding(get: { login.isOn }, set: { login.set($0) }))
                    .disabled(login.status == .notFound)
                if let note = loginNote {
                    HStack(alignment: .firstTextBaseline) {
                        Text(note).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        Spacer()
                        if login.status == .requiresApproval {
                            Button("Open Login Items…") { login.openSystemSettings() }
                        }
                    }
                }
                Toggle("Show in Dock", isOn: $dock)
                    .onChange(of: dock) { Preferences.showInDock = dock }
            } footer: {
                Text("Belowdeck always stays in the menu bar. In the Dock it can also be switched to with ⌘Tab.")
                    .font(.callout).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            Section("Refresh") {
                Picker("While the panel or dashboard is open", selection: pollBinding(\.open) { v in model.edit { $0.setPoll(open: v) } }) {
                    ForEach([2.0, 5, 10, 15, 30], id: \.self) { Text(seconds($0)).tag($0) }
                }
                Picker("In the background", selection: pollBinding(\.closed) { v in model.edit { $0.setPoll(closed: v) } }) {
                    ForEach([15.0, 30, 60, 120, 300], id: \.self) { Text(seconds($0)).tag($0) }
                }
            }

            Section {
                Picker("Open the dashboard from anywhere", selection: $shortcut) {
                    ForEach(DashboardShortcut.allCases) { Text($0.title).tag($0) }
                }
                .onChange(of: shortcut) { Preferences.dashboardShortcut = shortcut }
            } header: {
                Text("Dashboard")
            } footer: {
                Text(HotKey.shared.failed ? "Another app already uses that shortcut. Pick another one."
                     : "In the menu bar panel, ⌘D opens it too.")
                    .font(.callout).foregroundStyle(HotKey.shared.failed ? .orange : .secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            Section {
                LabeledContent("config.json") {
                    Text(Display.homePath(model.url.path)).font(.callout).foregroundStyle(.secondary)
                        .lineLimit(1).truncationMode(.middle).textSelection(.enabled)
                }
                HStack {
                    Spacer()
                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([model.url]) }
                    Button("Open in Editor") { NSWorkspace.shared.open(model.url) }
                }
                .disabled(model.isDemo)
            } header: {
                Text("Config file")
            } footer: {
                Text("Settings reads and writes this file. Edits made by hand show up here within a few seconds.")
                    .font(.callout).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            SaveStatus()
        }
        .formStyle(.grouped)
        .onAppear { login.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in login.refresh() }
    }

    private var loginNote: String? {
        switch login.status {
        case .requiresApproval: return "Waiting for your approval in System Settings → General → Login Items."
        case .notFound: return "Available when Belowdeck runs from the Applications folder."
        default: return login.error
        }
    }

    private func pollBinding(_ key: KeyPath<Config.Poll, Double>, set: @escaping (Double) -> Void) -> Binding<Double> {
        Binding(get: { model.config.poll[keyPath: key] }, set: set)
    }

    private func seconds(_ s: Double) -> String {
        s < 60 ? "Every \(Int(s)) seconds" : (s == 60 ? "Every minute" : "Every \(Int(s / 60)) minutes")
    }
}

// MARK: - Machines

private struct MachinesPane: View {
    @ObservedObject private var model = SettingsModel.shared
    @State private var confirmRemove = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 0) {
                VStack(spacing: 0) {
                    List(selection: $model.selectedMachine) {
                        ForEach(model.config.machines) { m in
                            MachineListRow(machine: m).tag(m.id)
                        }
                    }
                    .listStyle(.bordered)
                    .alternatingRowBackgrounds(.disabled)
                    HStack(spacing: 0) {
                        Button { add() } label: { Image(systemName: "plus").frame(width: 24, height: 20) }
                            .help("Add a machine")
                        Divider().frame(height: 16)
                        Button { confirmRemove = true } label: { Image(systemName: "minus").frame(width: 24, height: 20) }
                            .help("Remove the selected machine")
                            .disabled(model.selectedMachine == nil || model.config.machines.count < 2)
                        Spacer()
                    }
                    .buttonStyle(.borderless)
                    .padding(.horizontal, 4).padding(.vertical, 3)
                    .background(.quaternary.opacity(0.4))
                }
                .frame(width: 200)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(.separator))
                .padding([.leading, .top, .bottom], 20)

                if let id = model.selectedMachine, let m = model.machine(id) {
                    MachineForm(machine: m).id(id)
                } else {
                    Text("Select a machine").foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(maxHeight: .infinity)
        }
        .confirmationDialog("Remove \(model.machine(model.selectedMachine)?.name ?? "this machine")?", isPresented: $confirmRemove) {
            Button("Remove", role: .destructive) {
                guard let id = model.selectedMachine else { return }
                model.edit { $0.removeMachine(id: id) }
                model.selectedMachine = model.config.machines.first?.id
            }
        } message: {
            Text("Belowdeck stops watching it. Nothing changes on the machine itself.")
        }
    }

    private func add() {
        var id = ""
        model.edit { doc in
            id = doc.newMachineID(for: "New Mac")
            doc.addMachine(Config.Machine(id: id, name: "New Mac", connection: .ssh(""), enabled: false))
        }
        model.selectedMachine = id
    }
}

private struct MachineListRow: View {
    var machine: Config.Machine

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: Display.machineSymbol(name: machine.name, note: machine.note, isLocal: machine.connection.isLocal,
                                                    isProduction: machine.role == .production))
                .frame(width: 20)
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 1) {
                Text(machine.name).lineLimit(1)
                Text(tag).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .padding(.vertical, 2)
        .opacity(machine.enabled ? 1 : 0.6)
    }

    private var tag: String {
        if !machine.enabled { return "Off" }
        if machine.role == .production { return "Production · view only" }
        return machine.connection.isLocal ? "This Mac" : "Development"
    }
}

private struct MachineForm: View {
    @ObservedObject private var model = SettingsModel.shared
    var machine: Config.Machine

    var body: some View {
        Form {
            Section {
                Toggle("Watch this machine", isOn: bind(\.enabled))
                CommitField("Name", text: machine.name) { v in model.updateMachine(machine.id) { $0.name = v.isEmpty ? machine.id : v } }
                CommitField("Note", text: machine.note ?? "", prompt: "M4 · production") { v in
                    model.updateMachine(machine.id) { $0.note = v.isEmpty ? nil : v }
                }
            } footer: {
                if !machine.enabled {
                    Text("Off: Belowdeck doesn't connect to it.").font(.callout).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }

            Section {
                Picker("Connection", selection: Binding(get: { machine.connection.isLocal }, set: { local in
                    model.updateMachine(machine.id) { $0.connection = local ? .local : .ssh(Self.host(machine) ?? "") }
                })) {
                    Text("This Mac").tag(true)
                    Text("SSH").tag(false)
                }
                .pickerStyle(.segmented)
                if !machine.connection.isLocal {
                    CommitField("SSH host", text: Self.host(machine) ?? "", prompt: "alias from ~/.ssh/config", mono: true) { v in
                        model.updateMachine(machine.id) { $0.connection = .ssh(v) }
                    }
                }
            } footer: {
                if !machine.connection.isLocal {
                    Text("A host or alias from your ~/.ssh/config. Key login only; Belowdeck stores no passwords.")
                        .font(.callout).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }

            Section {
                Picker("Role", selection: bind(\.role)) {
                    Text("Development").tag(Role.development)
                    Text("Production").tag(Role.production)
                }
            } footer: {
                Text(machine.role == .production
                     ? "Production is always view only: Belowdeck never starts, stops or restarts anything on it, whatever the Actions settings say."
                     : "Allow actions for it in the Actions pane.")
                    .font(.callout).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Section("What to read") {
                ForEach(Config.Source.allCases, id: \.self) { s in
                    Toggle(Self.sourceTitle(s), isOn: Binding(get: { machine.sources.contains(s) }, set: { on in
                        model.updateMachine(machine.id) { m in
                            if on { if !m.sources.contains(s) { m.sources.append(s) } } else { m.sources.removeAll { $0 == s } }
                        }
                    }))
                }
            }
            SaveStatus()
        }
        .formStyle(.grouped)
    }

    private func bind<V>(_ key: WritableKeyPath<Config.Machine, V>) -> Binding<V> {
        Binding(get: { machine[keyPath: key] }, set: { v in model.updateMachine(machine.id) { $0[keyPath: key] = v } })
    }

    static func host(_ m: Config.Machine) -> String? {
        if case .ssh(let h) = m.connection { return h }
        return nil
    }

    static func sourceTitle(_ s: Config.Source) -> String {
        switch s {
        case .lima: return "Lima VMs"
        case .docker: return "Docker containers"
        case .launchd: return "launchd jobs"
        case .ports: return "Listening ports"
        }
    }
}

/// A text field that saves when you press Return or leave it, not on every key.
private struct CommitField: View {
    var title: String
    var prompt: String?
    var mono: Bool
    var commit: (String) -> Void
    private let initial: String
    @State private var text: String
    @FocusState private var focused: Bool

    init(_ title: String, text: String, prompt: String? = nil, mono: Bool = false, commit: @escaping (String) -> Void) {
        self.title = title
        self.prompt = prompt
        self.mono = mono
        self.commit = commit
        initial = text
        _text = State(initialValue: text)
    }

    var body: some View {
        TextField(title, text: $text, prompt: prompt.map { Text($0) })
            .font(mono ? .system(.body, design: .monospaced) : .body)
            .focused($focused)
            .onSubmit(save)
            .onChange(of: focused) { if !focused { save() } }
            .onDisappear(perform: save)
    }

    private func save() {
        let v = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if v != initial { commit(v) }
    }
}

// MARK: - Checks

private struct ChecksPane: View {
    @ObservedObject private var model = SettingsModel.shared

    var body: some View {
        Form {
            if model.config.checks.isEmpty {
                Section("HTTP checks") {
                    Text("No checks yet. A check asks a URL for an answer from this Mac and turns red when it stops answering.")
                        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            ForEach(Array(model.config.checks.enumerated()), id: \.offset) { i, c in
                Section {
                    CheckRows(index: i, check: c).id("\(i)-\(c.name)-\(c.url)")
                } header: {
                    if i == 0 { Text("HTTP checks") }
                }
            }
            Section {
                HStack {
                    Text("Checks always run from this Mac and show under the machine you pick.")
                        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button("Add Check") {
                        model.edit { $0.addCheck(Config.Check(name: "New check", url: "http://127.0.0.1:8080/", machine: model.config.machines.first?.id)) }
                    }
                }
            }

            Section {
                PatternList(title: "Show jobs matching", patterns: model.config.launchd.labels, prompt: "com.example.*") { p in
                    model.edit { $0.setLaunchd(labels: p) }
                }
                PatternList(title: "Hide jobs matching", patterns: model.config.launchd.hide, prompt: "com.example.noisy") { p in
                    model.edit { $0.setLaunchd(hide: p) }
                }
            } header: {
                Text("Background jobs (launchd)")
            } footer: {
                Text("* matches anything. With nothing to show, Belowdeck lists every job that isn't Apple's own.")
                    .font(.callout).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            SaveStatus()
        }
        .formStyle(.grouped)
    }
}

/// One check as plain form rows: name, URL, where it shows, how often, what answer counts as up.
private struct CheckRows: View {
    @ObservedObject private var model = SettingsModel.shared
    var index: Int
    var check: Config.Check

    var body: some View {
        CommitField("Name", text: check.name) { v in update { $0.name = v.isEmpty ? "Check \(index + 1)" : v } }
        CommitField("URL", text: check.url, mono: true) { v in update { $0.url = v } }
        Picker("Show under", selection: Binding(get: { check.machine ?? model.config.machines.first?.id ?? "" },
                                                set: { v in update { $0.machine = v } })) {
            ForEach(model.config.machines) { Text($0.name).tag($0.id) }
        }
        Picker("Every", selection: Binding(get: { check.every }, set: { v in update { $0.every = v } })) {
            ForEach(Self.choices(check.every, [10.0, 30, 60, 120, 300]), id: \.self) { s in
                Text(s < 60 ? "\(Int(s)) seconds" : (s == 60 ? "minute" : "\(Int(s / 60)) minutes")).tag(s)
            }
        }
        Picker("Up when it answers", selection: Binding(get: { check.expect }, set: { v in update { $0.expect = v } })) {
            ForEach(Self.choices(check.expect, [200, 204, 301, 302, 401]), id: \.self) { Text("\($0)").tag($0) }
        }
        HStack {
            Spacer()
            Button("Remove Check", role: .destructive) { model.edit { $0.removeCheck(at: index) } }
        }
    }

    /// The usual choices, plus the file's own value when it was set by hand to something else.
    static func choices<T: Comparable>(_ current: T, _ usual: [T]) -> [T] {
        usual.contains(current) ? usual : (usual + [current]).sorted()
    }

    private func update(_ change: @escaping (inout Config.Check) -> Void) {
        model.edit { try $0.updateCheck(at: index, change) }
    }
}

/// A short editable list of label patterns.
private struct PatternList: View {
    var title: String
    var patterns: [String]
    var prompt: String
    var save: ([String]) -> Void
    @State private var adding = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).padding(.bottom, 2)
            ForEach(Array(patterns.enumerated()), id: \.offset) { i, p in
                HStack(spacing: 8) {
                    CommitField("Pattern", text: p, mono: true) { v in
                        var next = patterns
                        if v.isEmpty { next.remove(at: i) } else { next[i] = v }
                        save(next)
                    }
                    .labelsHidden()
                    Button { var next = patterns; next.remove(at: i); save(next) } label: {
                        Image(systemName: "minus.circle.fill").foregroundStyle(.secondary)
                    }
                    .buttonStyle(.borderless)
                    .help("Remove")
                }
            }
            HStack(spacing: 8) {
                TextField("Add", text: $adding, prompt: Text(prompt))
                    .labelsHidden()
                    .font(.system(.body, design: .monospaced))
                    .onSubmit(add)
                Button(action: add) { Image(systemName: "plus.circle.fill").foregroundStyle(.secondary) }
                    .buttonStyle(.borderless)
                    .disabled(adding.trimmingCharacters(in: .whitespaces).isEmpty)
                    .help("Add")
            }
        }
        .padding(.vertical, 2)
    }

    private func add() {
        let v = adding.trimmingCharacters(in: .whitespaces)
        guard !v.isEmpty else { return }
        save(patterns + [v])
        adding = ""
    }
}

// MARK: - Actions

private struct ActionsPane: View {
    @ObservedObject private var model = SettingsModel.shared

    var body: some View {
        Form {
            Section {
                ForEach(model.config.machines) { m in
                    if m.role == .production {
                        LabeledContent {
                            Label("View only", systemImage: "lock.fill").foregroundStyle(.secondary)
                        } label: {
                            Text(m.name)
                            Text("Production").font(.caption).foregroundStyle(.secondary)
                        }
                    } else {
                        Toggle(isOn: Binding(get: { m.allowActions }, set: { v in model.updateMachine(m.id) { $0.allowActions = v } })) {
                            Text(m.name)
                            Text(m.enabled ? "Start, stop and restart" : "Off").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            } header: {
                Text("Allow actions")
            }

            Section("What is never allowed") {
                Rule(symbol: "lock.fill", text: "Anything on a production machine. Its role keeps it view only, whatever the switch above says.")
                Rule(symbol: "eye", text: "Anything Belowdeck didn't see in the latest poll. Names are never typed in or guessed.")
                Rule(symbol: "hand.raised", text: "Anything without asking. Every start, stop and restart shows the exact command first and runs only after you confirm.")
                Rule(symbol: "trash.slash", text: "Deleting. Belowdeck has no remove, prune or delete actions at all.")
            }

            Section {
                HStack {
                    Text("Every action you confirm is written to actions.log, with its command, result and output.")
                        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button("Open actions.log") {
                        if !FileManager.default.fileExists(atPath: ActionLog.url.path) {
                            try? FileManager.default.createDirectory(at: ActionLog.url.deletingLastPathComponent(), withIntermediateDirectories: true)
                            FileManager.default.createFile(atPath: ActionLog.url.path, contents: nil)
                        }
                        NSWorkspace.shared.open(ActionLog.url)
                    }
                    .disabled(model.isDemo)
                }
            }
            SaveStatus()
        }
        .formStyle(.grouped)
    }
}

private struct Rule: View {
    var symbol: String
    var text: String
    var body: some View {
        Label {
            Text(text).fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: symbol).foregroundStyle(.secondary).frame(width: 18)
        }
    }
}

// MARK: - About

private struct AboutPane: View {
    var body: some View {
        Form {
            Section {
                HStack(spacing: 16) {
                    Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 64, height: 64)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Belowdeck").font(.title2.weight(.semibold))
                        Text(Self.version).foregroundStyle(.secondary)
                        Text("Everything running under your Macs, one menu away.").foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .padding(.vertical, 4)
                LabeledContent("Source") {
                    Link("github.com/pcauhi/belowdeck", destination: URL(string: "https://github.com/pcauhi/belowdeck")!)
                }
                LabeledContent("Licence", value: "MIT")
            }

            Section {
                ForEach(Brands.all) { b in
                    HStack(spacing: 10) {
                        BrandTile(brand: b, fallback: "questionmark", size: 22)
                        Text(b.title)
                        Spacer()
                        Text(Self.licence(b)).foregroundStyle(.secondary).font(.callout)
                    }
                }
            } header: {
                Text("Brand marks")
            } footer: {
                Text("Product marks belong to their owners and only name their products. Sources are in NOTICE.md next to the marks. Belowdeck is not affiliated with any of them.")
                    .font(.callout).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .formStyle(.grouped)
    }

    static var version: String {
        let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        return v.map { "Version \($0)" } ?? "Development build"
    }

    static func licence(_ b: Brand) -> String {
        switch b.id {
        case "lima": return "CNCF artwork, Linux Foundation policy"
        case "colima": return "Colima, MIT"
        case "hermes": return "Hermes Agent, MIT"
        case "debian": return "Debian, CC BY-SA 3.0"
        case "deno": return "Deno, MIT"
        default: return "Simple Icons, CC0"
        }
    }
}
