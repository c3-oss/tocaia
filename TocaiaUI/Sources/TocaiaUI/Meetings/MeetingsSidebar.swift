import SwiftUI
import TocaiaCore

public struct MeetingsSidebar: View {
    @Bindable var model: MeetingsViewModel
    @State private var renameTarget: Meeting?
    @State private var renameDraft: String = ""
    @State private var deleteTarget: Meeting?

    public init(model: MeetingsViewModel) {
        self.model = model
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("meetings.sidebar.header")
                .font(.title3).fontWeight(.semibold)
                .padding(.horizontal, 14)
                .padding(.top, 14)
                .padding(.bottom, 8)

            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("meetings.search.placeholder", text: $model.query)
                    .textFieldStyle(.plain)
            }
            .padding(8)
            .background(Color(nsColor: .controlBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
            )
            .padding(.horizontal, 14)
            .padding(.bottom, 10)

            List(selection: Binding<MeetingsSelection?>(
                get: { model.selection },
                set: { newValue in
                    Task { await model.select(newValue) }
                }
            )) {
                Section("meetings.sidebar.now") {
                    Label("meetings.sidebar.current_meeting", systemImage: "waveform")
                        .tag(MeetingsSelection.now)
                }

                Section("meetings.sidebar.history") {
                    ForEach(model.filteredMeetings) { meeting in
                        MeetingRow(meeting: meeting, isSelected: meeting.id == model.selectedMeetingID)
                            .tag(MeetingsSelection.meeting(meeting.id))
                            .contextMenu {
                                Button("meeting.action.rename") {
                                    renameDraft = meeting.title
                                    renameTarget = meeting
                                }
                                Button("meeting.action.delete", role: .destructive) {
                                    deleteTarget = meeting
                                }
                                .disabled(!model.canDelete(meeting.id))
                            }
                    }
                }
            }
            .listStyle(.sidebar)

            Spacer(minLength: 0)

            HStack {
                Text(versionString)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
        .navigationSplitViewColumnWidth(min: 260, ideal: 280, max: 360)
        .alert("meeting.change_failed", isPresented: $model.changeFailed) {}
        .alert("meeting.rename.title",
               isPresented: Binding(
                   get: { renameTarget != nil },
                   set: { if !$0 { renameTarget = nil } }
               ),
               presenting: renameTarget) { meeting in
            TextField("meeting.rename.placeholder", text: $renameDraft)
            Button("meeting.rename.confirm") {
                let trimmed = renameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { return }
                Task { await model.rename(meetingID: meeting.id, to: trimmed) }
                renameTarget = nil
            }
            Button("common.cancel", role: .cancel) { renameTarget = nil }
        }
        .alert("meeting.delete.title",
               isPresented: Binding(
                   get: { deleteTarget != nil },
                   set: { if !$0 { deleteTarget = nil } }
               ),
               presenting: deleteTarget) { meeting in
            Button("meeting.delete.confirm", role: .destructive) {
                Task { await model.delete(meetingID: meeting.id) }
                deleteTarget = nil
            }
            Button("common.cancel", role: .cancel) { deleteTarget = nil }
        } message: { meeting in
            // Compose so the meeting title doesn't enter the localization key (would force an interpolated `%@` key).
            Text(String(localized: "meeting.delete.body") + " “\(meeting.title)”")
        }
    }

    private var versionString: String {
        let dict = Bundle.main.infoDictionary
        let short = dict?["CFBundleShortVersionString"] as? String ?? "0.1.0"
        let build = dict?["CFBundleVersion"] as? String ?? "1"
        return "v\(short) (\(build))"
    }
}
