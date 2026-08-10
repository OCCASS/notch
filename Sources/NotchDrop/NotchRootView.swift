import AppKit
import SwiftUI

struct NotchRootView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var state: PanelState

    let onHoverChanged: (Bool) -> Void
    let onModalPresentationChanged: (Bool) -> Void

    var body: some View {
        ZStack(alignment: .top) {
            BottomRoundedRectangle(radius: state.isExpanded ? 28 : 16)
                .fill(Color.black)
                .overlay {
                    BottomRoundedRectangle(radius: state.isExpanded ? 28 : 16)
                        .stroke(Color.white.opacity(state.isExpanded ? 0.13 : 0.08), lineWidth: 1)
                }

            if state.isExpanded {
                expandedContent
                    .opacity(state.contentVisible ? 1 : 0)
                    .offset(y: state.contentVisible ? 0 : -4)
                    .transition(.identity)
            } else {
                CollapsedNotchView(
                    music: model.music,
                    screenshotCount: model.screenshots.items.count,
                    activeTaskCount: model.todos.items.count,
                    hasHardwareNotch: state.hasHardwareNotch
                )
                    .transition(.opacity)
            }

            if let toast = model.toast, state.isExpanded {
                ToastView(message: toast)
                    .padding(.bottom, 15)
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .onHover(perform: onHoverChanged)
        .preferredColorScheme(.dark)
    }

    private var expandedContent: some View {
        VStack(spacing: 8) {
            HStack {
                Spacer(minLength: 0)
                TopTabBar(state: state)
                Spacer(minLength: 0)
            }
            .frame(height: 32)

            Group {
                switch state.selectedTab {
                case .music:
                    MusicView(music: model.music)
                case .screenshots:
                    ScreenshotsView(
                        store: model.screenshots,
                        notify: model.showToast
                    )
                case .clipboard:
                    ClipboardView(store: model.clipboard, notify: model.showToast)
                case .todo:
                    TodoView(store: model.todos)
                case .calendar:
                    CalendarView(
                        controller: model.calendar,
                        onModalPresentationChanged: onModalPresentationChanged
                    )
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(.top, state.hasHardwareNotch ? state.topChromeHeight : 0)
        .padding(.horizontal, 18)
        .padding(.bottom, 11)
    }
}

private struct BottomRoundedRectangle: Shape {
    let radius: CGFloat

    func path(in rect: CGRect) -> Path {
        let r = min(radius, min(rect.width / 2, rect.height))
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - r))
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX - r, y: rect.maxY),
            control: CGPoint(x: rect.maxX, y: rect.maxY)
        )
        path.addLine(to: CGPoint(x: rect.minX + r, y: rect.maxY))
        path.addQuadCurve(
            to: CGPoint(x: rect.minX, y: rect.maxY - r),
            control: CGPoint(x: rect.minX, y: rect.maxY)
        )
        path.closeSubpath()
        return path
    }
}

private struct CollapsedNotchView: View {
    @ObservedObject var music: MusicController
    let screenshotCount: Int
    let activeTaskCount: Int
    let hasHardwareNotch: Bool

    var body: some View {
        Group {
            if !hasHardwareNotch {
                compactExternalStatus
            } else {
                ZStack(alignment: .bottom) {
                    HStack {
                        MiniWaveform(isActive: music.isPlaying)
                            .frame(width: 20, height: 12)
                            .accessibilityLabel(
                                music.isPlaying ? "Music playing" : "Music paused"
                            )

                        Spacer()

                        if screenshotCount > 0 {
                            Text("\(screenshotCount)")
                                .font(.system(size: 9, weight: .medium, design: .monospaced))
                                .foregroundStyle(.white.opacity(0.55))
                        } else {
                            Circle()
                                .fill(.white.opacity(0.34))
                                .frame(width: 4, height: 4)
                        }
                    }
                    .padding(.horizontal, 15)
                    .frame(maxHeight: .infinity)

                    Capsule()
                        .fill(.white.opacity(0.78))
                        .frame(width: 34, height: 2)
                        .padding(.bottom, 5)
                }
            }
        }
    }

    private var compactExternalStatus: some View {
        HStack(spacing: 5) {
            CompactArtwork(image: music.artwork)

            VStack(alignment: .leading, spacing: 1) {
                Text(music.title)
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.92))
                    .lineLimit(1)

                Text(music.artist)
                    .font(.system(size: 7, weight: .medium))
                    .foregroundStyle(.white.opacity(0.38))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            MiniWaveform(isActive: music.isPlaying)
                .frame(width: 12, height: 12)
                .accessibilityLabel(music.isPlaying ? "Music playing" : "Music paused")

            TodoCountBadge(count: activeTaskCount)
        }
        .padding(.horizontal, 6)
        .frame(maxHeight: .infinity)
        .animation(.easeOut(duration: 0.20), value: music.title)
        .animation(.snappy(duration: 0.22), value: activeTaskCount)
    }
}

