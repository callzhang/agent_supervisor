import Foundation

struct IterationSummary: Sendable {
    let exitCode: Int
    let lastMessage: String
    let action: SupervisorAction
    let reason: String
    let doneCommandStatus: String
}

private struct Observation: Sendable {
    let exitCode: Int
    let lastMessage: String
    let rawLines: [String]
}

private struct Decision: Sendable {
    let action: SupervisorAction
    let reason: String
}

private struct DoneCommandEvaluation: Sendable {
    let passed: Bool?
    let failingCommand: String?
    let events: [SupervisorEvent]
}

final class AgentSupervisorRunner: @unchecked Sendable {
    private let infrastructurePatterns = [
        "invalid_token",
        "no authorization provided",
        "authrequired(",
        "transport channel closed",
        "failed to connect to websocket",
        "unexpected status 404 not found",
        "reconnecting...",
        "worker quit with fatal",
    ]

    private let blockedPatterns = [
        "i need",
        "need you to",
        "please provide",
        "please confirm",
        "which option",
        "which one",
        "what should i",
        "what do you want",
        "do you want me to",
        "i'm blocked",
        "im blocked",
        "cannot proceed without",
        "can't proceed without",
        "waiting for your",
        "need your",
    ]

    private let progressPatterns = [
        "i'll",
        "i will",
        "next i",
        "next step",
        "i'm going to",
        "im going to",
        "i'm checking",
        "im checking",
        "i'm investigating",
        "im investigating",
        "i'm updating",
        "im updating",
        "continuing",
        "working on",
    ]

    private var currentProcess: Process?
    private var shouldStop = false

    func start(
        configuration: RunConfiguration,
        startByResumingLastSession: Bool,
        onRunState: @escaping @MainActor @Sendable (Bool, String) -> Void,
        onIterationStarted: @escaping @MainActor @Sendable (Int, String) -> Void,
        onSessionIdentified: @escaping @MainActor @Sendable (Int, String) -> Void,
        onEvent: @escaping @MainActor @Sendable (Int, SupervisorEvent) -> Void,
        onIterationCompleted: @escaping @MainActor @Sendable (Int, IterationSummary) -> Void,
        onError: @escaping @MainActor @Sendable (String) -> Void
    ) {
        shouldStop = false

        Task.detached(priority: .userInitiated) { [weak self] in
            guard let self else { return }
            await onRunState(true, "Running")

            do {
                try await self.runLoop(
                    configuration: configuration,
                    startByResumingLastSession: startByResumingLastSession,
                    onRunState: onRunState,
                    onIterationStarted: onIterationStarted,
                    onSessionIdentified: onSessionIdentified,
                    onEvent: onEvent,
                    onIterationCompleted: onIterationCompleted
                )
                await onRunState(false, self.shouldStop ? "Stopped" : "Idle")
            } catch {
                await onError(error.localizedDescription)
                await onRunState(false, "Error")
            }
        }
    }

    func stop() {
        shouldStop = true
        currentProcess?.terminate()
    }

