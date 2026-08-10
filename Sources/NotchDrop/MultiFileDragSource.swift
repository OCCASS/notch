import AppKit
import SwiftUI

struct MultiFileDragSurface: NSViewRepresentable {
    let urls: [URL]

    func makeNSView(context: Context) -> MultiFileDraggingView {
        let view = MultiFileDraggingView()
        view.urls = urls
        return view
    }

    func updateNSView(_ nsView: MultiFileDraggingView, context: Context) {
        nsView.urls = urls
    }
}

final class MultiFileDraggingView: NSView, NSDraggingSource {
    var urls: [URL] = []
    private var didStartDragging = false

    override var acceptsFirstResponder: Bool { true }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func mouseDown(with event: NSEvent) {
        didStartDragging = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard !didStartDragging, !urls.isEmpty else { return }
        didStartDragging = true

        let cursor = convert(event.locationInWindow, from: nil)
        let previewSize = NSSize(width: 96, height: 60)
        let items = urls.enumerated().map { index, url -> NSDraggingItem in
            let item = NSDraggingItem(pasteboardWriter: url as NSURL)
            let preview = NSImage(contentsOf: url) ?? NSWorkspace.shared.icon(forFile: url.path)
            let offset = CGFloat(min(index, 5)) * 2
            item.setDraggingFrame(
                NSRect(
                    x: cursor.x - previewSize.width / 2 + offset,
                    y: cursor.y - previewSize.height / 2 - offset,
                    width: previewSize.width,
                    height: previewSize.height
                ),
                contents: preview
            )
            return item
        }

        beginDraggingSession(with: items, event: event, source: self)
    }

    override func mouseUp(with event: NSEvent) {
        didStartDragging = false
    }

    func draggingSession(
        _ session: NSDraggingSession,
        sourceOperationMaskFor context: NSDraggingContext
    ) -> NSDragOperation {
        .copy
    }

    func draggingSession(
        _ session: NSDraggingSession,
        endedAt screenPoint: NSPoint,
        operation: NSDragOperation
    ) {
        didStartDragging = false
    }
}