private struct TodoCountBadge: View {
    let count: Int

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: "checkmark")
                .font(.system(size: 8, weight: .bold))

            Text(count > 99 ? "99+" : "\(count)")
                .font(.system(size: 11, weight: .bold, design: .monospaced))
        }
        .foregroundStyle(.white.opacity(count > 0 ? 0.96 : 0.48))
        .padding(.horizontal, 7)
        .frame(minWidth: 34)
        .frame(height: 22)
        .background(.white.opacity(count > 0 ? 0.13 : 0.07), in: Capsule())
        .overlay {
            Capsule().stroke(.white.opacity(count > 0 ? 0.16 : 0.09), lineWidth: 1)
        }
        .accessibilityLabel("\(count) active tasks")
    }
}

private struct CompactArtwork: View {
    let image: NSImage?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(.white.opacity(0.08))

            if let image {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: "music.note")
                    .font(.system(size: 8, weight: .medium))
                    .foregroundStyle(.white.opacity(0.48))
            }
        }
        .frame(width: 20, height: 20)
        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .stroke(.white.opacity(0.10), lineWidth: 1)
        }
    }
}

private struct MiniWaveform: View {
    let isActive: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: isActive ? 0.24 : 1)) { context in
            let step = Int(context.date.timeIntervalSinceReferenceDate * 5)
            HStack(alignment: .center, spacing: 2) {
                ForEach(0..<4, id: \.self) { index in
                    Capsule()
                        .fill(.white.opacity(isActive ? 0.85 : 0.35))
                        .frame(width: 2, height: isActive ? CGFloat(4 + ((step + index * 2) % 4) * 2) : 3)
                }
            }
            .frame(maxHeight: .infinity)
        }
    }
}

private struct TopTabBar: View {
    @ObservedObject var state: PanelState
    @Namespace private var selection

    var body: some View {
        HStack(spacing: 3) {
            ForEach(PanelTab.allCases) { tab in
                Button {
                    withAnimation(.snappy(duration: 0.24)) { state.selectedTab = tab }
                } label: {
                    ZStack {
                        Color.white.opacity(0.001)
                        Image(systemName: tab.icon)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.white.opacity(state.selectedTab == tab ? 0.95 : 0.45))
                    }
                    .frame(width: 32, height: 26)
                    .contentShape(Rectangle())
                    .background {
                        if state.selectedTab == tab {
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(.white.opacity(0.12))
                                .overlay {
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .stroke(.white.opacity(0.10), lineWidth: 1)
                                }
                                .matchedGeometryEffect(id: "active-section", in: selection)
                        }
                    }
                }
                .buttonStyle(.plain)
                .help(tab.title)
            }
        }
        .padding(3)
        .background(.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .stroke(.white.opacity(0.075), lineWidth: 1)
        }
    }
}

private struct MusicView: View {
    @ObservedObject var music: MusicController

    var body: some View {
        GeometryReader { geometry in
            HStack(spacing: 20) {
                AlbumArtwork(image: music.artwork, isPlaying: music.isPlaying)
                    .frame(
                        width: geometry.size.height,
                        height: geometry.size.height
                    )
                    .clipped()

                VStack(alignment: .leading, spacing: 0) {
                    Text(music.title)
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.96))
                        .lineLimit(1)

                    Text(sourceName)
                        .font(.system(size: 9, weight: .medium, design: .monospaced))
                        .tracking(0.7)
                        .foregroundStyle(.white.opacity(0.34))
                        .lineLimit(1)
                        .padding(.top, 5)

                    Spacer(minLength: 8)

                    HStack(spacing: 12) {
                        PlayerButton(icon: "backward.fill", size: 11, action: music.previous)
                        PlayerButton(
                            icon: music.isPlaying ? "pause.fill" : "play.fill",
                            size: 14,
                            emphasized: true,
                            action: music.playPause
                        )
                        PlayerButton(icon: "forward.fill", size: 11, action: music.next)
                    }

                    Spacer(minLength: 8)

                    GeometryReader { proxy in
                        ZStack(alignment: .leading) {
                            Capsule().fill(.white.opacity(0.10))
                            Capsule()
                                .fill(.white.opacity(0.78))
                                .frame(width: max(3, proxy.size.width * music.progress))
                        }
                    }
                    .frame(height: 3)
                    .animation(.linear(duration: 0.35), value: music.progress)

                    HStack {
                        Text(time(music.position))
                        Spacer()
                        Text(time(music.duration))
                    }
                    .font(.system(size: 8, weight: .regular, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.30))
                    .padding(.top, 5)
                }
                .padding(.vertical, 2)
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
    }

