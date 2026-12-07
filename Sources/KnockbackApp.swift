import AppKit
import SwiftUI

// The property wrapper is available in Command Line Tools without SwiftUI’s macro plug-in.
private typealias ViewState<Value> = SwiftUI.State<Value>

@main
struct KnockbackApp: App {
    @StateObject private var model = AppModel()
    @Environment(\.openWindow) private var openWindow

    var body: some Scene {
        Window("Knockback", id: "dashboard") {
            Dashboard(model: model)
        }
        .defaultSize(width: 1_010, height: 730)
        .windowResizability(.contentMinSize)

        MenuBarExtra {
            Button("Open Knockback") { show(.alerts) }
                .keyboardShortcut("o")
            Button("New Alarm") { show(.alarms) }
            Button("Send a Knock") { show(.people) }
            Divider()
            if model.ringing != nil {
                Button("Snooze \(model.preferences.snoozeMinutes) min") { model.snoozeAlarm() }
                Button("Dismiss Alarm") { model.dismissAlarm() }
                Divider()
            }
            Toggle("Pause Trackpad Alerts", isOn: $model.paused)
            Button("Play Test Alert") { model.testNotification() }
            Divider()
            Button("Quit Knockback") { NSApplication.shared.terminate(nil) }
                .keyboardShortcut("q")
        } label: {
            Image(systemName: "waveform")
                .accessibilityLabel("Knockback")
        }
    }

    private func show(_ section: AppModel.Section) {
        model.section = section
        openWindow(id: "dashboard")
        NSApp.activate()
    }
}

private let ink = Color(red: 0.94, green: 0.95, blue: 0.91)
private let muted = Color(red: 0.62, green: 0.66, blue: 0.63)
private let accent = Color(red: 0.79, green: 0.97, blue: 0.46)
private let canvasColor = Color(red: 0.075, green: 0.085, blue: 0.082)
private let panel = Color(red: 0.112, green: 0.124, blue: 0.116)
private let hairline = Color.white.opacity(0.10)

private struct Dashboard: View {
    @ObservedObject var model: AppModel

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Rectangle().fill(hairline).frame(width: 1)
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 23) {
                        switch model.section {
                        case .alerts: AlertsPane(model: model)
                        case .alarms: AlarmsPane(model: model)
                        case .people: PeoplePane(model: model)
                        }
                    }
                    .padding(.horizontal, 35)
                    .padding(.vertical, 30)
                    .frame(maxWidth: 850)
                    .frame(maxWidth: .infinity)
                }
                if !model.status.isEmpty {
                    Text(model.status)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(ink)
                        .padding(.horizontal, 30)
                        .padding(.vertical, 10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(panel)
                        .accessibilityAddTraits(.updatesFrequently)
                }
            }
        }
        .frame(minWidth: 830, minHeight: 595)
        .background(canvasColor)
        .foregroundStyle(ink)
        .preferredColorScheme(.dark)
        .tint(accent)
        .onChange(of: model.section) { _, _ in
            if model.recording { model.stopRecording() }
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 24) {
            HStack(spacing: 10) {
                Image(systemName: "waveform.path")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(canvasColor)
                    .frame(width: 35, height: 35)
                    .background(accent, in: RoundedRectangle(cornerRadius: 10))
                Text("Knockback")
                    .font(.system(size: 19, weight: .semibold))
            }
            .padding(.leading, 8)

            VStack(spacing: 5) {
                ForEach(AppModel.Section.allCases, id: \.self) { section in
                    Button {
                        model.section = section
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: section.icon).frame(width: 17)
                            Text(section.rawValue)
                            Spacer()
                        }
                        .padding(.horizontal, 12)
                        .frame(height: 40)
                        .foregroundStyle(model.section == section ? accent : muted)
                        .background(model.section == section ? accent.opacity(0.10) : .clear,
                                    in: RoundedRectangle(cornerRadius: 8))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(model.section == section ? .isSelected : [])
                }
            }
            Spacer()

            Toggle("Pause trackpad alerts", isOn: $model.paused)
                .toggleStyle(.switch)
                .controlSize(.mini)
                .font(.system(size: 11))
                .padding(.horizontal, 8)
            Toggle("Open at login", isOn: Binding(get: { model.loginEnabled }, set: model.setOpenAtLogin))
                .toggleStyle(.switch)
                .controlSize(.mini)
                .font(.system(size: 11))
                .padding(.horizontal, 8)
            Divider()
            Label(model.hardwareAvailable ? "Force Touch ready" : "Force Touch unavailable",
                  systemImage: model.hardwareAvailable ? "circle.inset.filled" : "circle")
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(model.hardwareAvailable ? accent : muted)
                .padding(.leading, 8)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 27)
        .frame(width: 199)
        .background(Color.black.opacity(0.19))
    }
}

