import LunetaCore
import SwiftUI

struct PanelView: View {
    @Bindable var model: AppModel
    @FocusState private var focusedComment: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button(action: model.toggleAnnotating) {
                Label(model.isAnnotating ? "Stop annotating" : "Annotate screen",
                      systemImage: model.isAnnotating ? "stop.circle.fill" : "viewfinder")
                    .frame(maxWidth: .infinity)
            }
            .controlSize(.large)
            .buttonStyle(.borderedProminent)
            .tint(model.isAnnotating ? .red : .accentColor)
            .help("Toggle annotation mode (\(HotKey.display))")

            TextField("What should the agent do?", text: Bindable(model.session).note, axis: .vertical)
                .lineLimit(3...8)
                .textFieldStyle(.roundedBorder)

            annotations

            if let status = model.status {
                HStack(alignment: .firstTextBaseline) {
                    Text(status).font(.callout).foregroundStyle(.secondary)
                    if model.needsScreenPermission {
                        Button("Open Settings", action: model.openScreenRecordingSettings).controlSize(.small)
                    }
                }
            }

            HStack {
                Button("Copy prompt", action: model.copyPrompt)
                    .keyboardShortcut("c", modifiers: [.command, .shift])
                    .disabled(!model.canCopyPrompt)
                Button("Copy images") { model.copyImages(model.session.annotations) }
                    .disabled(model.session.annotations.isEmpty)
                Spacer()
                Button("Clear", role: .destructive, action: model.clear)
                    .help("Delete the note, the annotations and their image files")
            }
        }
        .padding(14)
        .frame(minWidth: 300, minHeight: 360)
    }

    @ViewBuilder private var annotations: some View {
        if model.session.annotations.isEmpty {
            Text("No annotations yet. Press \(HotKey.display) or Annotate screen, then drag over any part of any screen.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        ForEach(Bindable(model.session).annotations) { $annotation in
                            AnnotationRow(
                                number: (model.session.annotations.firstIndex { $0.id == annotation.id } ?? 0) + 1,
                                annotation: $annotation, model: model, focusedComment: $focusedComment
                            )
                            .id(annotation.id)
                        }
                    }
                }
                .onChange(of: model.focusRequest) { _, id in
                    if let id { withAnimation { proxy.scrollTo(id, anchor: .bottom) } }
                }
            }
        }
    }
}

private struct AnnotationRow: View {
    let number: Int
    @Binding var annotation: Annotation
    let model: AppModel
    var focusedComment: FocusState<UUID?>.Binding
    @State private var thumbnail: NSImage?

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Text("\(number)")
                .font(.callout.monospacedDigit().weight(.semibold))
                .frame(width: 20, alignment: .trailing)
            VStack(alignment: .leading, spacing: 6) {
                Group {
                    if let thumbnail {
                        Image(nsImage: thumbnail).resizable().scaledToFit()
                    } else {
                        Color.secondary.opacity(0.15)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: 110, alignment: .leading)
                .clipShape(RoundedRectangle(cornerRadius: 4))
                TextField("Comment", text: $annotation.comment, axis: .vertical)
                    .lineLimit(1...6)
                    .textFieldStyle(.roundedBorder)
                    .focused(focusedComment, equals: annotation.id)
            }
            VStack(spacing: 4) {
                Button { model.copyImages([annotation]) } label: { Image(systemName: "doc.on.doc") }
                    .help("Copy this image")
                Button { model.remove(annotation.id) } label: { Image(systemName: "trash") }
                    .help("Remove this annotation and delete its image")
            }
            .buttonStyle(.borderless)
        }
        .task(id: annotation.imageURL) { thumbnail = NSImage(contentsOf: annotation.imageURL) }
        // A new capture's field does not exist until its row appears, so focus it here.
        .onAppear {
            guard model.focusRequest == annotation.id else { return }
            focusedComment.wrappedValue = annotation.id
            // Cleared so the row does not grab focus again when it scrolls back into view.
            model.focusRequest = nil
        }
    }
}