    private var sourceName: String {
        music.source
    }

    private func time(_ value: Double) -> String {
        guard value.isFinite, value > 0 else { return "0:00" }
        return String(format: "%d:%02d", Int(value) / 60, Int(value) % 60)
    }
}

private struct AlbumArtwork: View {
    let image: NSImage?
    let isPlaying: Bool

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(.white.opacity(0.055))

                if let image {
                    Image(nsImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(
                            width: geometry.size.width,
                            height: geometry.size.height
                        )
                        .clipped()
                } else {
                    ZStack {
                        Circle()
                            .stroke(.white.opacity(0.17), lineWidth: 1)
                            .frame(width: 82, height: 82)
                        Circle()
                            .stroke(.white.opacity(0.10), lineWidth: 1)
                            .frame(width: 58, height: 58)
                        Circle()
                            .fill(.white.opacity(isPlaying ? 0.9 : 0.42))
                            .frame(width: 11, height: 11)
                            .shadow(color: .white.opacity(isPlaying ? 0.32 : 0), radius: 9)
                    }
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .stroke(.white.opacity(0.12), lineWidth: 1)
            }
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

private struct PlayerButton: View {
    let icon: String
    let size: CGFloat
    var emphasized = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                Color.white.opacity(0.001)
                Image(systemName: icon)
                    .font(.system(size: size, weight: .semibold))
                    .foregroundStyle(emphasized ? .black : .white.opacity(0.74))
            }
            .frame(width: emphasized ? 42 : 32, height: emphasized ? 42 : 32)
            .background(.white.opacity(emphasized ? 0.94 : 0.055), in: Circle())
            .overlay {
                if !emphasized {
                    Circle().stroke(.white.opacity(0.08), lineWidth: 1)
                }
            }
            .contentShape(Circle())
        }
        .buttonStyle(QuietButtonStyle())
    }
}

private struct ScreenshotsView: View {
    @ObservedObject var store: ScreenshotStore
    let notify: (String) -> Void

    @State private var confirmTrash = false

    var body: some View {
        VStack(spacing: 8) {
            if store.items.isEmpty {
                EmptyState(
                    icon: "camera.viewfinder",
                    title: "Your screenshots land here",
                    subtitle: "Copy a screenshot and it will appear here."
                )
            } else {
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 8) {
                        ForEach(store.items) { item in
                            ScreenshotCard(item: item, store: store, notify: notify)
                        }
                    }
                    .padding(.vertical, 1)
                }
                .scrollIndicators(.never)
            }

            HStack(spacing: 10) {
                DragAllScreenshots(urls: store.items.map(\.url))

                Button {
                    store.moveAllWithPicker { count in
                        if count > 0 { notify("Moved \(count) screenshot\(count == 1 ? "" : "s")") }
                    }
                } label: {
                    Label("Move all", systemImage: "folder")
                }
                .buttonStyle(FooterButtonStyle())
                .disabled(store.items.isEmpty)

                Button { confirmTrash = true } label: {
                    Label("Move to Trash", systemImage: "trash")
                }
                .buttonStyle(FooterButtonStyle())
                .disabled(store.items.isEmpty)

                Spacer()

                Text("DRAG TO EXPORT")
                    .font(.system(size: 8, weight: .medium, design: .monospaced))
                    .tracking(0.7)
                    .foregroundStyle(.white.opacity(0.25))
            }
        }
        .alert("Move every screenshot to Trash?", isPresented: $confirmTrash) {
            Button("Cancel", role: .cancel) {}
            Button("Move to Trash", role: .destructive) {
                let count = store.trashAll()
                notify("Moved \(count) to Trash")
            }
        } message: {
            Text("You can recover them from the macOS Trash.")
        }
    }

}

