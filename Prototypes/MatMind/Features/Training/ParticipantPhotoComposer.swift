import SwiftUI
import Observation
import PhotosUI
import UIKit
import AVFoundation

/// A participant's one session photo. Picking a replacement is only a local draft
/// until Post/Replace succeeds; the host's Activity composer remains separate.
struct ParticipantPhotoComposer: View {
    @Environment(AppModel.self) private var mm
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    let draft: ParticipantPhotoDraft
    private var sessionID: String { draft.sessionID }
    private var replacingPhotoID: String? { draft.replacingPhotoID }
    @State private var library = false
    @State private var cameraAfterLibrary = false
    @State private var camera = false
    @State private var requestingCamera = false
    @State private var cameraAccessDenied = false
    @State private var pickerItem: PhotosPickerItem?
    @State private var comment = ""
    @State private var initializedComment = false
    @State private var photo: String?
    @State private var draftFiles: [URL] = []
    @State private var reading = false
    @State private var posting = false
    @State private var posted = false
    @State private var error: String?

    var body: some View {
        if let session = mm.findSession(sessionID) {
            MMScreen {
                MMHeader(title: replacingPhotoID == nil ? "Add your photo" : "Replace your photo", leading: {
                    MMIconButton("x", label: "Cancel photo") { dismiss() }.disabled(posting)
                })
            } content: {
                VStack(alignment: .leading, spacing: 0) {
                    VStack(alignment: .leading, spacing: MMSpace.s5) {
                        Text(session.title).mmFont(.display, 22)
                        summaryRow("map-pin", session.gym)
                        summaryRow("user", "Hosted by \(mm.person(session.organizer).name)")
                        summaryRow(session.privacy == .link ? "globe" : "lock", session.privacy == .link ? "Session access: anyone with the link" : "Friends only")
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(MMSpace.s6)
                    .mmCardSurface(radius: MMRadius.lg)
                    .padding(.top, MMSpace.s2)
                    if let photo {
                        MMPhotoTile(photo: photo, height: 330, radius: 26) {
                            MMIconButton("repeat-2", variant: .overlay, label: "Change photo") { choosePhoto() }
                                .disabled(posting || reading)
                                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                                .padding(MMSpace.s5)
                        }
                        .padding(.top, MMLayout.sectionGap)
                    } else {
                        MMButton("Choose a photo", variant: .secondary, iconLeft: "image-plus", fullWidth: true) { choosePhoto() }
                            .disabled(reading || posting)
                            .padding(.top, MMLayout.sectionGap)
                    }
                    Text("\(mm.me.name) (you)").mmFont(.body, 15, .bold).padding(.top, MMSpace.s5)
                    Text("One photo per person, per session.")
                        .mmFont(.body, 13).foregroundStyle(MMColor.textTertiary).padding(.top, MMSpace.s4)
                    if !mm.isLive || mm.photoCommentsAvailable || mm.participantPhotoCommentsAvailable {
                        MMTextField(label: "Comment", placeholder: "Add a few words about your session", text: $comment, multiline: true, rows: 3)
                            .disabled(posting)
                            .padding(.top, MMSpace.s6)
                        if comment.unicodeScalars.count > 2000 {
                            Text("Keep your comment to 2,000 characters.").mmFont(.body, 13).foregroundStyle(MMColor.danger500)
                        }
                    }
                    if reading { ProgressView("Reading photo…").padding(.top, MMSpace.s5) }
                    if let error {
                        Text(error).mmFont(.body, 13).foregroundStyle(MMColor.danger500)
                            .padding(.top, MMSpace.s5)
                    }
                }
                .padding(.horizontal, MMSpace.s6)
                .padding(.bottom, MMSpace.s6)
            } footer: {
                VStack(spacing: MMSpace.s4) {
                    Text(mm.photoCommentsAvailable || !mm.isLive
                         ? "Photos and comments follow the host's post audience: \(session.postAudience.label)."
                         : "Shared with the same people as this session.")
                        .mmFont(.body, 13).foregroundStyle(MMColor.textSecondary).multilineTextAlignment(.center)
                    MMButton(posting ? "Posting…" : replacingPhotoID == nil ? "Post photo" : "Replace photo",
                             size: .lg, iconLeft: "check", fullWidth: true) { post() }
                        .disabled(photo == nil || reading || posting || mm.busy || comment.unicodeScalars.count > 2000 || !mm.canPostParticipantPhoto(session))
                }
            }
            .onAppear {
                guard !initializedComment else { return }
                initializedComment = true
                comment = session.sessionPhotos.first { $0.id == replacingPhotoID }?.comment ?? ""
            }
            .interactiveDismissDisabled(posting)
            .sheet(isPresented: $library, onDismiss: {
                // Wait for the album sheet to close before presenting camera or permission UI.
                if cameraAfterLibrary {
                    cameraAfterLibrary = false
                    takePhoto()
                }
            }) {
                photoLibrary
            }
            .sheet(isPresented: $camera) {
                MMTrainingCamera { image in
                    if let image { storePhoto(image) }
                    camera = false
                }
                .ignoresSafeArea()
            }
            .alert("Camera access needed", isPresented: $cameraAccessDenied) {
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Allow camera access in Settings to take a photo, or choose a photo from your library.")
            }
            .task(id: requestingCamera) {
                guard requestingCamera else { return }
                reading = true
                defer { reading = false; requestingCamera = false }
                let status = AVCaptureDevice.authorizationStatus(for: .video)
                let allowed: Bool
                if status == .notDetermined {
                    allowed = await AVCaptureDevice.requestAccess(for: .video)
                } else {
                    allowed = status == .authorized
                }
                guard !Task.isCancelled else { return }
                if allowed { camera = true }
                else { cameraAccessDenied = true }
            }
            .onChange(of: pickerItem) { _, item in
                if item != nil { library = false }
            }
            .task(id: pickerItem) {
                guard let pickerItem else { return }
                reading = true
                defer { reading = false; self.pickerItem = nil }
                do {
                    guard let data = try await pickerItem.loadTransferable(type: Data.self),
                          !Task.isCancelled, let image = UIImage(data: data) else {
                        if !Task.isCancelled { error = "Couldn't read that photo. Choose another." }
                        return
                    }
                    storePhoto(image)
                } catch { if !Task.isCancelled { self.error = "Couldn't read that photo. Choose another." } }
            }
            .onDisappear {
                // The runtime keeps the successful source as its private image cache.
                for file in draftFiles where !posted || file.path != photo { try? FileManager.default.removeItem(at: file) }
            }
        }
    }

    /// Open the album directly; camera capture is an action within this picker.
    private var photoLibrary: some View {
        VStack(spacing: MMSpace.s5) {
            MMHeader(title: "Choose a photo", leading: {
                MMIconButton("x", label: "Cancel photo selection") { library = false }
            })
            MMButton("Take photo", variant: .secondary, iconLeft: "camera", fullWidth: true) {
                cameraAfterLibrary = true
                library = false
            }
            .padding(.horizontal, MMSpace.s6)

            if mm.isLive {
                PhotosPicker(selection: $pickerItem, matching: .images) {
                    EmptyView()
                }
                .photosPickerStyle(.inline)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: MMSpace.s3), count: 3), spacing: MMSpace.s3) {
                        ForEach(mm.cameraRoll, id: \.self) { source in
                            Button {
                                photo = source
                                error = nil
                                library = false
                            } label: {
                                Color.clear.aspectRatio(1, contentMode: .fit)
                                    .overlay { Image(source).resizable().scaledToFill() }
                                    .clipShape(RoundedRectangle(cornerRadius: MMRadius.sm))
                            }
                            .accessibilityLabel("Choose training photo")
                        }
                    }
                    .padding(.horizontal, MMSpace.s6)
                }
            }
        }
        .padding(.top, MMSpace.s5)
        .background(MMColor.bgApp)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private func choosePhoto() {
        library = true
    }

    private func takePhoto() {
        guard mm.isLive else { library = true; return }
        guard UIImagePickerController.isSourceTypeAvailable(.camera) else {
            error = "Camera isn't available on this device. Choose a photo from your library."
            return
        }
        requestingCamera = true
    }

    private func storePhoto(_ image: UIImage) {
        guard let jpeg = AppModel.goalPhotoJPEG(image) else {
            error = "Couldn't read that photo. Choose another."
            return
        }
        do {
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("participant-\(UUID().uuidString).jpg")
            try jpeg.write(to: url, options: .atomic)
            draftFiles.append(url)
            photo = url.path
            error = nil
        } catch { self.error = "Couldn't save that photo. Try again, or choose another." }
    }

    private func summaryRow(_ icon: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: MMSpace.s4) {
            MMIcon(icon, size: 16, color: MMColor.textTertiary).padding(.top, MMSpace.s1)
            Text(text).mmFont(.body, 15).foregroundStyle(MMColor.textSecondary)
        }
    }

    private func post() {
        guard let photo, !posting else { return }
        posting = true
        error = nil
        Task {
            let saved = await mm.postParticipantPhoto(sessionID, photo: photo, comment: comment, replacing: replacingPhotoID)
            posting = false
            if saved { posted = true; dismiss() }
            else { error = "Couldn't post your photo. Try again, or reopen the session if it changed." }
        }
    }
}

