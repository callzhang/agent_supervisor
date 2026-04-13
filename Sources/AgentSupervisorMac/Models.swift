import Foundation
import SwiftUI
import Combine

enum SupervisorAction: String, CaseIterable, Identifiable, Codable, Sendable {
    case running = "Running"
    case `continue` = "Continue"
    case stopDone = "Stop Done"
    case stopBlocked = "Stop Blocked"
    case stopError = "Stop Error"
    case stopStalled = "Stop Stalled"

    var id: String { rawValue }

    var tint: Color {
        switch self {
        case .running:
            return .indigo
        case .continue:
            return .green
        case .stopDone:
            return .blue
        case .stopBlocked:
            return .orange
        case .stopError:
            return .red
        case .stopStalled:
            return .yellow
        }
    }

    var symbol: String {
        switch self {
        case .running:
            return "waveform.path.ecg"
        case .continue:
            return "play.fill"
        case .stopDone:
            return "checkmark.seal.fill"
        case .stopBlocked:
            return "hand.raised.fill"
        case .stopError:
            return "xmark.octagon.fill"
        case .stopStalled:
            return "pause.circle.fill"
        }
    }
}

enum EventKind: String, CaseIterable, Identifiable, Codable, Sendable {
    case assistantMessage = "Agent Message"
    case command = "Command"
    case commandOutput = "Output"
    case thought = "Thought"
    case toolCall = "Tool Call"
    case toolResponse = "Tool Response"
    case system = "System"

    var id: String { rawValue }

    var tint: Color {
        switch self {
        case .assistantMessage:
            return .pink
        case .command:
            return .cyan
        case .commandOutput:
            return .green
        case .thought:
            return .secondary
        case .toolCall:
            return .blue
        case .toolResponse:
            return .mint
        case .system:
            return .orange
        }
    }

    var symbol: String {
        switch self {
        case .assistantMessage:
            return "text.bubble.fill"
        case .command:
            return "terminal.fill"
        case .commandOutput:
            return "checkmark.rectangle.stack.fill"
        case .thought:
            return "brain.head.profile"
        case .toolCall:
            return "hammer.fill"
        case .toolResponse:
            return "shippingbox.fill"
        case .system:
            return "gearshape.2.fill"
        }
    }
}

enum EventFilter: String, CaseIterable, Identifiable, Codable, Sendable {
    case all = "All"
    case assistantMessage = "Agent Message"
    case command = "Command"
    case commandOutput = "Output"
    case thought = "Thought"
    case toolCall = "Tool Call"
    case toolResponse = "Tool Response"
    case system = "System"

    var id: String { rawValue }

    var eventKind: EventKind? {
        switch self {
        case .all:
            return nil
        case .assistantMessage:
            return .assistantMessage
        case .command:
            return .command
        case .commandOutput:
            return .commandOutput
        case .thought:
            return .thought
        case .toolCall:
            return .toolCall
        case .toolResponse:
            return .toolResponse
        case .system:
            return .system
        }
    }
}

struct SupervisorEvent: Identifiable, Hashable, Codable, Sendable {
    let id: UUID
    let timestamp: Date
    let kind: EventKind
    let title: String
    let body: String
    let accentName: String?

    init(
        id: UUID = UUID(),
        timestamp: Date = .now,
        kind: EventKind,
        title: String,
        body: String,
        accentName: String? = nil
    ) {
        self.id = id
        self.timestamp = timestamp
        self.kind = kind
        self.title = title
        self.body = body
        self.accentName = accentName
    }

    var accent: Color {
        guard let accentName else { return kind.tint }
        switch accentName {
        case "red":
            return .red
        case "green":
            return .green
        case "orange":
            return .orange
        case "blue":
            return .blue
        case "pink":
            return .pink
        case "cyan":
            return .cyan
        case "mint":
            return .mint
        default:
            return kind.tint
        }
    }
}

struct IterationRecord: Identifiable, Hashable, Codable, Sendable {
    let id: UUID
    var sessionNumber: Int
    var codexSessionID: String?
    var index: Int
    var startedAt: Date
    var commandLine: String
    var exitCode: Int?
    var lastMessage: String
    var decision: SupervisorAction
    var reason: String
    var doneCommandStatus: String
    var events: [SupervisorEvent]
    var isInFlight: Bool

