import LunetaCore
import SwiftUI

/// The floating panel. Vertical positions are text baselines and edges measured from the top of
/// the window, as in the approved Observatory board; the title bar is transparent and part of it.
struct PanelView: View {
    @Bindable var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            if model.needsScreenPermission {
                PermissionView(model: model)
                Spacer(minLength: 0)
                Rectangle().fill(Color.border).frame(height: 1).gutters().padding(.top, 12)
            } else {
                header
                annotations
                Rectangle().fill(Color.border).frame(height: 1).gutters().padding(.top, 8)
            }
            footer
        }
        .frame(minWidth: 360, minHeight: 454, alignment: .top)
        .background(Color.canvas)
        .ignoresSafeArea()
        .onChange(of: model.copyFeedback) { _, feedback in
            if let feedback { AccessibilityNotification.Announcement(Self.copiedLabel(feedback).replacingOccurrences(of: "✓ ", with: "Copied: ")).post() }
        }
    }

    private var header: some View {
        ZStack(alignment: .topLeading) {
            Color.clear.frame(height: 246)
            TitleBlock(heading: "Look closer.", subtitle: "Luneta does not upload your work · Current session", status: Self.statusLine(model))
            Button(action: model.toggleAnnotating) {
                Text(model.isRecording ? "Stop recording" : model.review != nil ? "Show recording" : model.isAnnotating ? "Stop annotating" : "Annotate screen")
            }
            .buttonStyle(PanelButtonStyle(kind: .primary, shortcut: model.hotKeyAvailable ? HotKey.display : nil))
            .accessibilityHint(model.hotKeyAvailable ? "Shortcut: Control-Option-A" : "")
            .gutters().top(94)
            SectionLabel("Overall note").gutters().baseline(150)
            NoteField(note: Bindable(model.session).note).gutters().top(158)
            SectionLabel("Annotations", count: model.session.annotations.count).gutters().baseline(238)
        }
    }

    @ViewBuilder private var annotations: some View {
        Group {
            if model.session.annotations.isEmpty {
                EmptyAnnotations().frame(minHeight: 140, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 4) {
                            ForEach(model.session.annotations) { annotation in
                                AnnotationRow(
                                    number: (model.session.annotations.firstIndex { $0.id == annotation.id } ?? 0) + 1,
                                    annotation: annotation, model: model
                                )
                                .id(annotation.id)
                                .transition(.opacity)
                            }
                        }
                    }
                    .scrollIndicators(.automatic)
                    .onChange(of: model.lastAdded) { _, id in
                        guard let id else { return }
                        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) { proxy.scrollTo(id, anchor: .bottom) }
                    }
                }
            }
        }
        .gutters()
        .frame(minHeight: 140, maxHeight: .infinity, alignment: .top)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: model.session.annotations.count)
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Button { model.copyPrompt() } label: {
                Text(promptLabel)
                    .contentTransition(.opacity)
            }
            .buttonStyle(PanelButtonStyle(kind: .primary, shortcut: promptLabel == "Copy prompt" ? "⇧⌘C" : nil))
            .keyboardShortcut("c", modifiers: [.command, .shift])
            .disabled(!model.canCopyPrompt)
            .help("Copies the note and comments as text, with the paths to images and videos and the app and window names.")

            Button("New session", action: model.newSession)
                .buttonStyle(PanelButtonStyle(kind: .text))
                .disabled(model.session.isEmpty)
                .help("Starts an empty session. This session's images, recordings, note, comments and last copied prompt stay in its folder.")
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.14), value: model.copyFeedback)
        .gutters()
        .padding(.top, 11)
        .padding(.bottom, 16)
    }

    private var promptLabel: String {
        guard let feedback = model.copyFeedback, feedback == .prompt else { return "Copy prompt" }
        return Self.copiedLabel(feedback)
    }

    /// Copy images lives in menus, which cannot show a confirmation, so the subtitle line shows it.
    static func statusLine(_ model: AppModel) -> String? {
        if let saveError = model.session.saveError { return saveError }
        guard let feedback = model.copyFeedback, case .images = feedback else { return model.status }
        return copiedLabel(feedback)
    }

    static func copiedLabel(_ feedback: AppModel.CopyFeedback) -> String {
        switch feedback {
        case .prompt: "✓ Copied · text only"
        case .images(1): "✓ Copied · 1 image"
        case .images(let count): "✓ Copied · \(count) images"
        }
    }
}