private struct Surface<Content: View>: View {
    let content: Content

    init(@ViewBuilder content: () -> Content) { self.content = content() }

    var body: some View {
        content
            .padding(19)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(panel, in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(hairline))
    }
}

private struct ActionStyle: ButtonStyle {
    var primary = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 12, weight: .semibold))
            .padding(.horizontal, 13).padding(.vertical, 8)
            .foregroundStyle(primary ? canvasColor : ink)
            .background(primary ? accent : .white.opacity(0.08), in: RoundedRectangle(cornerRadius: 7))
            .opacity(configuration.isPressed ? 0.72 : 1)
    }
}

private struct PageTitle: View {
    let title: String
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.system(size: 35, weight: .semibold)).tracking(-1.5)
            Text(detail).font(.system(size: 13)).foregroundStyle(muted)
        }
    }
}

private struct ProfileEditor: View {
    @Binding var profile: AlertProfile
    var preview: (AlertProfile) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Sound effect").font(.system(size: 11, weight: .semibold)).foregroundStyle(muted)
                    Picker("Sound effect", selection: $profile.sound) {
                        ForEach(SoundEffect.allCases) { effect in Text(effect.rawValue).tag(effect) }
                    }
                    .labelsHidden()
                }.frame(maxWidth: .infinity, alignment: .leading)
                VStack(alignment: .leading, spacing: 6) {
                    Text("Vibration").font(.system(size: 11, weight: .semibold)).foregroundStyle(muted)
                    Picker("Vibration", selection: $profile.vibration) {
                        ForEach(VibrationEffect.allCases) { effect in Text(effect.rawValue).tag(effect) }
                    }
                    .labelsHidden()
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack {
                Text("Strength").foregroundStyle(muted)
                Slider(value: $profile.strength, in: 0...1).accessibilityLabel("Strength")
                Text("\(Int(profile.strength * 100))%")
                    .monospacedDigit().foregroundStyle(muted).frame(width: 34, alignment: .trailing)
                Button { preview(profile) } label: { Label("Preview", systemImage: "play.fill") }
                    .buttonStyle(ActionStyle())
            }
            .font(.system(size: 11, weight: .medium))
        }
    }
}

private struct Tracks: View {
    let offsets: [Int]
    var decorative = false

    var body: some View {
        Canvas { context, size in
            let y = size.height / 2
            var base = Path()
            base.move(to: CGPoint(x: 4, y: y))
            base.addLine(to: CGPoint(x: size.width - 4, y: y))
            context.stroke(base, with: .color(accent.opacity(0.20)), style: StrokeStyle(lineWidth: 1, dash: [2, 4]))
            let values = decorative ? [0, 290, 460, 1_060, 1_540, 1_700, 2_250, 2_640] : offsets
            let scale = Double(max(decorative ? 2_850 : 1_100, (values.last ?? 0) + 130))
            for (index, offset) in values.enumerated() {
                let x = 7 + (size.width - 14) * Double(offset) / scale
                let heights = [0.33, 0.78, 0.49, 0.90, 0.37, 0.67, 0.44]
                let height = size.height * heights[index % heights.count]
                let bar = CGRect(x: x - 1.5, y: y - height / 2, width: 3, height: height)
                context.fill(Path(roundedRect: bar, cornerRadius: 2), with: .color(accent.opacity(index % 3 == 0 ? 0.65 : 0.96)))
            }
        }
        .accessibilityHidden(true)
    }
}