    private func runLoop(
        configuration: RunConfiguration,
        startByResumingLastSession: Bool,
        onRunState: @escaping @MainActor @Sendable (Bool, String) -> Void,
        onIterationStarted: @escaping @MainActor @Sendable (Int, String) -> Void,
        onSessionIdentified: @escaping @MainActor @Sendable (Int, String) -> Void,
        onEvent: @escaping @MainActor @Sendable (Int, SupervisorEvent) -> Void,
        onIterationCompleted: @escaping @MainActor @Sendable (Int, IterationSummary) -> Void
    ) async throws {
        let tempDirURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("codex-supervisor-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDirURL, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.removeItem(at: tempDirURL)
        }

        let lastMessageURL = tempDirURL.appendingPathComponent("last_message.txt")
        var lastMessages: [String] = []

        for iteration in 1...configuration.maxIterations {
            if shouldStop {
                break
            }

            let prompt = iteration == 1 ? configuration.prompt : configuration.resumePrompt
            let resume = iteration == 1 ? startByResumingLastSession : true
            let command = buildCodexCommand(
                configuration: configuration,
                prompt: prompt,
                outputLastMessageURL: lastMessageURL,
                resume: resume,
                useSpecificResumeSession: iteration == 1
            )

            await onRunState(true, "Iteration \(iteration)")
            await onIterationStarted(iteration, command.joined(separator: " "))

            let observation = try await runCodex(
                command: command,
                lastMessageURL: lastMessageURL,
                iterationIndex: iteration,
                onSessionIdentified: onSessionIdentified,
                onEvent: onEvent
            )

            lastMessages.append(observation.lastMessage)
            let repeated = observation.lastMessage.isEmpty == false
                && lastMessages.filter { $0 == observation.lastMessage }.count >= configuration.repeatThreshold

            let doneCommands = splitConfigList(configuration.doneCommand)
            let doneMarkers = splitConfigList(configuration.doneMarker)
            let doneEvaluation = try await evaluateDoneCommands(doneCommands, workdir: configuration.workdir)
            for event in doneEvaluation.events {
                await onEvent(iteration, event)
            }
            let decision = decideNextAction(
                observation: observation,
                doneMarkers: doneMarkers,
                doneCommandsPassed: doneEvaluation.passed,
                repeatedLastMessage: repeated
            )

            let failingCommand = doneEvaluation.failingCommand.map { " | \($0)" } ?? ""
            let doneStatus: String
            if doneCommands.isEmpty {
                doneStatus = "done command skipped"
            } else if doneEvaluation.passed == true {
                doneStatus = "all done commands passed"
            } else {
                doneStatus = "done command still failing\(failingCommand)"
            }

            await onIterationCompleted(
                iteration,
                IterationSummary(
                    exitCode: observation.exitCode,
                    lastMessage: observation.lastMessage,
                    action: decision.action,
                    reason: decision.reason,
                    doneCommandStatus: doneStatus
                )
            )

            if decision.action != .continue || shouldStop {
                break
            }
        }
    }

    private func buildCodexCommand(
        configuration: RunConfiguration,
        prompt: String,
        outputLastMessageURL: URL,
        resume: Bool,
        useSpecificResumeSession: Bool
    ) -> [String] {
        var command = [
            configuration.codexBin,
            "exec",
            "--cd", configuration.workdir,
            "--json",
            "-o", outputLastMessageURL.path,
        ]

        if resume {
            let resumeSessionID = configuration.resumeSessionID.trimmingCharacters(in: .whitespacesAndNewlines)
            if useSpecificResumeSession, resumeSessionID.isEmpty == false {
                command.append(contentsOf: ["resume", resumeSessionID])
            } else {
                command.append(contentsOf: ["resume", "--last"])
            }
        }

        if configuration.model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false {
            command.append(contentsOf: ["--model", configuration.model])
        }

        switch configuration.autoMode {
        case .standard:
            break
        case .fullAuto:
            command.append("--full-auto")
        case .dangerous:
            command.append("--dangerously-bypass-approvals-and-sandbox")
        }

        command.append(prompt)
        return command
    }