/// The serif heading and its one-line subtitle.
/// A status message takes the subtitle's place, so problems never move the layout.
private struct TitleBlock: View {
    let heading: String
    let subtitle: String
    var status: String?

    var body: some View {
        Text(heading)
            .font(.heading(24)).foregroundStyle(Color.ink)
            .accessibilityAddTraits(.isHeader)
            .gutters().baseline(62)
        Group {
            if let status {
                Text(status).foregroundStyle(Color.brass).truncationMode(.middle).help(status)
            } else {
                Text(subtitle).foregroundStyle(Color.muted)
            }
        }
        .font(.system(size: 11)).lineLimit(1)
        .gutters().baseline(82)
    }
}

private struct SectionLabel: View {
    let title: String
    var count: Int?

    init(_ title: String, count: Int? = nil) {
        self.title = title
        self.count = count
    }

    var body: some View {
        HStack {
            Text(title.uppercased())
            Spacer()
            if let count { Text("\(count)").monospacedDigit() }
        }
        .font(.system(size: 11, weight: .medium))
        .foregroundStyle(Color.muted)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(count.map { "\(title), \($0)" } ?? title)
        .accessibilityAddTraits(.isHeader)
    }
}

private struct NoteField: View {
    @Binding var note: String
    @FocusState private var focused: Bool

    var body: some View {
        // A text field, not a text editor: an editor keeps Tab, so the keyboard could never leave the note.
        // Text fields ignore line spacing, so the lines are 14 points apart instead of the design's 20.
        TextField("", text: $note, axis: .vertical)
            .textFieldStyle(.plain)
            .font(.system(size: 12))
            .lineLimit(2, reservesSpace: true)
            .foregroundStyle(Color.ink)
            .focused($focused)
            .accessibilityLabel("Overall note")
            .accessibilityHint("What the agent should do with the annotations")
            .padding(.horizontal, 12)
            .padding(.top, 10)
            .frame(height: 56, alignment: .top)
            .frame(height: 56, alignment: .top)
            .background(alignment: .topLeading) {
                if note.isEmpty {
                    ZStack(alignment: .topLeading) {
                        Color.clear.frame(height: 56)
                        Text("What should change?").font(.system(size: 12)).baseline(22)
                        Text("Add context for the whole prompt…").font(.system(size: 12)).baseline(42)
                    }
                    .foregroundStyle(Color.muted)
                    .padding(.leading, 12)
                    .accessibilityHidden(true)
                }
            }
            .background(Color.surface, in: .rect(cornerRadius: 8))
            .overlay {
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(focused ? Color.brass : Color.border, lineWidth: focused ? 2 : 1)
            }
            .contentShape(.rect)
            .onTapGesture { focused = true }
    }
}

/// Fills the space three rows would take, so the panel keeps one shape before and after the first capture.
private struct EmptyAnnotations: View {
    var body: some View {
        ZStack(alignment: .top) {
            Color.clear.frame(height: 140)
            Ornament().frame(width: 88, height: 10).top(23)
            Text("Point to what matters.").font(.heading(16)).foregroundStyle(Color.ink).baseline(60)
            Text("Select a region to comment or record.").font(.system(size: 12)).foregroundStyle(Color.muted)
                .baseline(84)
            Text("↵ Save    Esc Cancel").font(.system(size: 11)).foregroundStyle(Color.muted)
                .accessibilityLabel("Return saves a comment, Escape cancels")
                .baseline(112)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.surface, in: .rect(cornerRadius: 8))
        .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(Color.border) }
        .accessibilityElement(children: .combine)
    }
}