    init(
        id: UUID = UUID(),
        sessionNumber: Int = 1,
        codexSessionID: String? = nil,
        index: Int,
        startedAt: Date = .now,
        commandLine: String = "",
        exitCode: Int? = nil,
        lastMessage: String = "",
        decision: SupervisorAction,
        reason: String,
        doneCommandStatus: String,
        events: [SupervisorEvent] = [],
        isInFlight: Bool = false
    ) {
        self.id = id
        self.sessionNumber = sessionNumber
        self.codexSessionID = codexSessionID
        self.index = index
        self.startedAt = startedAt
        self.commandLine = commandLine
        self.exitCode = exitCode
        self.lastMessage = lastMessage
        self.decision = decision
        self.reason = reason
        self.doneCommandStatus = doneCommandStatus
        self.events = events
        self.isInFlight = isInFlight
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case sessionNumber
        case codexSessionID
        case index
        case startedAt
        case commandLine
        case exitCode
        case lastMessage
        case decision
        case reason
        case doneCommandStatus
        case events
        case isInFlight
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        sessionNumber = try container.decodeIfPresent(Int.self, forKey: .sessionNumber) ?? 1
        codexSessionID = try container.decodeIfPresent(String.self, forKey: .codexSessionID)
        index = try container.decode(Int.self, forKey: .index)
        startedAt = try container.decodeIfPresent(Date.self, forKey: .startedAt) ?? .now
        commandLine = try container.decodeIfPresent(String.self, forKey: .commandLine) ?? ""
        exitCode = try container.decodeIfPresent(Int.self, forKey: .exitCode)
        lastMessage = try container.decodeIfPresent(String.self, forKey: .lastMessage) ?? ""
        decision = try container.decodeIfPresent(SupervisorAction.self, forKey: .decision) ?? .running
        reason = try container.decodeIfPresent(String.self, forKey: .reason) ?? ""
        doneCommandStatus = try container.decodeIfPresent(String.self, forKey: .doneCommandStatus) ?? ""
        events = try container.decodeIfPresent([SupervisorEvent].self, forKey: .events) ?? []
        isInFlight = try container.decodeIfPresent(Bool.self, forKey: .isInFlight) ?? false
    }
}

struct RunConfiguration: Hashable, Codable, Sendable {
    var prompt: String
    var workdir: String
    var codexBin: String
    var model: String
    var doneMarker: String
    var doneCommand: String
    var maxIterations: Int
    var repeatThreshold: Int
    var resumePrompt: String
    var resumeSessionID: String
    var autoMode: AutoMode
    var startByResumingLastSession: Bool

    init(
        prompt: String,
        workdir: String,
        codexBin: String,
        model: String,
        doneMarker: String,
        doneCommand: String,
        maxIterations: Int,
        repeatThreshold: Int,
        resumePrompt: String,
        resumeSessionID: String,
        autoMode: AutoMode,
        startByResumingLastSession: Bool
    ) {
        self.prompt = prompt
        self.workdir = workdir
        self.codexBin = codexBin
        self.model = model
        self.doneMarker = doneMarker
        self.doneCommand = doneCommand
        self.maxIterations = maxIterations
        self.repeatThreshold = repeatThreshold
        self.resumePrompt = resumePrompt
        self.resumeSessionID = resumeSessionID
        self.autoMode = autoMode
        self.startByResumingLastSession = startByResumingLastSession
    }

    static let `default` = RunConfiguration(
        prompt: "修复这个仓库里的失败测试，并在完成前持续推进。",
        workdir: FileManager.default.currentDirectoryPath,
        codexBin: "codex",
        model: "",
        doneMarker: "TASK_DONE",
        doneCommand: "",
        maxIterations: 8,
        repeatThreshold: 2,
        resumePrompt: "继续执行，不要停在阶段性汇报。如果还能推进，就继续分析、改动、运行、修复和验证。只有在真正完成、需要用户决策、缺少凭据权限，或遇到基础设施错误时才停下。",
        resumeSessionID: "",
        autoMode: .standard,
        startByResumingLastSession: false
    )

