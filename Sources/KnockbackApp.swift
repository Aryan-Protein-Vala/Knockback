import AppKit
import CoreText
import SwiftUI

// The property wrapper is available in Command Line Tools without SwiftUI’s macro plug-in.
private typealias ViewState<Value> = SwiftUI.State<Value>

@main
struct KnockbackApp: App {
    @StateObject private var model = AppModel()
    @Environment(\.openWindow) private var openWindow

    init() {
        if let fontURL = Bundle.main.url(forResource: "BarlowCondensed-Bold", withExtension: "ttf") {
            CTFontManagerRegisterFontsForURL(fontURL as CFURL, .process, nil)
        }
    }

    var body: some Scene {
        Window("Knockback", id: "dashboard") {
            Dashboard(model: model)
        }
        .defaultSize(width: 1_048, height: 745)
        .windowStyle(.hiddenTitleBar)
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
            Image(systemName: "dot.radiowaves.left.and.right")
                .accessibilityLabel("Knockback")
        }
    }

    private func show(_ section: AppModel.Section) {
        model.section = section
        openWindow(id: "dashboard")
        NSApp.activate()
    }
}

private let ink = Color(red: 0.137, green: 0.133, blue: 0.122)
private let muted = Color(red: 0.34, green: 0.32, blue: 0.30)
private let accent = Color(red: 0.65, green: 0.20, blue: 0.12)
private let signal = Color(red: 0.93, green: 0.29, blue: 0.18)
private let canvasColor = Color(red: 0.914, green: 0.902, blue: 0.871)
private let panel = Color(red: 0.948, green: 0.939, blue: 0.917)
private let graphite = Color(red: 0.141, green: 0.137, blue: 0.125)
private let railText = Color(red: 0.77, green: 0.73, blue: 0.68)
private let hairline = Color(red: 0.67, green: 0.64, blue: 0.60)
private let displayFace = "BarlowCondensed-Bold"

private func display(_ size: CGFloat) -> Font { .custom(displayFace, size: size, relativeTo: .title) }

private struct KnockMark: View {
    var diameter: CGFloat

    var body: some View {
        ZStack {
            Circle().strokeBorder(lineWidth: 1).frame(width: diameter, height: diameter)
            Circle().strokeBorder(lineWidth: 1).frame(width: diameter * 0.68, height: diameter * 0.68)
            Circle().strokeBorder(lineWidth: 1).frame(width: diameter * 0.37, height: diameter * 0.37)
            Circle().fill(signal).frame(width: diameter * 0.15, height: diameter * 0.15)
        }
        .accessibilityHidden(true)
    }
}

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
                    .padding(.horizontal, 34)
                    .padding(.vertical, 27)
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
        .frame(minWidth: 806, minHeight: 585)
        .background(canvasColor)
        .foregroundStyle(ink)
        .preferredColorScheme(.light)
        .tint(accent)
        .onChange(of: model.section) { _, _ in
            if model.recording { model.stopRecording() }
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 21) {
            HStack(spacing: 9) {
                KnockMark(diameter: 25)
                Text("Knockback").font(display(25)).textCase(.uppercase).lineLimit(1).minimumScaleFactor(0.83)
            }
            .foregroundStyle(canvasColor)
            .padding(.horizontal, 9)
            .padding(.bottom, 7)

            VStack(spacing: 0) {
                ForEach(AppModel.Section.allCases, id: \.self) { section in
                    let selected = model.section == section
                    Button {
                        model.section = section
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: section.icon).frame(width: 18)
                            Text(section.rawValue)
                            Spacer()
                            if selected { Circle().fill(signal).frame(width: 6, height: 6).accessibilityHidden(true) }
                        }
                        .font(.system(size: 13, weight: selected ? .semibold : .medium))
                        .padding(.horizontal, 10)
                        .frame(height: 47)
                        .foregroundStyle(selected ? canvasColor : railText)
                        .background(selected ? Color.white.opacity(0.08) : .clear)
                        .overlay(alignment: .bottom) { Rectangle().fill(.white.opacity(0.13)).frame(height: 1) }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            Spacer()
            VStack(alignment: .leading, spacing: 11) {
                Toggle("Pause trackpad alerts", isOn: $model.paused)
                Toggle("Open at login", isOn: Binding(get: { model.loginEnabled }, set: model.setOpenAtLogin))
            }
            .toggleStyle(.switch)
            .controlSize(.small)
            .font(.system(size: 11, weight: .medium))
            .padding(.horizontal, 9)

            HStack(spacing: 6) {
                Circle().fill(model.hardwareAvailable ? signal : railText).frame(width: 6, height: 6).accessibilityHidden(true)
                Text(model.hardwareAvailable ? "Force Touch ready" : "Force Touch unavailable")
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
            }
            .padding(.horizontal, 9)
            .padding(.top, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .top) { Rectangle().fill(.white.opacity(0.18)).frame(height: 1) }
        }
        .padding(.horizontal, 13)
        .padding(.top, 27)
        .padding(.bottom, 24)
        .frame(width: 191)
        .foregroundStyle(canvasColor)
        .environment(\.colorScheme, .dark)
        .background(graphite)
    }
}