private struct ScreenshotCard: View {
    let item: ScreenshotItem
    @ObservedObject var store: ScreenshotStore
    let notify: (String) -> Void
    @State private var isHovered = false

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            if let image = NSImage(contentsOf: item.url) {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 148, height: 68)
                    .clipped()
            } else {
                Color.white.opacity(0.04)
                    .frame(width: 148, height: 68)
            }

            LinearGradient(
                colors: [.clear, .black.opacity(0.58)],
                startPoint: .top,
                endPoint: .bottom
            )

            Text(item.createdAt.formatted(date: .omitted, time: .shortened))
                .font(.system(size: 8, weight: .medium, design: .monospaced))
                .foregroundStyle(.white.opacity(0.76))
                .padding(8)
        }
        .frame(width: 148, height: 68)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(.white.opacity(0.12), lineWidth: 1)
        }
        .overlay(alignment: .topTrailing) {
            if isHovered {
                Button {
                    if store.trash(item) { notify("Moved to Trash") }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(.white.opacity(0.90))
                        .frame(width: 21, height: 21)
                        .background(.black.opacity(0.78), in: Circle())
                        .overlay {
                            Circle().stroke(.white.opacity(0.16), lineWidth: 1)
                        }
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help("Move to Trash")
                .padding(5)
                .transition(.opacity.combined(with: .scale(scale: 0.82)))
            }
        }
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.13)) {
                isHovered = hovering
            }
        }
        .onTapGesture { NSWorkspace.shared.open(item.url) }
        .onDrag { NSItemProvider(contentsOf: item.url) ?? NSItemProvider() }
        .contextMenu {
            Button("Open") { NSWorkspace.shared.open(item.url) }
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
            Divider()
            Button("Move…") {
                store.move(item, withPicker: { success in if success { notify("Screenshot moved") } })
            }
            Button("Move to Trash", role: .destructive) {
                if store.trash(item) { notify("Moved to Trash") }
            }
        }
    }
}

private struct DragAllScreenshots: View {
    let urls: [URL]

    var body: some View {
        ZStack {
            Label("Drag all", systemImage: "square.stack.3d.up")
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(.white.opacity(urls.isEmpty ? 0.22 : 0.52))
                .allowsHitTesting(false)

            if !urls.isEmpty {
                MultiFileDragSurface(urls: urls)
            }
        }
        .frame(width: 68, height: 18)
        .contentShape(Rectangle())
        .help(urls.isEmpty ? "No screenshots to drag" : "Drag every screenshot")
    }
}

private struct TodoView: View {
    @ObservedObject var store: TodoStore

    @State private var draft = ""
    @FocusState private var inputFocused: Bool

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "plus")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.32))

                TextField("What needs doing?", text: $draft)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.90))
                    .focused($inputFocused)
                    .onSubmit(addTask)

                Button(action: addTask) {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(.black.opacity(canAdd ? 0.90 : 0.35))
                        .frame(width: 22, height: 22)
                        .background(.white.opacity(canAdd ? 0.92 : 0.18), in: Circle())
                        .contentShape(Circle())
                }
                .buttonStyle(QuietButtonStyle())
                .disabled(!canAdd)
                .help("Add task")
            }
            .padding(.horizontal, 10)
            .frame(height: 34)
            .background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(.white.opacity(inputFocused ? 0.15 : 0.08), lineWidth: 1)
            }
            .animation(.easeOut(duration: 0.16), value: inputFocused)

            if store.items.isEmpty {
                EmptyState(
                    icon: "checkmark.circle",
                    title: "All clear",
                    subtitle: "Type a task and press Return."
                )
            } else {
                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(store.items) { item in
                            TodoRow(item: item, store: store)
                        }
                    }
                    .padding(.bottom, 2)
                }
                .scrollIndicators(.never)
            }
        }
        .onAppear {
            DispatchQueue.main.async {
                inputFocused = true
            }
        }
    }

    private var canAdd: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func addTask() {
        guard store.add(draft) else { return }
        draft = ""
        inputFocused = true
    }
}

private struct TodoRow: View {
    let item: TodoItem
    @ObservedObject var store: TodoStore

    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 7) {
            Button {
                withAnimation(.snappy(duration: 0.22)) {
                    store.complete(item)
                }
            } label: {
                ZStack {
                    Color.white.opacity(0.001)

                    Circle()
                        .stroke(.white.opacity(isHovered ? 0.56 : 0.28), lineWidth: 1)
                        .frame(width: 14, height: 14)
                }
                .frame(width: 28, height: 34)
                .contentShape(Rectangle())
            }
            .buttonStyle(QuietButtonStyle())
            .help("Mark complete")

            Text(item.title)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(0.84))
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)

            if isHovered {
                Button {
                    withAnimation(.snappy(duration: 0.22)) {
                        store.remove(item)
                    }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 8, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.38))
                        .frame(width: 28, height: 34)
                        .contentShape(Rectangle())
                }
                .buttonStyle(QuietButtonStyle())
                .help("Remove task")
                .transition(.opacity)
            }
        }
        .padding(.leading, 1)
        .padding(.trailing, isHovered ? 1 : 10)
        .frame(height: 36)
        .background(
            .white.opacity(isHovered ? 0.065 : 0.035),
            in: RoundedRectangle(cornerRadius: 9, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .stroke(.white.opacity(isHovered ? 0.09 : 0.055), lineWidth: 1)
        }
        .contentShape(Rectangle())
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.13)) {
                isHovered = hovering
            }
        }
        .contextMenu {
            Button("Mark complete") { store.complete(item) }
            Button("Remove", role: .destructive) { store.remove(item) }
        }
    }
}

