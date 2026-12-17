import Foundation

public enum MockData {
    public static let audioSources: [AudioSource] = [
        AudioSource(id: "mic", kind: .microphone, label: "Microphone (Input)", deviceName: "MacBook Pro Microphone"),
        AudioSource(id: "system", kind: .system, label: "System Audio (Output)", deviceName: "Internal Output (Core Audio)"),
    ]

    public static let transcriptBacklog: [TranscriptSegment] = {
        let now = Date()
        let base = Calendar.current.date(bySettingHour: 10, minute: 41, second: 0, of: now) ?? now
        return [
            TranscriptSegment(
                timestamp: base,
                speaker: .participant(name: "Ana"),
                text: "We need to revisit the data retention policy for the new feature."
            ),
            TranscriptSegment(
                timestamp: base.addingTimeInterval(20),
                speaker: .me,
                text: "Concordo. Também precisamos considerar o impacto no compliance."
            ),
            TranscriptSegment(
                timestamp: base.addingTimeInterval(60),
                speaker: .participant(name: "Bruno"),
                text: "Can we connect this with the export metrics endpoint?"
            ),
        ]
    }()

    public static let transcriptLoop: [TranscriptSegment] = [
        TranscriptSegment(timestamp: .now, speaker: .participant(name: "Ana"),
                          text: "I think we should align with legal before locking this in."),
        TranscriptSegment(timestamp: .now, speaker: .me,
                          text: "Faz sentido. Posso abrir uma issue resumindo a decisão."),
        TranscriptSegment(timestamp: .now, speaker: .participant(name: "Bruno"),
                          text: "The export PR is almost ready; we just need a review pass."),
    ]

    public static let recentSuggestions: [Suggestion] = [
        Suggestion(
            origin: .gitlab,
            title: "BUG-1234",
            body: "User session expires inside the export wizard.",
            badge: "GitLab • Issue",
            primaryURL: URL(string: "https://gitlab.example.com/issues/1234"),
            timestamp: Date().addingTimeInterval(-2 * 60),
            reason: "Mentioned 2 min ago"
        ),
        Suggestion(
            origin: .github,
            title: "feat: export metrics",
            body: "Mencionado agora na conversa sobre métricas e compliance.",
            badge: "PR #482 • open",
            primaryURL: URL(string: "https://github.com/example/repo/pull/482"),
            timestamp: Date().addingTimeInterval(-15 * 60),
            reason: "Mentioned 15 min ago"
        ),
        Suggestion(
            origin: .document,
            title: "Decisão tomada",
            body: "Notes on the data retention policy from last quarter.",
            badge: "Doc • Notes",
            primaryURL: URL(string: "https://docs.example.com/decisions/retention"),
            timestamp: Date().addingTimeInterval(-60 * 60),
            reason: "From a past meeting"
        ),
    ]

    public static let featuredSuggestion = Suggestion(
        origin: .github,
        title: "feat: export metrics endpoint",
        body: "Mencionado agora na conversa sobre métricas e compliance.",
        badge: "PR #482 • open",
        primaryURL: URL(string: "https://github.com/example/repo/pull/482"),
        timestamp: Date().addingTimeInterval(-60),
        reason: "Mentioned just now"
    )