private struct Surface<Content: View>: View {
    let content: Content

    init(@ViewBuilder content: () -> Content) { self.content = content() }

    var body: some View {
        content
            .padding(19)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(panel)
            .overlay(alignment: .top) { Rectangle().fill(hairline).frame(height: 1).allowsHitTesting(false) }
            .overlay(alignment: .bottom) { Rectangle().fill(hairline.opacity(0.45)).frame(height: 1).allowsHitTesting(false) }
    }
}

private struct ActionStyle: ButtonStyle {
    var primary = false
    var onDark = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 12, weight: .semibold))
            .padding(.horizontal, 13)
            .padding(.vertical, 8)
            .frame(minHeight: 34)
            .foregroundStyle(primary && !onDark || !primary && onDark ? canvasColor : ink)
            .background(primary ? (onDark ? canvasColor : graphite) : (onDark ? Color.white.opacity(0.10) : canvasColor))
            .overlay { Rectangle().strokeBorder(onDark ? .white.opacity(primary ? 0 : 0.4) : hairline.opacity(primary ? 0 : 1)) }
            .opacity(configuration.isPressed ? 0.74 : 1)
    }
}

private struct PageTitle: View {
    let title: String
    let detail: String

    var body: some View {
        HStack(alignment: .lastTextBaseline, spacing: 19) {
            Text(title).font(display(54)).tracking(-0.5).accessibilityAddTraits(.isHeader)
            Text(detail).font(.system(size: 13)).foregroundStyle(muted)
            Spacer(minLength: 0)
        }
        .padding(.bottom, 9)
        .overlay(alignment: .bottom) { Rectangle().fill(hairline).frame(height: 1) }
    }
}

private struct GlassPreview: View {
    let action: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ViewState private var hit = 0
    @ViewState private var flashing = false

    private static let photograph = Bundle.main.url(forResource: "Knockback-Glass", withExtension: "jpg")
        .flatMap { NSImage(contentsOf: $0) }

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Strike the glass.").font(display(43))
                Text("Preview your notification effect through the trackpad.").font(.system(size: 13))
                    .foregroundStyle(railText).fixedSize(horizontal: false, vertical: true)
                Button(action: play) {
                    Label("Play test alert", systemImage: "play.fill")
                }
                .buttonStyle(ActionStyle(primary: true, onDark: true))
                .padding(.top, 4)
            }
            .padding(22)
            .frame(maxWidth: .infinity, alignment: .leading)

            Button(action: play) {
                GeometryReader { proxy in
                    ZStack(alignment: .topLeading) {
                        Color(red: 0.78, green: 0.21, blue: 0.12)
                        if let photograph = Self.photograph {
                            Image(nsImage: photograph).resizable().scaledToFill()
                                .frame(width: proxy.size.width, height: proxy.size.height)
                        }
                        ContactRipple(hit: hit, reduceMotion: reduceMotion)
                            .position(x: proxy.size.width * 0.35, y: proxy.size.height * 0.33)
                        Circle().fill(flashing ? canvasColor : .clear)
                            .frame(width: 7, height: 7)
                            .position(x: proxy.size.width * 0.35, y: proxy.size.height * 0.33)
                    }
                    .clipped()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Tap the glass to play test alert")
            .frame(width: 298)
        }
        .frame(height: 179)
        .foregroundStyle(canvasColor)
        .background(graphite)
    }

    private func play() {
        hit += 1
        flashing = true
        action()
        let currentHit = hit
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(190))
            if currentHit == hit { flashing = false }
        }
    }
}