private struct CalendarOAuthSetupView: View {
    @ObservedObject var controller: CalendarController

    @State private var revealsSecret = false

    var body: some View {
        VStack(spacing: 7) {
            HStack(spacing: 8) {
                Image(systemName: "key.horizontal")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.38))

                VStack(alignment: .leading, spacing: 2) {
                    Text("Google API setup")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.78))
                    Text("OAuth client type: Desktop app")
                        .font(.system(size: 8, weight: .medium, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.27))
                }

                Spacer()

                Button("Import JSON", action: controller.importCredentials)
                    .buttonStyle(FooterButtonStyle())
            }

            oauthField(icon: "person.text.rectangle", placeholder: "Client ID") {
                TextField("Client ID", text: $controller.clientIDDraft)
                    .textFieldStyle(.plain)
            }

            oauthField(icon: "lock", placeholder: "Client Secret") {
                Group {
                    if revealsSecret {
                        TextField("Client Secret", text: $controller.clientSecretDraft)
                    } else {
                        SecureField("Client Secret", text: $controller.clientSecretDraft)
                    }
                }
                .textFieldStyle(.plain)

                Button {
                    revealsSecret.toggle()
                } label: {
                    Image(systemName: revealsSecret ? "eye.slash" : "eye")
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(.white.opacity(0.30))
                        .frame(width: 25, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(QuietButtonStyle())
                .help(revealsSecret ? "Hide Client Secret" : "Show Client Secret")
            }

            HStack(spacing: 10) {
                if let error = controller.configurationError {
                    Text(error)
                        .font(.system(size: 8, weight: .medium))
                        .foregroundStyle(.white.opacity(0.45))
                        .lineLimit(1)
                } else {
                    Text("Saved only on this Mac")
                        .font(.system(size: 8, weight: .medium, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.22))
                }

                Spacer(minLength: 0)

                Button("Save & connect") {
                    if controller.saveCredentials(
                        clientID: controller.clientIDDraft,
                        clientSecret: controller.clientSecretDraft
                    ) {
                        controller.signIn()
                    }
                }
                .buttonStyle(PillButtonStyle(emphasized: true))
                .disabled(!canSave)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var canSave: Bool {
        !controller.clientIDDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func oauthField<Content: View>(
        icon: String,
        placeholder: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(.white.opacity(0.28))
                .frame(width: 14)

            content()
                .font(.system(size: 10, weight: .medium, design: .monospaced))
                .foregroundStyle(.white.opacity(0.86))
        }
        .padding(.horizontal, 10)
        .frame(height: 31)
        .background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .stroke(.white.opacity(0.075), lineWidth: 1)
        }
        .accessibilityLabel(placeholder)
    }
}

private struct CalendarView: View {
    @ObservedObject var controller: CalendarController
    let onModalPresentationChanged: (Bool) -> Void
    @State private var showingEventComposer = false
    @State private var editingEvent: UpcomingCalendarEvent?

    var body: some View {
        Group {
            switch controller.connectionState {
            case .needsConfiguration:
                calendarNeedsConfiguration
            case .signedOut:
                calendarSignedOut
            case .connecting:
                calendarLoading
            case .connected:
                calendarContent
            case .failed(let message):
                calendarFailure(message)
            }
        }
        .onAppear { controller.activate() }
        .onChange(of: showingEventComposer) { _, isPresented in
            onModalPresentationChanged(isPresented || editingEvent != nil)
        }
        .onChange(of: editingEvent?.id) { _, eventID in
            onModalPresentationChanged(showingEventComposer || eventID != nil)
        }
        .onDisappear {
            if showingEventComposer || editingEvent != nil {
                onModalPresentationChanged(false)
            }
            controller.deactivate()
        }
    }

    private var calendarLoading: some View {
        VStack(spacing: 11) {
            ProgressView()
                .controlSize(.small)
            Text("Syncing with Google Calendar…")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.white.opacity(0.42))

            HStack(spacing: 12) {
                Button("Disconnect", action: controller.disconnect)
                    .buttonStyle(FooterButtonStyle())

                Button("OAuth settings", action: controller.editCredentials)
                    .buttonStyle(PillButtonStyle(emphasized: true))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var calendarNeedsConfiguration: some View {
        CalendarOAuthSetupView(controller: controller)
    }

    private var calendarSignedOut: some View {
        VStack(spacing: 10) {
            Image(systemName: "calendar.badge.plus")
                .font(.system(size: 22, weight: .light))
                .foregroundStyle(.white.opacity(0.35))

            Text("Connect Google Calendar")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white.opacity(0.72))

            Text("View and create events. Tokens stay in your Mac Keychain.")
                .font(.system(size: 10))
                .foregroundStyle(.white.opacity(0.32))

            Button("Continue with Google", action: controller.signIn)
                .buttonStyle(PillButtonStyle(emphasized: true))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func calendarFailure(_ message: String) -> some View {
        VStack(spacing: 9) {
            Image(systemName: "exclamationmark.arrow.triangle.2.circlepath")
                .font(.system(size: 21, weight: .light))
                .foregroundStyle(.white.opacity(0.35))

            Text("Google Calendar could not sync")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white.opacity(0.72))

            Text(message)
                .font(.system(size: 9))
                .foregroundStyle(.white.opacity(0.32))
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 360)

            HStack(spacing: 12) {
                Button("OAuth settings", action: controller.editCredentials)
                    .buttonStyle(FooterButtonStyle())
                Button("Try again", action: controller.activate)
                    .buttonStyle(FooterButtonStyle())
                Button("Sign in again", action: controller.signIn)
                    .buttonStyle(PillButtonStyle(emphasized: true))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var calendarContent: some View {
        VStack(spacing: 7) {
            HStack(spacing: 8) {
                Menu {
                    ForEach(controller.calendars) { calendar in
                        Button {
                            controller.toggleCalendar(calendar.id)
                        } label: {
                            if controller.selectedCalendarIDs.contains(calendar.id) {
                                Label(
                                    "\(calendar.title) · \(calendar.sourceTitle)",
                                    systemImage: "checkmark"
                                )
                            } else {
                                Text("\(calendar.title) · \(calendar.sourceTitle)")
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "line.3.horizontal.decrease")
                            .font(.system(size: 8, weight: .semibold))
                        Text(controller.selectionTitle)
                            .lineLimit(1)
                    }
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(.white.opacity(0.54))
                    .padding(.horizontal, 9)
                    .frame(height: 25)
                    .background(.white.opacity(0.055), in: Capsule())
                    .overlay {
                        Capsule().stroke(.white.opacity(0.075), lineWidth: 1)
                    }
                }
                .menuStyle(.borderlessButton)
                .disabled(controller.calendars.isEmpty)

                Spacer(minLength: 0)

                Text("NEXT 14 DAYS")
                    .font(.system(size: 7, weight: .medium, design: .monospaced))
                    .tracking(0.45)
                    .foregroundStyle(.white.opacity(0.22))

                Button {
                    showingEventComposer = true
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.black.opacity(0.86))
                        .frame(width: 23, height: 23)
                        .background(.white.opacity(0.90), in: Circle())
                        .contentShape(Circle())
                }
                .buttonStyle(QuietButtonStyle())
                .disabled(controller.writableCalendars.isEmpty)
                .help(
                    controller.writableCalendars.isEmpty
                        ? "No writable Google calendars"
                        : "Add event"
                )
                .popover(isPresented: $showingEventComposer, arrowEdge: .top) {
                    CalendarEventComposer(
                        controller: controller,
                        isPresented: $showingEventComposer
                    )
                }

                Button(action: controller.refresh) {
                    ZStack {
                        if controller.isRefreshing {
                            ProgressView()
                                .controlSize(.mini)
                        } else {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 9, weight: .medium))
                                .foregroundStyle(.white.opacity(0.34))
                        }
                    }
                    .frame(width: 25, height: 25)
                    .contentShape(Rectangle())
                }
                .buttonStyle(QuietButtonStyle())
                .disabled(controller.isRefreshing)
                .help("Refresh events")

                Menu {
                    Button("Refresh now", action: controller.refresh)
                    Divider()
                    Button("OAuth settings", action: controller.editCredentials)
                    Button("Disconnect Google", role: .destructive, action: controller.disconnect)
                } label: {
                    Image(systemName: "person.crop.circle.badge.checkmark")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white.opacity(0.34))
                        .frame(width: 25, height: 25)
                        .contentShape(Rectangle())
                }
                .menuStyle(.borderlessButton)
            }
            .frame(height: 25)

            if controller.calendars.isEmpty {
                EmptyState(
                    icon: "calendar.badge.exclamationmark",
                    title: "No Google calendars",
                    subtitle: "No calendars are available for this Google account."
                )
            } else if controller.selectedCalendarIDs.isEmpty {
                EmptyState(
                    icon: "calendar",
                    title: "Choose a calendar",
                    subtitle: "Use the filter above to select what appears here."
                )
            } else if controller.events.isEmpty {
                EmptyState(
                    icon: "calendar",
                    title: "Nothing upcoming",
                    subtitle: "No events in the selected calendars."
                )
            } else {
                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(eventGroups) { group in
                            CalendarDayHeader(date: group.date)
                                .padding(.top, group.id == eventGroups.first?.id ? 0 : 5)

                            ForEach(group.events) { event in
                                CalendarEventRow(event: event) {
                                    editingEvent = event
                                }
                                .popover(
                                    isPresented: editingEventPresented(for: event),
                                    arrowEdge: .top
                                ) {
                                    CalendarEventComposer(
                                        controller: controller,
                                        isPresented: editingEventPresented(for: event),
                                        event: event
                                    )
                                }
                            }
                        }
                    }
                    .padding(.bottom, 2)
                }
                .scrollIndicators(.never)
            }
        }
    }

    private var eventGroups: [CalendarEventDayGroup] {
        let calendar = Foundation.Calendar.current
        return Dictionary(grouping: controller.events) {
            calendar.startOfDay(for: $0.startDate)
        }
        .map { CalendarEventDayGroup(date: $0.key, events: $0.value) }
        .sorted { $0.date < $1.date }
    }

    private func editingEventPresented(for event: UpcomingCalendarEvent) -> Binding<Bool> {
        Binding(
            get: { editingEvent?.id == event.id },
            set: { isPresented in
                if isPresented {
                    editingEvent = event
                } else if editingEvent?.id == event.id {
                    editingEvent = nil
                }
            }
        )
    }
}