private struct AlertsPane: View {
    @ObservedObject var model: AppModel
    @ViewState private var editingApp: String?
    @ViewState private var selectedKind = AlertKind.notification

    var body: some View {
        PageTitle(title: "Alerts", detail: "Give notifications a sound and a feel of their own.")
        Surface {
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 11) {
                    Text("Sound through glass.")
                        .font(.system(size: 31, weight: .semibold)).tracking(-1.4)
                    Text("Listen to your trackpad with the Mac muted.")
                        .font(.system(size: 12)).foregroundStyle(muted)
                    Button { model.testNotification() } label: {
                        Label("Play test alert", systemImage: "play.fill")
                    }.buttonStyle(ActionStyle(primary: true))
                }
                Spacer(minLength: 4)
                Tracks(offsets: [], decorative: true)
                    .frame(width: 190, height: 65)
                    .padding(.trailing, 9)
            }
        }

        Surface {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label("Notification Center", systemImage: "bell.badge")
                        .font(.system(size: 16, weight: .semibold))
                    Spacer()
                    Toggle("Listen", isOn: Binding(get: { model.preferences.watchNotifications }, set: model.allowNotifications))
                        .toggleStyle(.switch)
                }
                Text(model.watcherStatus)
                    .font(.system(size: 12))
                    .foregroundStyle(model.watcherStatus == "Listening" ? accent : muted)
                    .fixedSize(horizontal: false, vertical: true)
                if model.watcherStatus != "Listening" {
                    HStack {
                        Button("Choose notification folder") { model.chooseNotificationFolder() }
                        Button("Full Disk Access") { model.openSystemSettings("com.apple.preference.security?Privacy_AllFiles") }
                        if model.preferences.notificationFolder != nil {
                            Button("Reset folder") { model.clearNotificationFolder() }
                        }
                    }
                    .buttonStyle(ActionStyle())
                }
            }
        }

        Surface {
            VStack(alignment: .leading, spacing: 13) {
                HStack {
                    Text("Effects").font(.system(size: 16, weight: .semibold))
                    Spacer()
                    Picker("Alert type", selection: $selectedKind) {
                        ForEach(AlertKind.allCases) { kind in Text(kind.rawValue).tag(kind) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 243)
                }
                if selectedKind == .peer {
                    Text("Knocks keep the sender’s timing and use your selected sound and vibration for each tap.")
                        .font(.system(size: 11)).foregroundStyle(muted)
                }
                ProfileEditor(profile: Binding(get: { model.profile(selectedKind) },
                                               set: { model.updateProfile($0, for: selectedKind) })) {
                    model.preview($0, rhythm: selectedKind == .peer ? .signature : nil)
                }
            }
        }

        Surface {
            VStack(alignment: .leading, spacing: 12) {
                Text("App rules").font(.system(size: 16, weight: .semibold))
                if model.preferences.knownApps.isEmpty {
                    Text("Apps appear after they deliver a notification. Give each one its own effects or mute it here.")
                        .font(.system(size: 12)).foregroundStyle(muted)
                }
                ForEach(model.preferences.knownApps.sorted(by: { model.name(for: $0) < model.name(for: $1) }), id: \.self) { id in
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Button {
                                editingApp = editingApp == id ? nil : id
                            } label: {
                                Label(model.name(for: id), systemImage: editingApp == id ? "chevron.down" : "chevron.right")
                            }.buttonStyle(.plain)
                            Spacer()
                            Toggle("Mute", isOn: Binding(get: { model.rule(for: id).muted }, set: { value in
                                var rule = model.rule(for: id)
                                rule.muted = value
                                model.updateRule(rule, for: id)
                            }))
                            .toggleStyle(.switch)
                            .controlSize(.mini)
                        }
                        if editingApp == id {
                            Toggle("Custom effects", isOn: Binding(get: { model.rule(for: id).profile != nil }, set: { enabled in
                                var rule = model.rule(for: id)
                                rule.profile = enabled ? model.profile(.notification) : nil
                                model.updateRule(rule, for: id)
                            }))
                            if model.rule(for: id).profile != nil {
                                ProfileEditor(profile: Binding(get: { model.rule(for: id).profile ?? model.profile(.notification) }, set: {
                                    var rule = model.rule(for: id)
                                    rule.profile = $0
                                    model.updateRule(rule, for: id)
                                }), preview: { model.preview($0) })
                            }
                        }
                    }
                    Divider()
                }
            }
        }

        if !model.activity.isEmpty {
            Surface {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Recent activity").font(.system(size: 16, weight: .semibold))
                    ForEach(model.activity.prefix(8)) { entry in
                        HStack {
                            Text(entry.label)
                            Spacer()
                            Text(entry.date, style: .time).foregroundStyle(muted)
                        }.font(.system(size: 12))
                    }
                }
            }
        }
    }
}