    private func runCodex(
        command: [String],
        lastMessageURL: URL,
        iterationIndex: Int,
        onSessionIdentified: @escaping @MainActor @Sendable (Int, String) -> Void,
        onEvent: @escaping @MainActor @Sendable (Int, SupervisorEvent) -> Void
    ) async throws -> Observation {
        try "".write(to: lastMessageURL, atomically: true, encoding: .utf8)

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = command

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe

        let stateQueue = DispatchQueue(label: "AgentSupervisorRunner.stdout")
        var rawLines: [String] = []
        var remainder = ""

        func consume(_ chunk: String) {
            stateQueue.sync {
                remainder.append(chunk)
                while let range = remainder.range(of: "\n") {
                    let line = String(remainder[..<range.lowerBound])
                    remainder = String(remainder[range.upperBound...])
                    rawLines.append(line)
                    if let sessionID = self.extractThreadID(from: line) {
                        Task { @MainActor in
                            onSessionIdentified(iterationIndex, sessionID)
                        }
                    }
                    if let event = self.makeEvent(from: line) {
                        Task { @MainActor in
                            onEvent(iterationIndex, event)
                        }
                    }
                }
            }
        }

        return try await withCheckedThrowingContinuation { continuation in
            pipe.fileHandleForReading.readabilityHandler = { handle in
                let data = handle.availableData
                guard data.isEmpty == false else { return }
                let text = String(decoding: data, as: UTF8.self)
                consume(text)
            }

            process.terminationHandler = { process in
                pipe.fileHandleForReading.readabilityHandler = nil
                stateQueue.sync {
                    if remainder.isEmpty == false {
                        rawLines.append(remainder)
                        if let sessionID = self.extractThreadID(from: remainder) {
                            Task { @MainActor in
                                onSessionIdentified(iterationIndex, sessionID)
                            }
                        }
                        if let event = self.makeEvent(from: remainder) {
                            Task { @MainActor in
                                onEvent(iterationIndex, event)
                            }
                        }
                        remainder = ""
                    }
                }

                let lastMessage = ((try? String(contentsOf: lastMessageURL, encoding: .utf8)) ?? "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)

                self.currentProcess = nil
                continuation.resume(
                    returning: Observation(
                        exitCode: Int(process.terminationStatus),
                        lastMessage: lastMessage,
                        rawLines: rawLines
                    )
                )
            }

            do {
                try process.run()
                self.currentProcess = process
            } catch {
                pipe.fileHandleForReading.readabilityHandler = nil
                continuation.resume(throwing: error)
            }
        }
    }

    private func evaluateDoneCommands(_ commands: [String], workdir: String) async throws -> DoneCommandEvaluation {
        guard commands.isEmpty == false else {
            return DoneCommandEvaluation(passed: nil, failingCommand: nil, events: [])
        }

        var events: [SupervisorEvent] = []
        for command in commands {
            events.append(
                SupervisorEvent(
                    kind: .command,
                    title: "Done Command",
                    body: command,
                    accentName: "cyan"
                )
            )

            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/bash")
            process.arguments = ["-lc", command]
            process.currentDirectoryURL = URL(fileURLWithPath: workdir, isDirectory: true)
            let stdout = Pipe()
            let stderr = Pipe()
            process.standardOutput = stdout
            process.standardError = stderr
            try process.run()
            process.waitUntilExit()
            let stdoutText = String(decoding: stdout.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            let stderrText = String(decoding: stderr.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            let combined = [stdoutText, stderrText]
                .filter { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false }
                .joined(separator: "\n")

            events.append(
                SupervisorEvent(
                    kind: .commandOutput,
                    title: "Done Command Output (code \(process.terminationStatus))",
                    body: combined.isEmpty ? "(no output)" : combined,
                    accentName: process.terminationStatus == 0 ? "green" : "red"
                )
            )
            if process.terminationStatus != 0 {
                return DoneCommandEvaluation(passed: false, failingCommand: command, events: events)
            }
        }

        return DoneCommandEvaluation(passed: true, failingCommand: nil, events: events)
    }

    private func decideNextAction(
        observation: Observation,
        doneMarkers: [String],
        doneCommandsPassed: Bool?,
        repeatedLastMessage: Bool
    ) -> Decision {
        let normalizedLast = normalize(observation.lastMessage)
        let normalizedBlob = normalize(observation.rawLines.joined(separator: "\n"))

        for marker in doneMarkers where marker.isEmpty == false {
            if normalizedLast.contains(normalize(marker)) {
                return Decision(action: .stopDone, reason: "last message contains done marker: \(marker)")
            }
        }

        if doneCommandsPassed == true {
            return Decision(action: .stopDone, reason: "all done commands passed")
        }

        if let infraPattern = containsAny(normalizedBlob, patterns: infrastructurePatterns) {
            return Decision(action: .stopError, reason: "infrastructure error detected: \(infraPattern)")
        }

        if repeatedLastMessage {
            return Decision(action: .stopStalled, reason: "same last message repeated")
        }

        if let blockedPattern = containsAny(normalizedLast, patterns: blockedPatterns) {
            return Decision(action: .stopBlocked, reason: "assistant asked for input: \(blockedPattern)")
        }

        if looksLikeQuestion(observation.lastMessage) {
            return Decision(action: .stopBlocked, reason: "assistant ended with a question")
        }

        if observation.exitCode != 0 && observation.lastMessage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return Decision(action: .stopError, reason: "codex exited with code \(observation.exitCode) without final message")
        }

        if containsAny(normalizedLast, patterns: progressPatterns) != nil {
            return Decision(action: .continue, reason: "progress update without completion signal")
        }

        if observation.lastMessage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false {
            return Decision(action: .continue, reason: "message present but no done or blocked signal")
        }

        return Decision(action: .stopError, reason: "no last message captured")
    }

    private func makeEvent(from line: String) -> SupervisorEvent? {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.isEmpty == false else { return nil }

        if let event = extractJSONObject(from: trimmed) {
            return renderEvent(from: event)
        }

        return SupervisorEvent(kind: .system, title: "Console", body: trimmed)
    }

    private func renderEvent(from payload: [String: Any]) -> SupervisorEvent? {
        let eventType = payload["type"] as? String ?? ""
        let item = payload["item"] as? [String: Any]
        let itemType = item?["type"] as? String ?? ""

        if eventType == "item.started", itemType == "command_execution" {
            let command = item?["command"] as? String ?? ""
            return SupervisorEvent(kind: .command, title: "Running Command", body: command, accentName: "cyan")
        }

        if eventType == "item.completed" {
            switch itemType {
            case "agent_message":
                let text = item?["text"] as? String ?? ""
                guard text.isEmpty == false else { return nil }
                return SupervisorEvent(kind: .assistantMessage, title: "Agent Message", body: text, accentName: "pink")
            case "command_execution":
                let output = item?["aggregated_output"] as? String ?? ""
                let exitCode = item?["exit_code"] as? Int ?? 0
                let title = "Command Output (code \(exitCode))"
                return SupervisorEvent(kind: .commandOutput, title: title, body: output.isEmpty ? "(no output)" : output, accentName: exitCode == 0 ? "green" : "red")
            case "thought":
                let text = item?["text"] as? String ?? ""
                guard text.isEmpty == false else { return nil }
                return SupervisorEvent(kind: .thought, title: "Thought", body: text)
            default:
                break
            }
        }

        switch eventType {
        case "thought":
            let text = payload["text"] as? String ?? ""
            return text.isEmpty ? nil : SupervisorEvent(kind: .thought, title: "Thought", body: text)
        case "thread.started":
            let threadID = payload["thread_id"] as? String ?? "unknown"
            return SupervisorEvent(kind: .system, title: "Session Started", body: threadID, accentName: "orange")
        case "call":
            let tool = payload["tool"] as? String ?? "unknown"
            let args = payload["args"]
            let body = stringifyJSON(args)
            return SupervisorEvent(kind: .toolCall, title: "Tool Call: \(tool)", body: body, accentName: "blue")
        case "response":
            let content = payload["content"]
            return SupervisorEvent(kind: .toolResponse, title: "Tool Response", body: stringifyJSON(content), accentName: "mint")
        case "print", "message":
            let text = (payload["text"] as? String) ?? (payload["message"] as? String) ?? ""
            return text.isEmpty ? nil : SupervisorEvent(kind: .system, title: "Console", body: text)
        case "summary":
            let text = payload["text"] as? String ?? ""
            return text.isEmpty ? nil : SupervisorEvent(kind: .assistantMessage, title: "Summary", body: text, accentName: "blue")
        case "thread.started", "turn.started", "turn.completed":
            return nil
        default:
            return SupervisorEvent(kind: .system, title: eventType.isEmpty ? "Event" : eventType, body: stringifyJSON(payload))
        }
    }

    private func extractJSONObject(from text: String) -> [String: Any]? {
        guard text.hasPrefix("{"), text.hasSuffix("}") else { return nil }
        guard let data = text.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        return object
    }

    private func stringifyJSON(_ object: Any?) -> String {
        guard let object else { return "" }
        if let string = object as? String {
            return string
        }
        guard JSONSerialization.isValidJSONObject(object),
              let data = try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted]),
              let string = String(data: data, encoding: .utf8) else {
            return String(describing: object)
        }
        return string
    }

    private func extractThreadID(from text: String) -> String? {
        guard let payload = extractJSONObject(from: text),
              (payload["type"] as? String) == "thread.started" else {
            return nil
        }
        let threadID = payload["thread_id"] as? String ?? ""
        return threadID.isEmpty ? nil : threadID
    }

    private func splitConfigList(_ rawValue: String) -> [String] {
        rawValue
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { $0.isEmpty == false }
    }

    private func normalize(_ text: String) -> String {
        text
            .lowercased()
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }

    private func containsAny(_ text: String, patterns: [String]) -> String? {
        for pattern in patterns where text.contains(pattern) {
            return pattern
        }
        return nil
    }

    private func looksLikeQuestion(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.hasSuffix("?") || trimmed.hasSuffix("？")
    }
}