private struct CalendarEventDayGroup: Identifiable {
    let date: Date
    let events: [UpcomingCalendarEvent]

    var id: Date { date }
}

private struct CalendarDayHeader: View {
    let date: Date

    var body: some View {
        HStack(spacing: 7) {
            Text(dayTitle)
                .font(.system(size: 8, weight: .bold, design: .monospaced))
                .tracking(0.45)
                .foregroundStyle(isToday ? .black.opacity(0.88) : .white.opacity(0.58))
                .padding(.horizontal, isToday ? 7 : 0)
                .frame(height: 18)
                .background(isToday ? Color.white.opacity(0.92) : .clear, in: Capsule())

            Text(date.formatted(.dateTime.day().month(.abbreviated)).uppercased())
                .font(.system(size: 8, weight: .semibold, design: .monospaced))
                .tracking(0.35)
                .foregroundStyle(.white.opacity(isToday ? 0.68 : 0.34))

            Rectangle()
                .fill(.white.opacity(isToday ? 0.14 : 0.075))
                .frame(height: 1)
        }
        .frame(height: 20)
    }

    private var isToday: Bool {
        Foundation.Calendar.current.isDateInToday(date)
    }

    private var dayTitle: String {
        let calendar = Foundation.Calendar.current
        if calendar.isDateInToday(date) { return "TODAY" }
        if calendar.isDateInTomorrow(date) { return "TOMORROW" }
        return date.formatted(.dateTime.weekday(.wide)).uppercased()
    }
}