private struct AlarmsPane: View {
    enum Mode: String, CaseIterable { case timer = "Countdown", once = "One time", daily = "Daily" }

    @ObservedObject var model: AppModel
    @ViewState private var mode = Mode.timer
    @ViewState private var title = ""
    @ViewState private var minutes = 25
    @ViewState private var date = Date().addingTimeInterval(3_600)

    var body: some View {
        PageTitle(title: "Alarms", detail: "Set a focus timer or a recurring trackpad alarm.")
        if let ringing = model.ringing {
            Surface {
                HStack {
                    Label(ringing.alarm.title, systemImage: "alarm.fill").font(.system(size: 16, weight: .semibold))
                    Spacer()
                    Button("Snooze \(model.preferences.snoozeMinutes) min") { model.snoozeAlarm() }
                        .buttonStyle(ActionStyle(primary: true))
                    Button("Dismiss") { model.dismissAlarm() }.buttonStyle(ActionStyle())
                }.foregroundStyle(accent)
            }
        }

        Surface {
            VStack(alignment: .leading, spacing: 15) {
                Text("Set an alarm").font(.system(size: 16, weight: .semibold))
                Picker("Schedule type", selection: $mode) {
                    ForEach(Mode.allCases, id: \.self) { mode in Text(mode.rawValue).tag(mode) }
                }.pickerStyle(.segmented).labelsHidden().frame(maxWidth: 390)
                TextField("Alarm name", text: $title)
                    .textFieldStyle(.roundedBorder)
                if mode == .timer {
                    HStack {
                        Stepper("\(minutes) min", value: $minutes, in: 1...360)
                        Spacer()
                        ForEach([5, 15, 25, 50], id: \.self) { value in
                            Button("\(value) min") { minutes = value }.buttonStyle(ActionStyle())
                        }
                    }
                } else if mode == .daily {
                    DatePicker("Time", selection: $date, displayedComponents: .hourAndMinute)
                } else {
                    DatePicker("When", selection: $date, in: Date()..., displayedComponents: [.date, .hourAndMinute])
                }
                HStack {
                    if mode == .timer {
                        Button("Try a 10-second timer") { model.addAlarm(title: "Test timer", at: Date().addingTimeInterval(10)) }
                            .buttonStyle(ActionStyle())
                    }
                    Spacer()
                    Button { schedule() } label: {
                        Label(mode == .timer ? "Start timer" : "Set alarm", systemImage: "plus")
                    }.buttonStyle(ActionStyle(primary: true))
                }
            }
        }

        Surface {
            VStack(alignment: .leading, spacing: 14) {
                Text("Upcoming").font(.system(size: 16, weight: .semibold))
                if model.preferences.alarms.isEmpty {
                    Text("No upcoming alarms.").font(.system(size: 12)).foregroundStyle(muted)
                }
                ForEach(model.preferences.alarms.sorted(by: { $0.date < $1.date })) { alarm in
                    HStack {
                        Image(systemName: alarm.daily ? "repeat" : "clock").foregroundStyle(accent)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(alarm.title).fontWeight(.medium)
                            Text(alarm.date.formatted(date: .abbreviated, time: .shortened) + (alarm.daily ? " · Daily" : ""))
                                .font(.system(size: 11)).foregroundStyle(muted)
                        }
                        Spacer()
                        TimelineView(.periodic(from: .now, by: 1)) { now in
                            let seconds = max(0, Int(alarm.date.timeIntervalSince(now.date).rounded(.up)))
                            if seconds < 7_200 {
                                Text(Duration.seconds(seconds).formatted(.time(pattern: .minuteSecond)))
                                    .font(.system(size: 12, design: .monospaced)).foregroundStyle(accent)
                            }
                        }
                        Button(role: .destructive) {
                            model.deleteAlarm(alarm.id)
                        } label: {
                            Image(systemName: "trash").padding(5)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Delete \(alarm.title)")
                    }
                    Divider()
                }
            }
        }

        Surface {
            VStack(alignment: .leading, spacing: 13) {
                HStack {
                    Text("Snooze").font(.system(size: 16, weight: .semibold))
                    Spacer()
                    Picker("Snooze length", selection: Binding(get: { model.preferences.snoozeMinutes }, set: model.setSnooze)) {
                        ForEach([1, 3, 5, 10, 15], id: \.self) { value in Text("\(value) minutes").tag(value) }
                    }.frame(width: 164)
                }
                Toggle("Double-tap the trackpad to snooze", isOn: Binding(get: { model.preferences.tapToSnooze }, set: model.setTapToSnooze))
                Text("Tap twice within 15 seconds of an alarm. You can also snooze from this window or the menu bar.")
                    .font(.system(size: 12)).foregroundStyle(muted)
                Divider()
                HStack {
                    Toggle("Standard macOS alarm sound", isOn: Binding(get: { model.preferences.nativeAlarmSound }, set: model.setNativeSound))
                    Spacer()
                    if !model.nativeEnabled {
                        Button("Enable macOS banners") { model.requestNativeAlerts() }.buttonStyle(ActionStyle())
                    }
                }
            }
        }
    }