    private enum CodingKeys: String, CodingKey {
        case prompt
        case workdir
        case codexBin
        case model
        case doneMarker
        case doneCommand
        case maxIterations
        case repeatThreshold
        case resumePrompt
        case resumeSessionID
        case autoMode
        case startByResumingLastSession
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = Self.default
        prompt = try container.decodeIfPresent(String.self, forKey: .prompt) ?? defaults.prompt
        workdir = try container.decodeIfPresent(String.self, forKey: .workdir) ?? defaults.workdir
        codexBin = try container.decodeIfPresent(String.self, forKey: .codexBin) ?? defaults.codexBin
        model = try container.decodeIfPresent(String.self, forKey: .model) ?? defaults.model
        doneMarker = try container.decodeIfPresent(String.self, forKey: .doneMarker) ?? defaults.doneMarker
        doneCommand = try container.decodeIfPresent(String.self, forKey: .doneCommand) ?? defaults.doneCommand
        maxIterations = try container.decodeIfPresent(Int.self, forKey: .maxIterations) ?? defaults.maxIterations
        repeatThreshold = try container.decodeIfPresent(Int.self, forKey: .repeatThreshold) ?? defaults.repeatThreshold
        resumePrompt = try container.decodeIfPresent(String.self, forKey: .resumePrompt) ?? defaults.resumePrompt
        resumeSessionID = try container.decodeIfPresent(String.self, forKey: .resumeSessionID) ?? defaults.resumeSessionID
        autoMode = try container.decodeIfPresent(AutoMode.self, forKey: .autoMode) ?? defaults.autoMode
        startByResumingLastSession = try container.decodeIfPresent(Bool.self, forKey: .startByResumingLastSession) ?? defaults.startByResumingLastSession
    }
}

enum AutoMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case standard = "Standard"
    case fullAuto = "Full Auto"
    case dangerous = "Dangerous"

    var id: String { rawValue }

    var description: String {
        switch self {
        case .standard:
            return "保留正常审批与沙箱约束"
        case .fullAuto:
            return "使用 codex 的 full-auto 模式"
        case .dangerous:
            return "透传危险无沙箱模式"
        }
    }
}

struct SessionSummary: Identifiable, Hashable, Sendable {
    let sessionNumber: Int
    let codexSessionID: String?
    let iterationCount: Int
    let latestReason: String
    let latestDecision: SupervisorAction
    let latestStartedAt: Date

    var id: Int { sessionNumber }
}

@MainActor
final class SupervisorStore: ObservableObject {
    @Published var configuration: RunConfiguration
    @Published var iterations: [IterationRecord]
    @Published var isRunning: Bool
    @Published var selectedIterationID: IterationRecord.ID?
    @Published var selectedSessionNumber: Int?
    @Published var searchText = ""
    @Published var selectedEventFilter: EventFilter = .all
    @Published var currentStatus = "Idle"
    @Published var currentCommand = ""
    @Published var errorMessage: String?
    @Published var activeSessionNumber: Int?
    @Published var currentCodexSessionID: String?

    private let runner = AgentSupervisorRunner()
    private var cancellables: Set<AnyCancellable> = []

    init(
        configuration: RunConfiguration = .default,
        iterations: [IterationRecord] = [],
        isRunning: Bool = false,
        loadPersistedState: Bool = true
    ) {
        let persisted = loadPersistedState ? SupervisorPersistence.load() : nil
        self.configuration = persisted?.configuration ?? configuration
        self.iterations = persisted?.iterations ?? iterations
        self.isRunning = isRunning
        self.selectedSessionNumber = self.iterations.first?.sessionNumber
        self.selectedIterationID = self.iterations.first?.id
        bindPersistence()
    }

    var displayedIterations: [IterationRecord] {
        guard let selectedSessionNumber else { return iterations }
        return iterations.filter { $0.sessionNumber == selectedSessionNumber }
    }

    var sessionSummaries: [SessionSummary] {
        let grouped = Dictionary(grouping: iterations, by: \.sessionNumber)
        return grouped.compactMap { sessionNumber, records in
            guard let latest = records.max(by: { $0.startedAt < $1.startedAt }) else { return nil }
            return SessionSummary(
                sessionNumber: sessionNumber,
                codexSessionID: latest.codexSessionID ?? records.compactMap(\.codexSessionID).first,
                iterationCount: records.count,
                latestReason: latest.reason,
                latestDecision: latest.decision,
                latestStartedAt: latest.startedAt
            )
        }
        .sorted(by: { $0.sessionNumber > $1.sessionNumber })
    }

    var selectedIteration: IterationRecord? {
        guard let selectedIterationID else { return displayedIterations.first ?? iterations.first }
        return iterations.first(where: { $0.id == selectedIterationID })
    }

    var filteredEvents: [SupervisorEvent] {
        guard let selectedIteration else { return [] }
        let scopedEvents = selectedEventFilter.eventKind.map { kind in
            selectedIteration.events.filter { $0.kind == kind }
        } ?? selectedIteration.events
        let keyword = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !keyword.isEmpty else { return scopedEvents }
        return scopedEvents.filter {
            $0.title.localizedCaseInsensitiveContains(keyword)
                || $0.body.localizedCaseInsensitiveContains(keyword)
                || $0.kind.rawValue.localizedCaseInsensitiveContains(keyword)
        }
    }