private struct CalendarEventRow: View {
    let event: UpcomingCalendarEvent
    let onEdit: () -> Void
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 9) {
            VStack(alignment: .leading, spacing: 2) {
                if isHappeningNow {
                    Text("NOW")
                        .font(.system(size: 8, weight: .bold, design: .monospaced))
                        .tracking(0.3)
                        .foregroundStyle(.white.opacity(0.88))
                }

                Text(timeLabel)
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.78))
            }
            .frame(width: 58, alignment: .leading)

            Capsule()
                .fill(Color(nsColor: event.color))
                .frame(width: 2, height: 22)

            VStack(alignment: .leading, spacing: 3) {
                Text(event.title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white.opacity(0.92))
                    .lineLimit(1)

                Text("\(event.calendarTitle) · \(event.sourceTitle)".uppercased())
                    .font(.system(size: 8, weight: .medium, design: .monospaced))
                    .tracking(0.35)
                    .foregroundStyle(.white.opacity(0.25))
                    .lineLimit(1)
            }

            Spacer(minLength: 0)

            if isHovered, event.canEdit {
                Image(systemName: "pencil")
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.48))
            } else if isHappeningNow {
                Text("NOW")
                    .font(.system(size: 7, weight: .bold, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.74))
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 43)
        .background(.white.opacity(0.038), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .stroke(.white.opacity(isHovered && event.canEdit ? 0.13 : 0.06), lineWidth: 1)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            if event.canEdit { onEdit() }
        }
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) { isHovered = hovering }
        }
        .help(event.canEdit ? "Edit event" : "This calendar is read-only")
    }

    private var isHappeningNow: Bool {
        let now = Date()
        return event.startDate <= now && event.endDate > now
    }

    private var timeLabel: String {
        event.isAllDay
            ? "ALL DAY"
            : event.startDate.formatted(date: .omitted, time: .shortened)
    }
}

private struct ClipboardView: View {
    @ObservedObject var store: ClipboardStore
    let notify: (String) -> Void

    @State private var confirmClear = false