    private func schedule() {
        switch mode {
        case .timer:
            model.addAlarm(title: title.isEmpty ? "Focus timer" : title, at: Date().addingTimeInterval(Double(minutes * 60)))
        case .once:
            model.addAlarm(title: title, at: date)
        case .daily:
            let time = Calendar.current.dateComponents([.hour, .minute], from: date)
            if let next = Calendar.current.nextDate(after: .now, matching: time, matchingPolicy: .nextTime) {
                model.addAlarm(title: title, at: next, daily: true)
            }
        }
        title = ""
    }
}

private struct PeoplePane: View {
    @ObservedObject var model: AppModel
    @ViewState private var showPairing = false
    @ViewState private var removing: Contact?

    private var selected: Contact? { model.preferences.contacts.first { $0.id == model.selectedContact } }
    private var history: [KnockEntry] { model.preferences.inbox.filter { $0.contactID == selected?.id } }
    private var draft: Rhythm? { Rhythm(model.tapOffsets) }

    var body: some View {
        VStack(alignment: .leading, spacing: 23) {
            HStack(alignment: .top) {
                PageTitle(title: "People", detail: "Tap a rhythm. Send it to someone else’s trackpad.")
                Spacer()
                Button { showPairing = true } label: { Label("Add person", systemImage: "plus") }
                    .buttonStyle(ActionStyle(primary: true))
                    .padding(.top, 6)
            }

            if let selected {
                Surface {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Label(model.relayStatus.isEmpty ? "Checking relay…" : model.relayStatus,
                                  systemImage: "circle.inset.filled")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(model.relayStatus == "Relay connected" ? accent : muted)
                            Spacer()
                            Picker("Person", selection: $model.selectedContact) {
                                ForEach(model.preferences.contacts) { contact in Text(contact.name).tag(Optional(contact.id)) }
                            }.labelsHidden().frame(width: 150)
                            Menu {
                                if let code = model.inviteCode(for: selected) {
                                    Button("Copy invite again") { copyInvite(code) }
                                }
                                Button("Remove \(selected.name)", role: .destructive) { removing = selected }
                            } label: { Image(systemName: "ellipsis.circle") }
                            .menuIndicator(.hidden).fixedSize()
                            .accessibilityLabel("Contact actions")
                        }
                    }
                }
            }