private struct ContactRipple: View {
    let hit: Int
    let reduceMotion: Bool
    @ViewState private var expanded = false

    var body: some View {
        if hit > 0 && !reduceMotion {
            ZStack {
                Circle().strokeBorder(canvasColor, lineWidth: 1.4)
                Circle().strokeBorder(canvasColor.opacity(0.55), lineWidth: 1).padding(12)
            }
            .frame(width: 122, height: 122)
            .scaleEffect(expanded ? 1.25 : 0.1)
            .opacity(expanded ? 0 : 1)
            .task(id: hit) {
                var reset = Transaction()
                reset.disablesAnimations = true
                withTransaction(reset) { expanded = false }
                await Task.yield()
                guard !Task.isCancelled else { return }
                withAnimation(.timingCurve(0.25, 1, 0.5, 1, duration: 0.6)) { expanded = true }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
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
    var onDark = false

    var body: some View {
        Canvas { context, size in
            let y = size.height / 2
            let inset = 4.0
            let width = max(0, size.width - 2 * inset)
            let duration = Double(max(1_100, (offsets.last ?? 0) + 125))
            let tickColor = onDark ? canvasColor : ink
            var base = Path()
            base.move(to: CGPoint(x: inset, y: y))
            base.addLine(to: CGPoint(x: size.width - inset, y: y))
            for step in 0...10 {
                let x = inset + width * Double(step) / 10
                base.move(to: CGPoint(x: x, y: 3))
                base.addLine(to: CGPoint(x: x, y: size.height - 3))
            }
            context.stroke(base, with: .color(tickColor.opacity(0.21)), lineWidth: 1)
            for offset in offsets {
                let height = min(25, size.height * 0.62)
                let x = inset + width * Double(offset) / duration
                let mark = CGRect(x: x - 1, y: y - height / 2, width: 3, height: height)
                context.fill(Path(mark), with: .color(onDark ? signal : accent))
            }
        }
        .accessibilityHidden(true)
    }
}

private struct RecordingSurface: View {
    let offsets: [Int]
    let recording: Bool
    let tap: () -> Void

    var body: some View {
        Group {
            if recording {
                Button(action: tap) { panel }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Tap recording surface")
            } else { panel }
        }
        .background(graphite)
        .foregroundStyle(canvasColor)
    }

    private var panel: some View {
        VStack(spacing: 8) {
            ZStack {
                KnockMark(diameter: 87).foregroundStyle(canvasColor.opacity(0.29))
                Text(recording ? "TAP HERE" : "KNOCK TIMING")
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .padding(6).background(graphite.opacity(0.94))
            }
            Tracks(offsets: offsets, onDark: true).frame(height: 28)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
    }
}

private struct AlertsPane: View {
    @ObservedObject var model: AppModel
    @ViewState private var editingApp: String?
    @ViewState private var selectedKind = AlertKind.notification

    var body: some View {
        PageTitle(title: "Alerts", detail: "Give notifications a sound and a feel of their own.")
        GlassPreview(action: model.testNotification)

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

private struct AlarmWheelColumn: View {
    let title: String
    let options: [AlarmWheel.Option]
    @Binding var selection: Int
    var wraps = false
    var height: CGFloat = 154

    var body: some View {
        VStack(spacing: 4) {
            Text(title.uppercased())
                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                .foregroundStyle(railText)
                .accessibilityHidden(true)
            AlarmWheel(title: title, options: options, selection: $selection, wraps: wraps)
                .frame(height: height)
                .background {
                    RoundedRectangle(cornerRadius: 5)
                        .fill(Color.white.opacity(0.12))
                        .overlay {
                            RoundedRectangle(cornerRadius: 5).strokeBorder(.white.opacity(0.16))
                        }
                        .frame(height: 37)
                        .padding(.horizontal, 5)
                }
        }
    }

    static func numbers(_ range: ClosedRange<Int>, padded: Bool = false) -> [AlarmWheel.Option] {
        range.map { .init(value: $0, title: padded ? String(format: "%02d", $0) : String($0)) }
    }
}

private struct AlarmDayRange {
    let dates: [Date]
    let options: [AlarmWheel.Option]

    init(around day: Date) {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today)
        let pickedDay = calendar.startOfDay(for: day)
        let daysFromToday = calendar.dateComponents([.day], from: today, to: pickedDay).day ?? 0
        let start = daysFromToday <= 300 ? today : (calendar.date(byAdding: .day, value: -60, to: pickedDay) ?? today)
        dates = (0...365).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
        options = dates.enumerated().map { index, date in
            let label: String
            if date == today { label = "Today" }
            else if date == tomorrow { label = "Tomorrow" }
            else if calendar.isDate(date, equalTo: today, toGranularity: .year) {
                label = date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
            } else {
                label = date.formatted(.dateTime.month(.abbreviated).day().year())
            }
            return AlarmWheel.Option(value: index, title: label)
        }
    }
}

private struct AlarmsPane: View {
    enum Mode: String, CaseIterable { case timer = "Countdown", once = "One time", daily = "Daily" }

    @ObservedObject var model: AppModel
    @Environment(\.locale) private var locale
    @ViewState private var mode = Mode.timer
    @ViewState private var title = ""
    @ViewState private var hours = 0
    @ViewState private var minutes = 25
    @ViewState private var seconds = 0
    @ViewState private var clock = AlarmClockTime(at: Date().addingTimeInterval(3_600))
    @ViewState private var day = Calendar.current.startOfDay(for: Date().addingTimeInterval(3_600))
    @ViewState private var days = AlarmDayRange(around: .now)
    @ViewState private var showCalendar = false
    @ViewState private var showSettings = false

    private static let timerHours = AlarmWheelColumn.numbers(0...23)
    private static let subHour = AlarmWheelColumn.numbers(0...59, padded: true)
    private static let twelveHours = AlarmWheelColumn.numbers(1...12)
    private static let twentyFourHours = AlarmWheelColumn.numbers(0...23, padded: true)

    private var countdown: Int { hours * 3_600 + minutes * 60 + seconds }
    private var usesPeriod: Bool {
        DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: locale)?.contains("a") ?? false
    }

    private var periodOptions: [AlarmWheel.Option] {
        let formatter = DateFormatter()
        formatter.locale = locale
        return [.init(value: 0, title: formatter.amSymbol), .init(value: 1, title: formatter.pmSymbol)]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .top) {
                PageTitle(title: "Alarms", detail: "Countdowns and trackpad alarms.")
                Button { showSettings = true } label: {
                    Label("Alarm settings", systemImage: "gearshape")
                }
                .buttonStyle(ActionStyle())
                .padding(.top, 13)
            }
            if let ring = model.ringing {
                Surface {
                    HStack {
                        Label(ring.alarm.title, systemImage: "alarm.fill")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(accent)
                        Spacer()
                        Button("Snooze \(model.preferences.snoozeMinutes) min") { model.snoozeAlarm() }
                            .buttonStyle(ActionStyle(primary: true))
                        Button("Dismiss") { model.dismissAlarm() }.buttonStyle(ActionStyle())
                    }
                }
            }
            composer
            upcoming
        }
        .sheet(isPresented: $showSettings) { AlarmSettingsSheet(model: model) }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
            day = max(day, Calendar.current.startOfDay(for: .now))
            days = AlarmDayRange(around: day)
        }
    }

    private var composer: some View {
        Surface {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Picker("Schedule type", selection: $mode) {
                        ForEach(Mode.allCases, id: \.self) { option in Text(option.rawValue).tag(option) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .controlSize(.large)
                    .frame(maxWidth: 320)
                    Spacer()
                    if mode == .once {
                        Button { showCalendar.toggle() } label: { Label("Calendar", systemImage: "calendar") }
                            .buttonStyle(ActionStyle())
                            .popover(isPresented: $showCalendar, arrowEdge: .bottom) {
                                DatePicker("Alarm day", selection: Binding(get: { day }, set: {
                                    selectDay($0)
                                    showCalendar = false
                                }), in: Calendar.current.startOfDay(for: .now)..., displayedComponents: .date)
                                .datePickerStyle(.graphical)
                                .labelsHidden()
                                .padding(14)
                            }
                    }
                }

                wheelDeck
                    .id(mode)

                TextField(mode == .timer ? "Timer label (optional)" : "Alarm label (optional)", text: $title)
                    .textFieldStyle(.roundedBorder)
                    .controlSize(.large)

                TimelineView(.periodic(from: .now, by: 10)) { timeline in
                    let time = fireDate(relativeTo: timeline.date)
                    HStack {
                        Text(summary(for: time, relativeTo: timeline.date))
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(muted)
                            .monospacedDigit()
                        Spacer()
                        Button(mode == .timer ? "Start timer" : "Set alarm", action: schedule)
                            .buttonStyle(ActionStyle(primary: true))
                            .disabled(time == nil)
                            .opacity(time == nil ? 0.48 : 1)
                    }
                }
            }
        }
    }

    private var wheelDeck: some View {
        HStack(alignment: .top, spacing: 7) {
            if mode == .timer {
                AlarmWheelColumn(title: "Hours", options: Self.timerHours, selection: $hours)
                AlarmWheelColumn(title: "Minutes", options: Self.subHour, selection: $minutes, wraps: true)
                AlarmWheelColumn(title: "Seconds", options: Self.subHour, selection: $seconds, wraps: true)
            } else {
                if mode == .once {
                    AlarmWheelColumn(title: "Day", options: days.options, selection: dayIndex)
                        .frame(minWidth: 175)
                    Divider().overlay(.white.opacity(0.14)).padding(.top, 14)
                }
                AlarmWheelColumn(title: "Hour", options: usesPeriod ? Self.twelveHours : Self.twentyFourHours,
                                 selection: displayHour, wraps: true)
                AlarmWheelColumn(title: "Minute", options: Self.subHour, selection: $clock.minute, wraps: true)
                if usesPeriod {
                    AlarmWheelColumn(title: "Period", options: periodOptions, selection: period)
                }
            }
        }
        .frame(maxWidth: mode == .once ? 610 : 460)
        .padding(.horizontal, 15)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity)
        .frame(height: 193)
        .background(graphite)
    }