/// All contributions inherit one audience chosen by the session's host.
struct SessionPostAudienceControl: View {
    @Environment(AppModel.self) private var mm
    let sessionID: String
    let audience: PostAudience
    let isHost: Bool
    @State private var saving = false
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: MMSpace.s3) {
            HStack {
                Text("Post audience").mmFont(.body, 15, .bold)
                Spacer()
                if isHost {
                    Menu {
                        ForEach(PostAudience.allCases, id: \.rawValue) { choice in
                            Button(choice.label) { save(choice) }
                        }
                    } label: {
                        HStack(spacing: MMSpace.s3) {
                            MMIcon(audience == .everyone ? "globe" : "users", size: 16)
                            Text(saving ? "Saving…" : audience.label).mmFont(.body, 15, .semibold)
                            MMIcon("chevron-down", size: 14)
                        }
                        .frame(minHeight: MMLayout.tapTarget)
                    }
                    .accessibilityLabel("Post audience: \(audience.label)")
                    .disabled(saving || mm.busy)
                } else {
                    Text(audience.label).mmFont(.body, 15, .semibold)
                }
            }
            Text(audience.detail).mmFont(.body, 13).foregroundStyle(MMColor.textSecondary)
            if let error { Text(error).mmFont(.body, 13).foregroundStyle(MMColor.danger500) }
        }
    }

    private func save(_ choice: PostAudience) {
        guard choice != audience, !saving else { return }
        saving = true
        error = nil
        Task {
            let saved = await mm.setPostAudience(sessionID, audience: choice, expected: audience)
            saving = false
            if !saved { error = "Couldn't change the audience. Reopen the session and try again." }
        }
    }
}

