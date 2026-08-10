import AppKit
import SwiftUI

struct CalendarEventComposer: View {
    @ObservedObject var controller: CalendarController
    @Binding var isPresented: Bool
    private let existingEvent: UpcomingCalendarEvent?

    @State private var title = ""
    @State private var startDate: Date
    @State private var endDate: Date
    @State private var calendarID: String
    @State private var errorMessage: String?
    @State private var activeDateField: ComposerDateField?
    @State private var showsCalendars = false
    @FocusState private var titleFocused: Bool

    init(
        controller: CalendarController,
        isPresented: Binding<Bool>,
        event: UpcomingCalendarEvent? = nil
    ) {
        self.controller = controller
        _isPresented = isPresented
        existingEvent = event
        let start = event?.startDate ?? Self.defaultStartDate
        _title = State(initialValue: event?.title ?? "")
        _startDate = State(initialValue: start)
        _endDate = State(initialValue: event?.endDate ?? start.addingTimeInterval(3_600))
        _calendarID = State(initialValue: event?.calendarID ?? controller.defaultCreationCalendarID ?? "")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            titleField

            HStack(spacing: 8) {
                dateField(.start)
                dateField(.end)
            }

            if let activeDateField {
                ComposerDateTimePicker(
                    date: activeDateField == .start ? startBinding : endBinding
                )
                    .transition(.opacity.combined(with: .scale(scale: 0.98, anchor: .top)))
            }

            ComposerCalendarField(
                calendars: controller.writableCalendars,
                selectedID: $calendarID,
                isExpanded: $showsCalendars,
                onExpand: { activeDateField = nil },
                allowsSelection: existingEvent == nil
            )

            Rectangle().fill(.white.opacity(0.065)).frame(height: 1)
            footer
        }
        .padding(16)
        .frame(width: 380)
        .background(Color(red: 0.028, green: 0.028, blue: 0.028))
        .preferredColorScheme(.dark)
        .onAppear {
            if calendarID.isEmpty { calendarID = controller.defaultCreationCalendarID ?? "" }
            if existingEvent == nil {
                DispatchQueue.main.async { titleFocused = true }
            }
        }
    }

    private var header: some View {
        HStack {
            Text(existingEvent == nil ? "New event" : "Edit event")
                .font(.system(size: 14, weight: .semibold))
            Spacer()
            Text(durationLabel)
                .font(.system(size: 8, weight: .semibold, design: .monospaced))
                .tracking(0.35)
                .foregroundStyle(.white.opacity(0.42))
                .padding(.horizontal, 8)
                .frame(height: 22)
                .background(.white.opacity(0.045), in: Capsule())
                .overlay { Capsule().stroke(.white.opacity(0.06), lineWidth: 1) }
        }
    }

    private var titleField: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("EVENT TITLE")
                .font(.system(size: 7, weight: .semibold, design: .monospaced))
                .tracking(0.55)
                .foregroundStyle(.white.opacity(0.34))

            TextField("What is happening?", text: $title)
                .textFieldStyle(.plain)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.white.opacity(0.92))
                .focused($titleFocused)
                .onSubmit(saveEvent)
        }
        .padding(.horizontal, 12)
        .frame(height: 54)
        .background(
            .white.opacity(titleFocused ? 0.06 : 0.032),
            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
        )
        .overlay(fieldBorder(active: titleFocused))
    }

    private var footer: some View {
        HStack(spacing: 10) {
            if let errorMessage {
                Text(errorMessage)
                    .font(.system(size: 9))
                    .foregroundStyle(.red.opacity(0.82))
                    .lineLimit(2)
            }

            Spacer(minLength: 0)

            Button {
                isPresented = false
            } label: {
                Text("Cancel")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.white.opacity(0.48))
                    .frame(width: 58, height: 30)
            }
            .buttonStyle(ComposerPressStyle())
            .keyboardShortcut(.cancelAction)

            Button(action: saveEvent) {
                ZStack {
                    if controller.isCreatingEvent {
                        ProgressView().controlSize(.mini)
                    } else {
                        Text(existingEvent == nil ? "Add event" : "Save")
                            .font(.system(size: 10, weight: .semibold))
                    }
                }
                .foregroundStyle(.black.opacity(0.88))
                .frame(width: 78, height: 30)
                .background(.white.opacity(canAdd ? 0.94 : 0.25), in: Capsule())
            }
            .buttonStyle(ComposerPressStyle())
            .keyboardShortcut(.defaultAction)
            .disabled(!canAdd || controller.isCreatingEvent)
        }
    }

    @ViewBuilder
    private func dateField(_ field: ComposerDateField) -> some View {
        let isStart = field == .start
        let value = isStart ? startDate : endDate
        ComposerDateFieldView(
            label: isStart ? "START" : "END",
            date: value,
            isExpanded: activeDateField == field
        ) {
            withAnimation(.snappy(duration: 0.22)) {
                activeDateField = activeDateField == field ? nil : field
                showsCalendars = false
            }
        }
    }

    private var startBinding: Binding<Date> {
        Binding(
            get: { startDate },
            set: { value in
                startDate = value
                endDate = value.addingTimeInterval(3_600)
            }
        )
    }

    private var endBinding: Binding<Date> {
        Binding(
            get: { endDate },
            set: { value in endDate = max(value, startDate.addingTimeInterval(300)) }
        )
    }

    private var canAdd: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            !calendarID.isEmpty && endDate > startDate
    }

    private var durationLabel: String {
        let minutes = max(0, Int(endDate.timeIntervalSince(startDate) / 60))
        if minutes < 60 { return "\(minutes) MIN" }
        let hours = minutes / 60
        let rest = minutes % 60
        return rest == 0 ? "\(hours) HOUR\(hours == 1 ? "" : "S")" : "\(hours)H \(rest)M"
    }

    private func saveEvent() {
        guard canAdd, !controller.isCreatingEvent else { return }
        errorMessage = nil

        let completion: (Result<Void, Error>) -> Void = { result in
            switch result {
            case .success: isPresented = false
            case .failure(let error): errorMessage = error.localizedDescription
            }
        }

        if let existingEvent {
            controller.updateEvent(
                eventID: existingEvent.googleEventID,
                title: title,
                startDate: startDate,
                endDate: endDate,
                calendarID: existingEvent.calendarID,
                preserveAllDay: existingEvent.isAllDay &&
                    startDate == existingEvent.startDate &&
                    endDate == existingEvent.endDate,
                completion: completion
            )
        } else {
            controller.createEvent(
                title: title,
                startDate: startDate,
                endDate: endDate,
                calendarID: calendarID,
                completion: completion
            )
        }
    }

    private func fieldBorder(active: Bool) -> some View {
        RoundedRectangle(cornerRadius: 10, style: .continuous)
            .stroke(.white.opacity(active ? 0.15 : 0.06), lineWidth: 1)
    }

    private static var defaultStartDate: Date {
        let seconds = Date().addingTimeInterval(15 * 60).timeIntervalSince1970
        return Date(timeIntervalSince1970: ceil(seconds / 900) * 900)
    }
}