    var overview: (continueCount: Int, blockedCount: Int, errorCount: Int, avgCommands: Double) {
        let continueCount = iterations.filter { $0.decision == .continue }.count
        let blockedCount = iterations.filter { $0.decision == .stopBlocked || $0.decision == .stopStalled }.count
        let errorCount = iterations.filter { $0.decision == .stopError }.count
        let commandCounts = iterations.map { record in
            record.events.filter { $0.kind == .command }.count
        }
        let average = commandCounts.isEmpty ? 0 : Double(commandCounts.reduce(0, +)) / Double(commandCounts.count)
        return (continueCount, blockedCount, errorCount, average)
    }

    var preflightStatus: String {
        if let issue = validateConfiguration() {
            return "Preflight: \(issue)"
        }
        return "Preflight: ready"
    }

    func toggleRun() {
        if isRunning {
            runner.stop()
            isRunning = false
            currentStatus = "Stopping…"
            return
        }

        if let issue = validateConfiguration() {
            errorMessage = issue
            currentStatus = "Preflight failed"
            return
        }

        errorMessage = nil
        isRunning = true
        currentStatus = "Launching…"
        currentCodexSessionID = nil

        let shouldResume = configuration.startByResumingLastSession || !configuration.resumeSessionID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let sessionNumber = (iterations.map(\.sessionNumber).max() ?? 0) + 1
        activeSessionNumber = sessionNumber
        selectedSessionNumber = sessionNumber
        let liveConfig = configuration
        runner.start(
            configuration: liveConfig,
            startByResumingLastSession: shouldResume,
            onRunState: { [weak self] running, status in
                guard let self else { return }
                self.isRunning = running
                self.currentStatus = status
                if !running {
                    self.currentCommand = ""
                    self.activeSessionNumber = nil
                }
            },
            onIterationStarted: { [weak self] iterationIndex, commandLine in
                guard let self else { return }
                let record = IterationRecord(
                    sessionNumber: sessionNumber,
                    index: iterationIndex,
                    commandLine: commandLine,
                    decision: .running,
                    reason: "Codex 正在执行",
                    doneCommandStatus: "In progress",
                    isInFlight: true
                )
                self.iterations.insert(record, at: 0)
                self.selectedIterationID = record.id
                self.currentCommand = commandLine
            },
            onSessionIdentified: { [weak self] iterationIndex, codexSessionID in
                guard let self else { return }
                self.currentCodexSessionID = codexSessionID
                self.updateIteration(sessionNumber: sessionNumber, iterationIndex: iterationIndex) { record in
                    record.codexSessionID = codexSessionID
                }
            },
            onEvent: { [weak self] iterationIndex, event in
                guard let self else { return }
                self.updateIteration(sessionNumber: sessionNumber, iterationIndex: iterationIndex) { record in
                    record.events.append(event)
                }
            },
            onIterationCompleted: { [weak self] iterationIndex, summary in
                guard let self else { return }
                self.updateIteration(sessionNumber: sessionNumber, iterationIndex: iterationIndex) { record in
                    record.exitCode = summary.exitCode
                    record.lastMessage = summary.lastMessage
                    record.decision = summary.action
                    record.reason = summary.reason
                    record.doneCommandStatus = summary.doneCommandStatus
                    record.isInFlight = false
                }
                self.currentCommand = ""
            },
            onError: { [weak self] message in
                guard let self else { return }
                self.errorMessage = message
                self.currentStatus = message
                self.isRunning = false
            }
        )
    }

    func selectLatestIteration() {
        selectedIterationID = displayedIterations.first?.id ?? iterations.first?.id
    }

    func selectSession(_ sessionNumber: Int?) {
        selectedSessionNumber = sessionNumber
        selectedIterationID = displayedIterations.first?.id ?? iterations.first?.id
    }

    func resetHistory() {
        guard isRunning == false else { return }
        iterations = []
        selectedIterationID = nil
        currentCommand = ""
        currentStatus = "Idle"
        errorMessage = nil
        activeSessionNumber = nil
        currentCodexSessionID = nil
        selectedSessionNumber = nil
        SupervisorPersistence.clear()
    }

    private func updateIteration(sessionNumber: Int, iterationIndex: Int, mutate: (inout IterationRecord) -> Void) {
        guard let offset = iterations.firstIndex(where: {
            $0.sessionNumber == sessionNumber && $0.index == iterationIndex
        }) else { return }
        mutate(&iterations[offset])
    }