            Surface {
                VStack(alignment: .leading, spacing: 15) {
                    HStack {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(model.recording ? "Recording…" : "Make a knock").font(.system(size: 22, weight: .semibold))
                            Text(model.recording ? "Tap the trackpad or press Space. Stop when you’re done." :
                                 "Record up to 8 seconds of taps. You can play them back before sending.")
                                .font(.system(size: 12)).foregroundStyle(muted)
                        }
                        Spacer()
                        if model.recording {
                            Button { model.stopRecording() } label: { Label("Stop", systemImage: "stop.fill") }
                                .buttonStyle(ActionStyle(primary: true))
                        } else {
                            Button { model.startRecording() } label: { Label("Record", systemImage: "record.circle") }
                                .buttonStyle(ActionStyle(primary: true))
                        }
                    }
                    Tracks(offsets: model.tapOffsets)
                        .frame(height: 72)
                        .padding(.horizontal, 12)
                        .background(canvasColor, in: RoundedRectangle(cornerRadius: 8))
                    HStack {
                        Text("\(model.tapOffsets.count) \(model.tapOffsets.count == 1 ? "tap" : "taps")")
                            .font(.system(size: 11, design: .monospaced)).foregroundStyle(muted)
                        Spacer()
                        if model.recording {
                            Button("Add tap") { model.addTap() }
                                .keyboardShortcut(.space, modifiers: [])
                                .buttonStyle(ActionStyle())
                        }
                        if let draft {
                            Button { model.preview(model.profile(.peer), rhythm: draft) } label: {
                                Label("Play draft", systemImage: "play.fill")
                            }.buttonStyle(ActionStyle())
                        }
                        if let selected {
                            Button {
                                Task { await model.sendKnock(to: selected) }
                            } label: {
                                Label(model.isSending ? "Sending…" : "Knock \(selected.name)", systemImage: "arrow.up.right")
                            }.buttonStyle(ActionStyle(primary: draft != nil))
                                .disabled(draft == nil || model.isSending)
                        }
                    }
                }
            }

            if selected == nil {
                Surface {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Pair with a friend").font(.system(size: 16, weight: .semibold))
                        Text("Create an invite using a Knockback relay, then send the code privately to the person you want to knock. They can paste it into their copy of Knockback.")
                            .font(.system(size: 12)).foregroundStyle(muted).fixedSize(horizontal: false, vertical: true)
                        Button("Create or join an invite") { showPairing = true }.buttonStyle(ActionStyle())
                    }
                }
            } else {
                Surface {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Knock history").font(.system(size: 16, weight: .semibold))
                        if history.isEmpty {
                            Text("Sent and received knocks will appear here.").font(.system(size: 12)).foregroundStyle(muted)
                        }
                        ForEach(history) { entry in
                            HStack(spacing: 12) {
                                Image(systemName: entry.incoming ? "arrow.down.left" : "arrow.up.right")
                                    .foregroundStyle(entry.incoming ? accent : muted)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(entry.incoming ? "From \(selected?.name ?? "")" : "You")
                                    Text(entry.date.formatted(date: .abbreviated, time: .shortened))
                                        .font(.system(size: 10)).foregroundStyle(muted)
                                }
                                Spacer()
                                Tracks(offsets: entry.rhythm.offsets).frame(width: 100, height: 26)
                                Button { model.preview(model.profile(.peer), rhythm: entry.rhythm) } label: {
                                    Image(systemName: "play.fill").padding(4)
                                }.buttonStyle(.plain).accessibilityLabel("Replay knock")
                                if entry.incoming {
                                    Button("Reply") { model.startRecording() }.buttonStyle(ActionStyle())
                                }
                            }.font(.system(size: 12, weight: .medium))
                            Divider()
                        }
                    }
                }
            }
        }
        .sheet(isPresented: $showPairing) { PairingSheet(model: model) }
        .confirmationDialog("Remove \(removing?.name ?? "this person")?", isPresented: Binding(
            get: { removing != nil }, set: { if !$0 { removing = nil } }
        ), titleVisibility: .visible) {
            if let removing {
                Button("Remove person", role: .destructive) { model.forgetContact(removing) }
            }
        } message: {
            Text("This removes the invite and your local knock history for this person.")
        }
    }
}