private enum ComposerDateField {
    case start
    case end
}

private struct ComposerLabel: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 8, weight: .semibold, design: .monospaced))
            .tracking(0.55)
            .foregroundStyle(.white.opacity(0.34))
            .frame(width: 54, alignment: .leading)
    }
}

private struct ComposerDateFieldView: View {
    let label: String
    let date: Date
    let isExpanded: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(label)
                        .font(.system(size: 7, weight: .semibold, design: .monospaced))
                        .tracking(0.55)
                        .foregroundStyle(.white.opacity(0.34))
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 6, weight: .bold))
                        .foregroundStyle(.white.opacity(0.24))
                        .rotationEffect(.degrees(isExpanded ? 180 : 0))
                }

                HStack(spacing: 5) {
                    Text(date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.white.opacity(0.72))
                        .lineLimit(1)
                    Spacer(minLength: 2)
                    Text(date.formatted(date: .omitted, time: .shortened))
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.94))
                }
            }
            .padding(.horizontal, 11)
            .frame(maxWidth: .infinity, minHeight: 55)
            .background(.white.opacity(isExpanded ? 0.06 : 0.032), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(.white.opacity(isExpanded ? 0.15 : 0.06), lineWidth: 1)
            }
        }
        .buttonStyle(ComposerPressStyle())
    }
}