    var body: some View {
        VStack(spacing: 8) {
            if store.items.isEmpty {
                EmptyState(
                    icon: "doc.on.clipboard",
                    title: store.isPaused ? "Clipboard capture is paused" : "Copy something",
                    subtitle: "Text you copy will appear here."
                )
            } else {
                ScrollView {
                    LazyVStack(spacing: 5) {
                        ForEach(store.items) { item in
                            ClipboardRow(item: item, store: store, notify: notify)
                        }
                    }
                    .padding(.bottom, 3)
                }
                .scrollIndicators(.never)
            }

            HStack {
                Button {
                    store.isPaused.toggle()
                    notify(store.isPaused ? "Clipboard capture paused" : "Clipboard capture resumed")
                } label: {
                    Label(store.isPaused ? "Resume" : "Pause", systemImage: store.isPaused ? "play" : "pause")
                }
                .buttonStyle(FooterButtonStyle())

                Button { confirmClear = true } label: {
                    Label("Clear history", systemImage: "xmark")
                }
                .buttonStyle(FooterButtonStyle())
                .disabled(store.items.isEmpty)

                Spacer()

                Text("MAX 100 ITEMS")
                    .font(.system(size: 8, weight: .medium, design: .monospaced))
                    .tracking(0.7)
                    .foregroundStyle(.white.opacity(0.25))
            }
        }
        .alert("Clear clipboard history?", isPresented: $confirmClear) {
            Button("Cancel", role: .cancel) {}
            Button("Clear", role: .destructive) {
                store.clear()
                notify("Clipboard history cleared")
            }
        } message: {
            Text("This removes the saved history, but does not change your current clipboard.")
        }
    }
}

private struct ClipboardRow: View {
    let item: ClipboardItem
    @ObservedObject var store: ClipboardStore
    let notify: (String) -> Void

    var body: some View {
        Button {
            store.copy(item)
            notify("Copied again")
        } label: {
            HStack(spacing: 12) {
                preview
                    .frame(width: 28, height: 28)
                    .background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

                VStack(alignment: .leading, spacing: 4) {
                    Text(item.displayTitle)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white.opacity(0.88))
                        .lineLimit(1)
                    HStack(spacing: 6) {
                        Text(item.sourceApp.uppercased())
                        Text("·")
                        Text(item.createdAt, style: .relative)
                    }
                    .font(.system(size: 8, weight: .medium, design: .monospaced))
                    .tracking(0.45)
                    .foregroundStyle(.white.opacity(0.29))
                }

                Spacer()

                Image(systemName: "arrow.up.left")
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(.white.opacity(0.22))
            }
            .padding(.horizontal, 10)
            .frame(height: 42)
            .background(.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(.white.opacity(0.07), lineWidth: 1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(QuietButtonStyle())
        .contextMenu {
            Button("Copy again") {
                store.copy(item)
                notify("Copied again")
            }
            Button("Remove", role: .destructive) { store.remove(item) }
        }
    }

    @ViewBuilder
    private var preview: some View {
        if item.kind == .image,
           let path = item.filePath,
           let image = NSImage(contentsOfFile: path) {
            Image(nsImage: image)
                .resizable()
                .scaledToFill()
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        } else {
            Image(systemName: item.kind.icon)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.white.opacity(0.55))
        }
    }
}

private struct EmptyState: View {
    let icon: String
    let title: String
    let subtitle: String

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 22, weight: .light))
                .foregroundStyle(.white.opacity(0.35))
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white.opacity(0.72))
            Text(subtitle)
                .font(.system(size: 10))
                .foregroundStyle(.white.opacity(0.32))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct ToastView: View {
    let message: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark")
                .font(.system(size: 9, weight: .bold))
            Text(message)
                .font(.system(size: 10, weight: .medium))
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 9)
        .background(.white.opacity(0.94), in: Capsule())
        .foregroundStyle(.black.opacity(0.88))
        .shadow(color: .black.opacity(0.35), radius: 16, y: 5)
    }
}

private struct QuietButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.58 : 1)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

private struct PillButtonStyle: ButtonStyle {
    var emphasized = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 10, weight: .medium))
            .labelStyle(.titleAndIcon)
            .padding(.horizontal, 11)
            .frame(height: 31)
            .foregroundStyle(emphasized ? .black : .white.opacity(0.76))
            .background(
                emphasized ? Color.white.opacity(configuration.isPressed ? 0.72 : 0.94) : Color.white.opacity(configuration.isPressed ? 0.10 : 0.06),
                in: Capsule()
            )
            .overlay {
                if !emphasized {
                    Capsule().stroke(.white.opacity(0.09), lineWidth: 1)
                }
            }
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
    }
}

private struct FooterButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 9, weight: .medium))
            .foregroundStyle(.white.opacity(configuration.isPressed ? 0.36 : 0.46))
    }
}