/// A line of small bodies around a larger one: an original nod to Galileo's sketches of Jupiter's moons.
private struct Ornament: View {
    var body: some View {
        Canvas { context, size in
            let y = size.height / 2
            let left = size.width / 2 - 40
            context.fill(Path(CGRect(x: left, y: y - 0.25, width: 80, height: 0.5)), with: .color(.brass))
            for (x, r) in [(0.0, 1.5), (20, 2), (40, 5), (62, 1.8), (80, 1.3)] as [(CGFloat, CGFloat)] {
                context.fill(Path(ellipseIn: CGRect(x: left + x - r, y: y - r, width: 2 * r, height: 2 * r)), with: .color(.brass))
            }
        }
        .accessibilityHidden(true)
    }
}

private struct AnnotationRow: View {
    let number: Int
    let annotation: Annotation
    let model: AppModel
    @State private var thumbnail: NSImage?
    @FocusState private var editing: Bool

    var body: some View {
        HStack(spacing: 0) {
            Text("\(number)")
                .font(.system(size: 11, weight: .medium).monospacedDigit())
                .foregroundStyle(Color.muted)
                .frame(width: 28)
                .accessibilityHidden(true)
            Group {
                if let thumbnail {
                    Image(nsImage: thumbnail).resizable().scaledToFill()
                } else {
                    Color.wash
                }
            }
            .frame(width: 56, height: 32)
            .clipShape(.rect(cornerRadius: 4))
            .accessibilityLabel(annotation.recording == nil ? "Screenshot \(number)" : "Recording \(number)")
            VStack(alignment: .leading, spacing: 0) {
                TextField("", text: comment, axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .lineLimit(editing ? 1...8 : 1...2)
                    .foregroundStyle(Color.ink)
                    .focused($editing)
                    .accessibilityLabel("Comment \(number)")
                    .background(alignment: .leading) {
                        // macOS 26 ignores the prompt colour, so draw it with the panel's muted ink.
                        if annotation.comment.isEmpty {
                            Text("Add a comment")
                                .font(.system(size: 12)).foregroundStyle(Color.muted)
                                .allowsHitTesting(false).accessibilityHidden(true)
                        }
                    }
                    .padding(.leading, 12)
                    .frame(minHeight: 28)
                    .padding(.vertical, 4)
                    .padding(.trailing, 8)
                    .contentShape(.rect)
                    .onTapGesture { editing = true }
                if let recording = annotation.recording {
                    Text("Recording · \(recording.summary)")
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(Color.muted)
                        .padding(.leading, 12)
                        .padding(.bottom, 6)
                }
                if let caption = annotation.caption {
                    SourceCaption(text: caption, number: number) { model.session.removeSources(of: annotation.id) }
                        .padding(.leading, 12)
                        .padding(.trailing, 8)
                        .padding(.bottom, 6)
                }
            }
            Menu {
                Button(annotation.recording == nil ? "Copy image" : "Copy sheets") { model.copyImages([annotation]) }
                Divider()
                Button(annotation.recording == nil ? "Delete annotation and image" : "Delete annotation and recording",
                       role: .destructive) { model.remove(annotation.id) }
            } label: {
                OverflowDots()
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .frame(width: 28)
            .accessibilityLabel("Actions for annotation \(number)")
        }
        .frame(minHeight: 44)
        .background(Color.surface, in: .rect(cornerRadius: 8))
        .overlay {
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(editing ? Color.brass : Color.border, lineWidth: editing ? 2 : 1)
        }
        .task(id: annotation.imageURL) { thumbnail = NSImage(contentsOf: annotation.imageURL) }
    }

    // Bound by id, not by index: a focused field still writes and reads after its annotation is removed.
    private var comment: Binding<String> {
        Binding(get: { annotation.comment }, set: { model.session.setComment($0, of: annotation.id) })
    }
}

/// The app and window recorded under a marquee, exactly as Copy prompt sends them, with a control to leave them out.
private struct SourceCaption: View {
    let text: String
    let number: Int
    let remove: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            Text(text)
                .font(.system(size: 11)).foregroundStyle(Color.muted)
                .lineLimit(1).truncationMode(.middle)
                .help(text)
                .accessibilityLabel("Source \(number): \(text)")
            Button(action: remove) {
                Image(systemName: "xmark")
                    .font(.system(size: 8, weight: .semibold)).foregroundStyle(Color.muted)
                    .frame(width: 16, height: 16)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .help("Leaves the app and window name out of the copied prompt.")
            .accessibilityLabel("Remove source from annotation \(number)")
        }
    }
}

/// Replaces the session view while Screen Recording is missing. Copying stays available below it.
private struct PermissionView: View {
    let model: AppModel

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear.frame(height: 382)
            TitleBlock(heading: "Screen access", subtitle: "Save only what you select.", status: PanelView.statusLine(model))
            card.gutters().top(102)
            Text("Quitting keeps the session in its folder.")
                .font(.system(size: 11)).foregroundStyle(Color.muted)
                .gutters().baseline(360)
            // Without Screen Recording the note can still be written and copied, so the way back stays open.
            Button { model.needsScreenPermission = false } label: {
                Text("Return to the session")
                    .font(.system(size: 11))
                    .frame(minHeight: 28, alignment: .bottom)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain).foregroundStyle(Color.brass)
            .gutters().baseline(378)
        }
    }

    private var card: some View {
        ZStack(alignment: .topLeading) {
            Color.clear.frame(height: 240)
            ViewfinderGlyph().stroke(Color.brass, style: ViewfinderGlyph.strokeStyle(size: 24))
                .frame(width: 24, height: 24)
                .accessibilityHidden(true)
                .padding(.leading, 16).top(16)
            Text("Allow screen capture").font(.system(size: 16, weight: .semibold)).foregroundStyle(Color.ink)
                .accessibilityAddTraits(.isHeader)
                .padding(.leading, 52).baseline(34)
            Group {
                Text("Luneta saves only regions you select.").baseline(64)
                Text("Luneta does not upload images or recordings.").baseline(84)
                Text("1 Open Settings and enable Luneta.").baseline(116)
                Text(AppModel.quitStep).baseline(136)
            }
            .font(.system(size: 12)).foregroundStyle(Color.muted)
            .padding(.leading, 16)
            Button("Open Settings", action: model.openScreenRecordingSettings)
                .buttonStyle(PanelButtonStyle(kind: .primary, shortcut: "↗"))
                .accessibilityHint("Opens Screen & System Audio Recording in System Settings")
                .padding(.horizontal, 16).top(152)
            Button(action: model.quitForScreenPermission) {
                Text(AppModel.quitTitle).font(.system(size: 12, weight: .medium)).foregroundStyle(Color.ink)
                    .frame(maxWidth: .infinity, minHeight: 32).contentShape(.rect)
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 16).top(192)
        }
        .background(Color.surface, in: .rect(cornerRadius: 8))
        .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(Color.border) }
    }
}

private extension View {
    /// The 16-point content gutters on both sides.
    func gutters() -> some View { padding(.horizontal, 16).frame(maxWidth: .infinity, alignment: .leading) }

    /// Places this view's first text baseline `y` points below the top of the enclosing top-leading ZStack.
    func baseline(_ y: CGFloat) -> some View { alignmentGuide(.top) { $0[.firstTextBaseline] - y } }

    /// Places this view's top edge `y` points below the top of the enclosing top-leading ZStack.
    func top(_ y: CGFloat) -> some View { alignmentGuide(.top) { _ in -y } }
}