private struct ComposerDateTimePicker: View {
    @Binding var date: Date
    @State private var visibleMonth: Date
    @State private var timeText: String
    @State private var timeInputIsInvalid = false
    @FocusState private var timeInputFocused: Bool

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 7)

    init(date: Binding<Date>) {
        _date = date
        _visibleMonth = State(initialValue: Self.monthStart(date.wrappedValue))
        _timeText = State(initialValue: Self.formattedTime(date.wrappedValue))
    }

    var body: some View {
        VStack(spacing: 8) {
            monthHeader
            calendarGrid
            timeControls
        }
        .padding(10)
        .background(.white.opacity(0.035), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .stroke(.white.opacity(0.075), lineWidth: 1)
        }
        .onChange(of: date) { _, newDate in
            if !timeInputFocused {
                timeText = Self.formattedTime(newDate)
                timeInputIsInvalid = false
            }
        }
        .onChange(of: timeInputFocused) { _, isFocused in
            if !isFocused { commitTypedTime() }
        }
    }

    private var monthHeader: some View {
        HStack(spacing: 7) {
            Button("Today") { selectDay(Date()) }
                .font(.system(size: 8, weight: .semibold))
                .foregroundStyle(.white.opacity(0.48))
                .buttonStyle(.plain)
            Spacer()
            Text(visibleMonth.formatted(.dateTime.month(.wide).year()))
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.white.opacity(0.80))
            Spacer()
            ComposerIconButton(icon: "chevron.left") { moveMonth(-1) }
            ComposerIconButton(icon: "chevron.right") { moveMonth(1) }
        }
    }

    private var calendarGrid: some View {
        LazyVGrid(columns: columns, spacing: 4) {
            ForEach(weekdaySymbols, id: \.self) { symbol in
                Text(symbol.uppercased())
                    .font(.system(size: 7, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.22))
                    .frame(height: 13)
            }
            ForEach(gridDates, id: \.self) { day in dayButton(day) }
        }
    }

    private var timeControls: some View {
        HStack(spacing: 7) {
            Text("TIME")
                .font(.system(size: 8, weight: .semibold, design: .monospaced))
                .tracking(0.5)
                .foregroundStyle(.white.opacity(0.26))
            Spacer()
            ComposerTimeButton(text: "−1h") { shiftTime(-3_600) }
            ComposerTimeButton(icon: "minus") { shiftTime(-900) }
            TextField("HH:MM", text: $timeText)
                .textFieldStyle(.plain)
                .font(.system(size: 13, weight: .semibold, design: .monospaced))
                .foregroundStyle(.white.opacity(0.94))
                .multilineTextAlignment(.center)
                .frame(width: 58, height: 24)
                .background(.white.opacity(timeInputFocused ? 0.085 : 0.045), in: RoundedRectangle(cornerRadius: 6))
                .overlay {
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(
                            timeInputIsInvalid
                                ? Color.red.opacity(0.72)
                                : Color.white.opacity(timeInputFocused ? 0.18 : 0.06),
                            lineWidth: 1
                        )
                }
                .focused($timeInputFocused)
                .onSubmit(commitTypedTime)
                .help("Type time as HH:MM and press Return")
            ComposerTimeButton(icon: "plus") { shiftTime(900) }
            ComposerTimeButton(text: "+1h") { shiftTime(3_600) }
        }
        .padding(.top, 2)
    }

    private func dayButton(_ day: Date) -> some View {
        let calendar = Foundation.Calendar.current
        let selected = calendar.isDate(day, inSameDayAs: date)
        let today = calendar.isDateInToday(day)
        let currentMonth = calendar.isDate(day, equalTo: visibleMonth, toGranularity: .month)

        return Button { selectDay(day) } label: {
            Text("\(calendar.component(.day, from: day))")
                .font(.system(size: 9, weight: selected ? .bold : .medium, design: .monospaced))
                .foregroundStyle(selected ? .black.opacity(0.90) : .white.opacity(currentMonth ? 0.68 : 0.20))
                .frame(width: 24, height: 24)
                .background(selected ? Color.white.opacity(0.94) : .clear, in: Circle())
                .overlay {
                    if today && !selected { Circle().stroke(.white.opacity(0.28), lineWidth: 1) }
                }
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(ComposerPressStyle())
    }

    private var gridDates: [Date] {
        let calendar = Foundation.Calendar.current
        let start = Self.monthStart(visibleMonth)
        let weekday = calendar.component(.weekday, from: start)
        let offset = (weekday - calendar.firstWeekday + 7) % 7
        let first = calendar.date(byAdding: .day, value: -offset, to: start) ?? start
        return (0..<42).compactMap { calendar.date(byAdding: .day, value: $0, to: first) }
    }

    private var weekdaySymbols: [String] {
        let calendar = Foundation.Calendar.current
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        let offset = max(0, min(symbols.count - 1, calendar.firstWeekday - 1))
        return Array(symbols[offset...]) + Array(symbols[..<offset])
    }

    private func selectDay(_ day: Date) {
        let calendar = Foundation.Calendar.current
        let time = calendar.dateComponents([.hour, .minute, .second], from: date)
        var components = calendar.dateComponents([.year, .month, .day], from: day)
        components.hour = time.hour
        components.minute = time.minute
        components.second = time.second
        if let value = calendar.date(from: components) {
            date = value
            visibleMonth = Self.monthStart(value)
        }
    }

    private func moveMonth(_ amount: Int) {
        let calendar = Foundation.Calendar.current
        if let value = calendar.date(byAdding: .month, value: amount, to: visibleMonth) {
            visibleMonth = Self.monthStart(value)
        }
    }

    private func shiftTime(_ seconds: TimeInterval) {
        date = date.addingTimeInterval(seconds)
        visibleMonth = Self.monthStart(date)
        timeText = Self.formattedTime(date)
        timeInputIsInvalid = false
    }

    private func commitTypedTime() {
        guard let typedTime = Self.parseTime(timeText) else {
            timeInputIsInvalid = true
            return
        }

        let calendar = Foundation.Calendar.current
        var components = calendar.dateComponents([.year, .month, .day], from: date)
        components.hour = typedTime.hour
        components.minute = typedTime.minute
        components.second = 0
        guard let newDate = calendar.date(from: components) else {
            timeInputIsInvalid = true
            return
        }

        date = newDate
        visibleMonth = Self.monthStart(newDate)
        timeText = Self.formattedTime(newDate)
        timeInputIsInvalid = false
    }

    private static func parseTime(_ input: String) -> (hour: Int, minute: Int)? {
        let value = input
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ".", with: ":")

        let hour: Int
        let minute: Int
        if value.contains(":") {
            let parts = value.split(separator: ":", omittingEmptySubsequences: false)
            guard parts.count == 2,
                  let parsedHour = Int(parts[0]),
                  let parsedMinute = Int(parts[1]) else { return nil }
            hour = parsedHour
            minute = parsedMinute
        } else {
            guard value.allSatisfy(\.isNumber), (1...4).contains(value.count) else { return nil }
            if value.count <= 2 {
                guard let parsedHour = Int(value) else { return nil }
                hour = parsedHour
                minute = 0
            } else {
                let minuteStart = value.index(value.endIndex, offsetBy: -2)
                guard let parsedHour = Int(value[..<minuteStart]),
                      let parsedMinute = Int(value[minuteStart...]) else { return nil }
                hour = parsedHour
                minute = parsedMinute
            }
        }

        guard (0...23).contains(hour), (0...59).contains(minute) else { return nil }
        return (hour, minute)
    }

    private static func formattedTime(_ date: Date) -> String {
        let components = Foundation.Calendar.current.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", components.hour ?? 0, components.minute ?? 0)
    }

    private static func monthStart(_ date: Date) -> Date {
        let calendar = Foundation.Calendar.current
        return calendar.date(from: calendar.dateComponents([.year, .month], from: date)) ?? date
    }
}