    private func bindPersistence() {
        $configuration
            .dropFirst()
            .sink { [weak self] _ in
                self?.savePersistence()
            }
            .store(in: &cancellables)

        $iterations
            .dropFirst()
            .sink { [weak self] _ in
                self?.savePersistence()
            }
            .store(in: &cancellables)
    }

    private func savePersistence() {
        SupervisorPersistence.save(
            PersistedSupervisorState(
                configuration: configuration,
                iterations: iterations
            )
        )
    }

    private func validateConfiguration() -> String? {
        let workdirURL = URL(fileURLWithPath: configuration.workdir, isDirectory: true)
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: workdirURL.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            return "workdir does not exist: \(configuration.workdir)"
        }

        guard resolveExecutable(configuration.codexBin) != nil else {
            return "codex bin is not executable: \(configuration.codexBin)"
        }

        return nil
    }

    private func resolveExecutable(_ rawValue: String) -> String? {
        let trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.isEmpty == false else { return nil }

        if trimmed.contains("/") {
            return FileManager.default.isExecutableFile(atPath: trimmed) ? trimmed : nil
        }

        let pathValue = ProcessInfo.processInfo.environment["PATH"] ?? ""
        for component in pathValue.split(separator: ":") {
            let candidate = URL(fileURLWithPath: String(component), isDirectory: true)
                .appendingPathComponent(trimmed)
                .path
            if FileManager.default.isExecutableFile(atPath: candidate) {
                return candidate
            }
        }
        return nil
    }

    static let preview: SupervisorStore = {
        let store = SupervisorStore(
            configuration: .default,
            iterations: PreviewData.iterations,
            isRunning: true,
            loadPersistedState: false
        )
        store.currentStatus = "Running preview"
        store.activeSessionNumber = 2
        store.currentCodexSessionID = "thread_preview_002"
        return store
    }()
}

enum PreviewData {
    static let iterations: [IterationRecord] = [
        IterationRecord(
            sessionNumber: 2,
            codexSessionID: "thread_preview_002",
            index: 3,
            commandLine: "codex exec --cd /Users/derek/Projects/agent_supervisor --json -o /tmp/last_message.txt 继续执行",
            exitCode: 0,
            lastMessage: "我先检查失败测试和相关数据构建脚本，然后继续修复并验证。",
            decision: .continue,
            reason: "progress update without completion signal",
            doneCommandStatus: "pytest -q 仍失败: 3 tests failed",
            events: [
                SupervisorEvent(kind: .assistantMessage, title: "Agent Message", body: "我先检查失败测试和相关数据构建脚本，然后继续修复并验证。", accentName: "pink"),
                SupervisorEvent(kind: .command, title: "Running Command", body: "pytest -q", accentName: "cyan"),
                SupervisorEvent(kind: .commandOutput, title: "Command Output", body: "FAILED tests/test_splits.py::test_build_multitask_v3\nFAILED tests/test_source_qc.py::test_render_status", accentName: "green"),
                SupervisorEvent(kind: .thought, title: "Thought", body: "失败集中在 source qc 统计与训练切分字段不一致，先沿数据管线回溯。")
            ]
        ),
        IterationRecord(
            sessionNumber: 1,
            codexSessionID: "thread_preview_001",
            index: 2,
            commandLine: "codex exec resume --last 继续执行",
            exitCode: 0,
            lastMessage: "需要你确认是继续沿用 Schema V3，还是兼容旧版 status 字段？",
            decision: .stopBlocked,
            reason: "assistant ended with a question",
            doneCommandStatus: "done command skipped",
            events: [
                SupervisorEvent(kind: .assistantMessage, title: "Agent Message", body: "需要你确认是继续沿用 Schema V3，还是兼容旧版 status 字段？", accentName: "pink"),
                SupervisorEvent(kind: .system, title: "Decision Trigger", body: "question detected -> stop_blocked", accentName: "orange")
            ]
        ),
        IterationRecord(
            sessionNumber: 1,
            codexSessionID: "thread_preview_001",
            index: 1,
            commandLine: "codex exec --json -o /tmp/last_message.txt 修复这个仓库里的失败测试",
            exitCode: 1,
            lastMessage: "",
            decision: .stopError,
            reason: "infrastructure error detected: failed to connect to websocket",
            doneCommandStatus: "done command skipped",
            events: [
                SupervisorEvent(kind: .system, title: "Infra Error", body: "failed to connect to websocket", accentName: "red")
            ]
        )
    ]
}