    private var dayIndex: Binding<Int> {
        Binding(get: { days.dates.firstIndex(of: day) ?? 0 }, set: { day = days.dates[$0] })
    }

    private var displayHour: Binding<Int> {
        Binding(get: {
            if !usesPeriod { return clock.hour }
            return clock.hour % 12 == 0 ? 12 : clock.hour % 12
        }, set: { selection in
            clock.hour = usesPeriod ? (clock.hour / 12) * 12 + selection % 12 : selection
        })
    }

    private var period: Binding<Int> {
        Binding(get: { clock.hour / 12 }, set: { clock.hour = $0 * 12 + clock.hour % 12 })
    }

    private var upcoming: some View {
        Surface {
            VStack(alignment: .leading, spacing: 13) {
                HStack {
                    Text("Upcoming").font(display(27)).accessibilityAddTraits(.isHeader)
                    Spacer()
                    if mode == .timer {
                        Button("Test 10s timer") { model.addAlarm(title: "Test timer", at: Date().addingTimeInterval(10)) }
                            .buttonStyle(ActionStyle())
                    }
                }
                if model.preferences.alarms.isEmpty {
                    Text("No upcoming alarms.").font(.system(size: 13)).foregroundStyle(muted)
                }
                ForEach(model.preferences.alarms.sorted(by: { $0.date < $1.date })) { alarm in
                    Divider()
                    HStack(spacing: 11) {
                        Image(systemName: alarm.daily ? "repeat" : "clock").foregroundStyle(accent)
                            .frame(width: 20)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(alarm.title).fontWeight(.semibold)
                            Text(alarm.date.formatted(date: .abbreviated, time: .shortened) + (alarm.daily ? " · Daily" : ""))
                                .font(.system(size: 12)).foregroundStyle(muted)
                        }
                        Spacer()
                        TimelineView(.periodic(from: .now, by: 1)) { now in
                            let remaining = max(0, Int(alarm.date.timeIntervalSince(now.date).rounded(.up)))
                            if remaining < 7_200 {
                                Text(Duration.seconds(remaining).formatted(.time(pattern: .minuteSecond)))
                                    .font(.system(size: 13, weight: .medium, design: .monospaced)).foregroundStyle(accent)
                            }
                        }
                        Button(role: .destructive) {
                            model.deleteAlarm(alarm.id)
                        } label: {
                            Image(systemName: "trash").frame(width: 34, height: 34).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Delete \(alarm.title)")
                    }
                }
            }
        }
    }