private func copyInvite(_ code: String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(code, forType: .string)
}

private struct PairingSheet: View {
    enum Mode: String, CaseIterable { case invite = "Create invite", join = "Join invite" }

    @Environment(\.dismiss) private var dismiss
    @ObservedObject var model: AppModel
    @ViewState private var mode = Mode.invite
    @ViewState private var name = ""
    @ViewState private var relay = ""
    @ViewState private var code = ""
    @ViewState private var invite: String?
    @ViewState private var error = ""
    @ViewState private var working = false
    @ViewState private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Add a person").font(.system(size: 24, weight: .semibold))
            if let invite {
                Text("Send this invite privately to \(name). They can paste it into Join invite.")
                    .font(.system(size: 13)).foregroundStyle(muted)
                Text(invite).font(.system(size: 11, design: .monospaced))
                    .lineLimit(3).textSelection(.enabled)
                    .padding(9).frame(maxWidth: .infinity, alignment: .leading)
                    .background(canvasColor, in: RoundedRectangle(cornerRadius: 8))
                HStack {
                    Button(copied ? "Copied" : "Copy invite") { copyInvite(invite); copied = true }
                        .buttonStyle(ActionStyle(primary: true))
                    Spacer()
                    Button("Done") { dismiss() }.buttonStyle(ActionStyle())
                }
            } else {
                Picker("Pairing method", selection: $mode) {
                    ForEach(Mode.allCases, id: \.self) { mode in Text(mode.rawValue).tag(mode) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .disabled(working)
                TextField("Their name", text: $name).textFieldStyle(.roundedBorder)
                if mode == .invite {
                    TextField("Relay address, e.g. https://knocks.example.com", text: $relay)
                        .textFieldStyle(.roundedBorder)
                    Text("The relay must be reachable from both Macs. See the README for setup.")
                        .font(.system(size: 12)).foregroundStyle(muted)
                } else {
                    TextField("Paste their Knockback invite", text: $code).textFieldStyle(.roundedBorder)
                }
                if !error.isEmpty {
                    Text(error).font(.system(size: 12)).foregroundStyle(Color(red: 1, green: 0.68, blue: 0.50))
                }
                HStack {
                    Button("Cancel") { dismiss() }.buttonStyle(ActionStyle())
                    Spacer()
                    Button(working ? "Checking…" : mode.rawValue) { submit() }
                        .buttonStyle(ActionStyle(primary: true))
                        .disabled(working || name.trimmingCharacters(in: .whitespaces).isEmpty ||
                                  (mode == .invite ? relay.isEmpty : code.isEmpty))
                }
            }
        }
        .padding(25)
        .frame(width: 475)
        .background(panel)
        .preferredColorScheme(.dark)
    }

    private func submit() {
        error = ""
        working = true
        Task {
            defer { working = false }
            do {
                if mode == .invite { invite = try await model.offer(name: name, relayAddress: relay) }
                else {
                    try await model.join(name: name, code: code)
                    dismiss()
                }
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}