/// The same photo discussion appears in session details and its published memory.
struct SessionPhotoComments: View {
    @Environment(AppModel.self) private var mm
    let photo: SessionPhoto
    let host: String
    let onReply: () -> Void
    @State private var loading = false
    @State private var error: String?
    @State private var deleting: Comment?

    var body: some View {
        VStack(alignment: .leading, spacing: MMSpace.s4) {
            if mm.isLive && photo.comments.count >= 50 && !mm.fullyLoadedPhotoComments.contains(photo.id) {
                MMButton(loading ? "Loading…" : "Load earlier comments", variant: .ghost, size: .sm) { loadEarlier() }
                    .disabled(loading)
            }
            ForEach(photo.comments) { comment in
                HStack(alignment: .top, spacing: MMSpace.s3) {
                    VStack(alignment: .leading, spacing: MMSpace.s2) {
                        PersonProfileButton(person: mm.person(comment.who)) {
                            Text(mm.person(comment.who).name).mmFont(.body, 13, .bold)
                        }
                        Text(comment.text).mmFont(.body, 15, lineHeight: 1.4)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if (comment.who == "me" || host == "me") && comment.cloudID != nil {
                        MMIconButton("trash-2", label: "Delete comment") { deleting = comment }
                    }
                }
            }
            MMButton("Reply to photo", variant: .ghost, size: .sm, iconLeft: "send", action: onReply)
            if let error { Text(error).mmFont(.body, 13).foregroundStyle(MMColor.danger500) }
        }
        .confirmationDialog("Delete this comment?", isPresented: Binding(
            get: { deleting != nil }, set: { if !$0 { deleting = nil } }
        ), titleVisibility: .visible) {
            Button("Delete comment", role: .destructive) {
                guard let comment = deleting else { return }
                deleting = nil
                Task {
                    if !(await mm.deletePhotoComment(photo.id, comment: comment)) {
                        error = "Couldn't delete this comment. Try again."
                    }
                }
            }
            Button("Cancel", role: .cancel) { deleting = nil }
        }
    }

    private func loadEarlier() {
        guard let first = photo.comments.first, let id = first.cloudID,
              let date = first.createdAt, !loading else { return }
        loading = true
        Task {
            let loaded = await mm.runtime?.perform("load_photo_comments", ["media_id": photo.id,
                "before_id": id, "before_time": ISO8601DateFormatter().string(from: date)]) ?? false
            loading = false
            if !loaded { error = "Couldn't load earlier comments. Try again." }
        }
    }
}

/// Screen-owned drafts survive switching between post comments and photo replies.
@MainActor
@Observable
final class SessionPhotoReplyState {
    struct Draft {
        var text = ""
        var actionID = UUID()
    }