    private func selectDay(_ date: Date) {
        day = Calendar.current.startOfDay(for: date)
        if !days.dates.contains(day) {
            days = AlarmDayRange(around: day)
        }
    }

    private func fireDate(relativeTo now: Date) -> Date? {
        switch mode {
        case .timer: return countdown > 0 ? now.addingTimeInterval(Double(countdown)) : nil
        case .once:
            guard let date = clock.on(day), date > now else { return nil }
            return date
        case .daily: return clock.next(after: now)
        }
    }

    private func summary(for time: Date?, relativeTo now: Date) -> String {
        guard let time else {
            return mode == .timer ? "Choose at least one second." : "Choose a future time."
        }
        if mode == .timer {
            return "Rings in " + Duration.seconds(countdown).formatted(.time(pattern: .hourMinuteSecond))
        }
        let label = Calendar.current.isDate(time, inSameDayAs: now)
            ? "Today" : time.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
        return (mode == .daily ? "Next alarm " : "Rings ") + label + ", " + time.formatted(date: .omitted, time: .shortened)
    }

    private func schedule() {
        guard let date = fireDate(relativeTo: .now) else { return }
        model.addAlarm(title: title.isEmpty && mode == .timer ? "Focus timer" : title,
                       at: date, daily: mode == .daily, dailyTime: mode == .daily ? clock : nil)
        title = ""
    }
}

