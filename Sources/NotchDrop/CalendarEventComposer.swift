import AppKit
import SwiftUI

struct CalendarEventComposer: View {
    @ObservedObject var controller: CalendarController
    @Binding var isPresented: Bool

    @State private var title = ""
    @State private var startDate: Date
    @State private var endDate: Date
    @State private var calendarID: String
    @State private var errorMessage: String?
    @State private var activeDateField: ComposerDateField?
    @State private var showsCalendars = false
    @FocusState private var titleFocused: Bool

    init(controller: CalendarController, isPresented: Binding<Bool>) {
        self.controller = controller
        _isPresented = isPresented
        let start = Self.defaultStartDate
        _startDate = State(initialValue: start)
        _endDate = State(initialValue: start.addingTimeInterval(3_600))
        _calendarID = State(initialValue: controller.defaultCreationCalendarID ?? "")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            titleField
            dateField(.start)

            if activeDateField == .start {
                ComposerDateTimePicker(date: startBinding)
                    .transition(.opacity.combined(with: .scale(scale: 0.98, anchor: .top)))
            }

            dateField(.end)

            if activeDateField == .end {
                ComposerDateTimePicker(date: endBinding)
                    .transition(.opacity.combined(with: .scale(scale: 0.98, anchor: .top)))
            }

            ComposerCalendarField(
                calendars: controller.writableCalendars,
                selectedID: $calendarID,
                isExpanded: $showsCalendars,
                onExpand: { activeDateField = nil }
            )

            Rectangle().fill(.white.opacity(0.08)).frame(height: 1)
            footer
        }
        .padding(14)
        .frame(width: 350)
        .background(Color(red: 0.035, green: 0.035, blue: 0.035))
        .preferredColorScheme(.dark)
        .onAppear {
            if calendarID.isEmpty { calendarID = controller.defaultCreationCalendarID ?? "" }
            DispatchQueue.main.async { titleFocused = true }
        }
    }

    private var header: some View {
        HStack {
            Text("New event").font(.system(size: 15, weight: .semibold))
            Spacer()
            Text(durationLabel)
                .font(.system(size: 8, weight: .medium, design: .monospaced))
                .tracking(0.5)
                .foregroundStyle(.white.opacity(0.28))
        }
    }

    private var titleField: some View {
        HStack(spacing: 10) {
            ComposerLabel(text: "TITLE")
            TextField("What is happening?", text: $title)
                .textFieldStyle(.plain)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(0.90))
                .focused($titleFocused)
                .onSubmit(addEvent)
        }
        .padding(.horizontal, 11)
        .frame(height: 38)
        .background(fieldBackground(active: titleFocused))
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

            Button(action: addEvent) {
                ZStack {
                    if controller.isCreatingEvent {
                        ProgressView().controlSize(.mini)
                    } else {
                        Text("Add event").font(.system(size: 10, weight: .semibold))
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
                let duration = max(300, endDate.timeIntervalSince(startDate))
                startDate = value
                if endDate <= value { endDate = value.addingTimeInterval(duration) }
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

    private func addEvent() {
        guard canAdd, !controller.isCreatingEvent else { return }
        errorMessage = nil
        controller.createEvent(
            title: title,
            startDate: startDate,
            endDate: endDate,
            calendarID: calendarID
        ) { result in
            switch result {
            case .success: isPresented = false
            case .failure(let error): errorMessage = error.localizedDescription
            }
        }
    }

    private func fieldBackground(active: Bool) -> some ShapeStyle {
        Color.white.opacity(active ? 0.075 : 0.05)
    }

    private func fieldBorder(active: Bool) -> some View {
        RoundedRectangle(cornerRadius: 10, style: .continuous)
            .stroke(.white.opacity(active ? 0.16 : 0.075), lineWidth: 1)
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
            .foregroundStyle(.white.opacity(0.28))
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
            HStack(spacing: 10) {
                ComposerLabel(text: label)
                Text(date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.white.opacity(0.82))
                Spacer(minLength: 0)
                Text(date.formatted(date: .omitted, time: .shortened))
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.90))
                Image(systemName: "chevron.down")
                    .font(.system(size: 7, weight: .bold))
                    .foregroundStyle(.white.opacity(0.28))
                    .rotationEffect(.degrees(isExpanded ? 180 : 0))
            }
            .padding(.horizontal, 11)
            .frame(height: 38)
            .background(.white.opacity(isExpanded ? 0.075 : 0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(.white.opacity(isExpanded ? 0.16 : 0.075), lineWidth: 1)
            }
        }
        .buttonStyle(ComposerPressStyle())
    }
}

private struct ComposerDateTimePicker: View {
    @Binding var date: Date
    @State private var visibleMonth: Date

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 7)

    init(date: Binding<Date>) {
        _date = date
        _visibleMonth = State(initialValue: Self.monthStart(date.wrappedValue))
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
            Text(date.formatted(date: .omitted, time: .shortened))
                .font(.system(size: 13, weight: .semibold, design: .monospaced))
                .foregroundStyle(.white.opacity(0.94))
                .frame(minWidth: 54)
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
                Image(systemName: "chevron.down")
                    .font(.system(size: 7, weight: .bold))
                    .foregroundStyle(.white.opacity(0.28))
                    .rotationEffect(.degrees(isExpanded ? 180 : 0))
            }
            .padding(.horizontal, 11)
            .frame(height: 38)
            .background(.white.opacity(isExpanded ? 0.075 : 0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(.white.opacity(isExpanded ? 0.16 : 0.075), lineWidth: 1)
            }
        }
        .buttonStyle(ComposerPressStyle())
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