private struct ComposerCalendarField: View {
    let calendars: [CalendarDescriptor]
    @Binding var selectedID: String
    @Binding var isExpanded: Bool
    let onExpand: () -> Void
    let allowsSelection: Bool

    var body: some View {
        VStack(spacing: 4) {
            fieldButton
            if isExpanded { calendarList.transition(.opacity.combined(with: .move(edge: .top))) }
        }
    }

    private var fieldButton: some View {
        Button {
            withAnimation(.snappy(duration: 0.22)) {
                isExpanded.toggle()
                if isExpanded { onExpand() }
            }
        } label: {
            HStack(spacing: 10) {
                ComposerLabel(text: "CALENDAR")
                if let selectedCalendar {
                    Circle().fill(Color(nsColor: selectedCalendar.color)).frame(width: 7, height: 7)
                    Text(selectedCalendar.title)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.white.opacity(0.84))
                        .lineLimit(1)
                } else {
                    Text("Choose calendar")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.white.opacity(0.35))
                }
                Spacer(minLength: 0)
                if allowsSelection {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 7, weight: .bold))
                        .foregroundStyle(.white.opacity(0.28))
                        .rotationEffect(.degrees(isExpanded ? 180 : 0))
                }
            }
            .padding(.horizontal, 11)
            .frame(height: 36)
            .background(.white.opacity(isExpanded ? 0.06 : 0.032), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(.white.opacity(isExpanded ? 0.15 : 0.06), lineWidth: 1)
            }
        }
        .buttonStyle(ComposerPressStyle())
        .disabled(!allowsSelection)
    }

    private var calendarList: some View {
        ScrollView {
            LazyVStack(spacing: 3) {
                ForEach(calendars) { calendar in
                    Button {
                        selectedID = calendar.id
                        withAnimation(.snappy(duration: 0.18)) { isExpanded = false }
                    } label: {
                        HStack(spacing: 9) {
                            Circle().fill(Color(nsColor: calendar.color)).frame(width: 7, height: 7)
                            Text(calendar.title)
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(.white.opacity(0.78))
                                .lineLimit(1)
                            Spacer()
                            if selectedID == calendar.id {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 8, weight: .bold))
                                    .foregroundStyle(.white.opacity(0.72))
                            }
                        }
                        .padding(.horizontal, 10)
                        .frame(height: 29)
                        .background(.white.opacity(selectedID == calendar.id ? 0.075 : 0.025), in: RoundedRectangle(cornerRadius: 7))
                    }
                    .buttonStyle(ComposerPressStyle())
                }
            }
        }
        .scrollIndicators(.never)
        .frame(height: CGFloat(min(calendars.count, 3)) * 32)
        .padding(4)
        .background(.white.opacity(0.03), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 10).stroke(.white.opacity(0.07), lineWidth: 1) }
    }

    private var selectedCalendar: CalendarDescriptor? {
        calendars.first(where: { $0.id == selectedID })
    }
}

private struct ComposerIconButton: View {
    let icon: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 8, weight: .bold))
                .foregroundStyle(.white.opacity(0.48))
                .frame(width: 22, height: 22)
                .background(.white.opacity(0.055), in: Circle())
        }
        .buttonStyle(ComposerPressStyle())
    }
}

private struct ComposerTimeButton: View {
    let text: String?
    let icon: String?
    let action: () -> Void

    init(text: String, action: @escaping () -> Void) {
        self.text = text
        self.icon = nil
        self.action = action
    }

    init(icon: String, action: @escaping () -> Void) {
        self.text = nil
        self.icon = icon
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Group {
                if let text { Text(text).font(.system(size: 8, weight: .semibold, design: .monospaced)) }
                if let icon { Image(systemName: icon).font(.system(size: 7, weight: .bold)) }
            }
            .foregroundStyle(.white.opacity(0.52))
            .frame(width: text == nil ? 22 : 29, height: 22)
            .background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(ComposerPressStyle())
    }
}

private struct ComposerPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.60 : 1)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.easeOut(duration: 0.11), value: configuration.isPressed)
    }
}