private struct AlarmSettingsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var model: AppModel
    @ViewState private var minutes: Int
    @ViewState private var tapToSnooze: Bool
    @ViewState private var nativeSound: Bool
    @ViewState private var profile: AlertProfile

    private static let snoozeOptions = [1, 3, 5, 10, 15].map { AlarmWheel.Option(value: $0, title: String($0)) }

    init(model: AppModel) {
        self.model = model
        _minutes = ViewState(wrappedValue: model.preferences.snoozeMinutes)
        _tapToSnooze = ViewState(wrappedValue: model.preferences.tapToSnooze)
        _nativeSound = ViewState(wrappedValue: model.preferences.nativeAlarmSound)
        _profile = ViewState(wrappedValue: model.profile(.alarm))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Alarm settings").font(display(38)).accessibilityAddTraits(.isHeader)
            Surface {
                HStack(spacing: 19) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Snooze").font(display(25))
                        Toggle("Double-tap to snooze", isOn: $tapToSnooze)
                        Text("Tap the trackpad twice within 15 seconds of an alarm.")
                            .font(.system(size: 12)).foregroundStyle(muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                    AlarmWheelColumn(title: "Snooze minutes", options: Self.snoozeOptions, selection: $minutes, height: 105)
                        .frame(width: 124)
                        .padding(9)
                        .background(graphite)
                }
            }
            Surface {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Alarm effects").font(display(25))
                    ProfileEditor(profile: $profile) { model.preview($0) }
                    Divider()
                    HStack {
                        Toggle("Standard macOS alarm sound", isOn: $nativeSound)
                        Spacer()
                        if !model.nativeEnabled {
                            Button("Enable macOS banners") { model.requestNativeAlerts() }.buttonStyle(ActionStyle())
                        }
                    }
                }
            }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.buttonStyle(ActionStyle()).keyboardShortcut(.cancelAction)
                Button("Done") { save() }.buttonStyle(ActionStyle(primary: true)).keyboardShortcut(.defaultAction)
            }
        }
        .padding(23)
        .frame(width: 548)
        .background(canvasColor)
        .foregroundStyle(ink)
    }

    private func save() {
        if minutes != model.preferences.snoozeMinutes { model.setSnooze(minutes: minutes) }
        if tapToSnooze != model.preferences.tapToSnooze { model.setTapToSnooze(tapToSnooze) }
        if nativeSound != model.preferences.nativeAlarmSound { model.setNativeSound(nativeSound) }
        if profile != model.profile(.alarm) { model.updateProfile(profile, for: .alarm) }
        dismiss()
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
                            Text(model.recording ? "Recording…" : "Make a knock").font(display(33))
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
                    RecordingSurface(offsets: model.tapOffsets, recording: model.recording) { model.addTap() }
                    HStack {
                        Text("\(model.tapOffsets.count) \(model.tapOffsets.count == 1 ? "tap" : "taps") · \(model.tapOffsets.last ?? 0) ms")
                            .font(.system(size: 12, design: .monospaced)).foregroundStyle(muted)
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
            Text("Add a person").font(display(36))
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
                    Text(error).font(.system(size: 12)).foregroundStyle(accent)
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
        .preferredColorScheme(.light)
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