    public static let meetings: [Meeting] = {
        let cal = Calendar.current
        let now = Date()
        let today10 = cal.date(bySettingHour: 10, minute: 0, second: 0, of: now) ?? now
        let yesterday1430 = cal.date(byAdding: .day, value: -1, to: cal.date(bySettingHour: 14, minute: 30, second: 0, of: now) ?? now) ?? now
        let mai10 = cal.date(from: DateComponents(year: cal.component(.year, from: now), month: 5, day: 10, hour: 9, minute: 0)) ?? now
        let mai9 = cal.date(from: DateComponents(year: cal.component(.year, from: now), month: 5, day: 9, hour: 16, minute: 0)) ?? now
        let mai8 = cal.date(from: DateComponents(year: cal.component(.year, from: now), month: 5, day: 8, hour: 11, minute: 0)) ?? now
        return [
            Meeting(title: "Product Sync", startedAt: today10, duration: 58 * 60,
                    participants: ["Ana", "Bruno", "You"],
                    contextBrief: "Plataforma · Projeto Atlas · com Ana, Bruno e você."),
            Meeting(title: "Analytics Kickoff", startedAt: yesterday1430, duration: 45 * 60,
                    participants: ["Ana", "Theo", "You"]),
            Meeting(title: "Planning Q3", startedAt: mai10, duration: 90 * 60,
                    participants: ["Ana", "Bruno", "Theo", "You"]),
            Meeting(title: "Technical Discussion", startedAt: mai9, duration: 60 * 60,
                    participants: ["Bruno", "You"]),
            Meeting(title: "1:1 with Ana", startedAt: mai8, duration: 30 * 60,
                    participants: ["Ana", "You"]),
        ]
    }()

    public static let meetingDetails: [Meeting.ID: MeetingDetail] = {
        var dict: [Meeting.ID: MeetingDetail] = [:]
        let featured = meetings[0]
        dict[featured.id] = MeetingDetail(
            meeting: featured,
            decisions: [
                Decision(text: "Approve the new data retention policy for the product."),
                Decision(text: "Ship the metrics export through a new dedicated endpoint."),
            ],
            actionItems: [
                ActionItem(assignee: "Bruno", text: "Prepare documentation for the new export endpoint", dueDate: nil),
                ActionItem(assignee: "Ana", text: "Review retention policy with legal", dueDate: nil),
            ],
            links: [
                LinkMention(origin: .jira, title: "BUG-1234", subtitle: "Jira · Issue",
                            url: URL(string: "https://jira.example.com/browse/BUG-1234")),
                LinkMention(origin: .github, title: "feat: export metrics endpoint", subtitle: "GitHub · Pull request",
                            url: URL(string: "https://github.com/example/repo/pull/482")),
                LinkMention(origin: .markdown, title: "Data Retention Policy", subtitle: "Markdown · Document",
                            url: URL(string: "https://docs.example.com/policies/retention")),
            ],
            transcript: transcriptBacklog
        )
        for meeting in meetings.dropFirst() {
            dict[meeting.id] = MeetingDetail(
                meeting: meeting,
                decisions: [Decision(text: "Decisions for \(meeting.title) will appear here.")],
                actionItems: [],
                links: [],
                transcript: []
            )
        }
        return dict
    }()

    public static let pipelineStatuses: [PipelineStageStatus] = [
        PipelineStageStatus(kind: .audio, health: .ok, detail: "OK"),
        PipelineStageStatus(kind: .stt, health: .ok, detail: "420 ms"),
        PipelineStageStatus(kind: .agent, health: .ok, detail: "1.2 s"),
        PipelineStageStatus(kind: .tools, health: .ok, detail: "GitHub OK"),
        PipelineStageStatus(kind: .ui, health: .ok, detail: "OK"),
    ]

    public static let debugEvents: [DebugEvent] = {
        let now = Date()
        return [
            DebugEvent(timestamp: now, source: "search_jira", message: "Found 3 hits", latencyMS: 812, status: .ok),
            DebugEvent(timestamp: now, source: "search_github", message: "Found 1 hit", latencyMS: 645, status: .ok),
            DebugEvent(timestamp: now, source: "show_suggestion", message: "PR #482 — Auth migration", latencyMS: nil, status: .ok),
        ]
    }()

    public static let debugLogs: [String] = [
        "10:41:02.123 [STT]    Interim: \"...revisitar a política de retenção de dados...\"",
        "10:41:03.456 [STT]    Final:   \"Precisamos revisar a política de retenção de dados para o novo recurso.\"",
        "10:41:03.789 [Agent]  Decision: use search_jira tool",
        "10:41:04.602 [Tools]  search_jira finished in 812 ms (3 results)",
        "10:41:05.210 [Agent]  Decision: show suggestion to user",
    ]
}