    var drafts: [String: Draft] = [:]
    var sending: Set<String> = []
    var errors: [String: String] = [:]
}

/// Photo replies use the screen's sticky footer, with a separate draft for each photo.
struct SessionPhotoReplyComposer: View {
    @Environment(AppModel.self) private var mm
    let photo: SessionPhoto
    let state: SessionPhotoReplyState
    var focusRequest = 0

    private var text: Binding<String> {
        Binding(
            get: { state.drafts[photo.id]?.text ?? "" },
            set: { value in
                guard state.drafts[photo.id]?.text != value else { return }
                state.drafts[photo.id] = SessionPhotoReplyState.Draft(text: value)
                state.errors[photo.id] = nil
            }
        )
    }

    private var canSend: Bool {
        let value = text.wrappedValue
        return !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && value.unicodeScalars.count <= 2000 && !state.sending.contains(photo.id) && !mm.busy
    }

    var body: some View {
        VStack(alignment: .leading, spacing: MMSpace.s3) {
            HStack(spacing: MMSpace.s4) {
                MMAvatar(name: mm.me.name, photo: mm.me.photo, size: 34)
                MMTextField(placeholder: "Say something nice…", text: text,
                            autoFocus: focusRequest > 0, focusRequest: focusRequest, onSubmit: send)
                    .submitLabel(.send)
                    .accessibilityLabel("Reply to photo")
                    .disabled(state.sending.contains(photo.id))
                MMIconButton("send", variant: .accent, label: "Send comment", action: send)
                    .disabled(!canSend)
            }
            if text.wrappedValue.unicodeScalars.count > 2000 {
                Text("Keep it to 2,000 characters.").mmFont(.body, 13).foregroundStyle(MMColor.danger500)
            }
            if let error = state.errors[photo.id] {
                Text(error).mmFont(.body, 13).foregroundStyle(MMColor.danger500)
            }
        }
    }

    private func send() {
        guard canSend, let draft = state.drafts[photo.id] else { return }
        let photoID = photo.id
        state.sending.insert(photoID)
        state.errors[photoID] = nil
        Task {
            let saved = await mm.addPhotoComment(photoID, text: draft.text, actionID: draft.actionID)
            state.sending.remove(photoID)
            if saved {
                state.drafts[photoID] = nil
            } else {
                state.errors[photoID] = "Couldn't send your comment. Try again."
            }
        }
    }
}
