import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var store: SupervisorStore

    var body: some View {
        NavigationSplitView {
            SidebarView()
        } content: {
            TimelineView()
        } detail: {
            InspectorView()
        }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    store.toggleRun()
                } label: {
                    Label(store.isRunning ? "Stop" : "Start", systemImage: store.isRunning ? "stop.fill" : "play.fill")
                }

                Button {
                    store.selectLatestIteration()
                } label: {
                    Label("Jump to Latest", systemImage: "arrow.up.forward.square")
                }

                Button(role: .destructive) {
                    store.resetHistory()
                } label: {
                    Label("Clear History", systemImage: "trash")
                }
                .disabled(store.isRunning)
            }
        }
    }
}

private struct SidebarView: View {
    @EnvironmentObject private var store: SupervisorStore

    var body: some View {
        List(selection: $store.selectedIterationID) {
            Section("Run") {
                RunHeaderCard()
                    .listRowInsets(EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12))
                    .listRowBackground(Color.clear)
            }

            Section("Sessions") {
                SessionRow(
                    title: "All Sessions",
                    subtitle: "\(store.iterations.count) iterations",
                    decision: nil,
                    isSelected: store.selectedSessionNumber == nil
                )
                .contentShape(Rectangle())
                .onTapGesture {
                    store.selectSession(nil)
                }

                ForEach(store.sessionSummaries) { session in
                    SessionRow(
                        title: "Session \(session.sessionNumber)",
                        subtitle: session.codexSessionID ?? session.latestReason,
                        decision: session.latestDecision,
                        isSelected: store.selectedSessionNumber == session.sessionNumber
                    )
                    .contentShape(Rectangle())
                    .onTapGesture {
                        store.selectSession(session.sessionNumber)
                    }
                }
            }

            Section("Iterations") {
                ForEach(store.displayedIterations) { iteration in
                    IterationRow(iteration: iteration)
                        .tag(iteration.id)
                }
            }
        }
        .listStyle(.sidebar)
        .navigationTitle("Supervisor")
    }
}

private struct RunHeaderCard: View {
    @EnvironmentObject private var store: SupervisorStore

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Agent Supervisor")
                        .font(.system(size: 26, weight: .bold, design: .rounded))
                    Text("把 CLI 监督循环转成可观察、可恢复的 macOS 控制台。")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Text(store.currentStatus)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(store.isRunning ? .indigo : .secondary)
                    if let activeSessionNumber = store.activeSessionNumber {
                        Text("Session \(activeSessionNumber)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    if let currentCodexSessionID = store.currentCodexSessionID {
                        Text(currentCodexSessionID)
                            .font(.system(.caption2, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                    Text(store.preflightStatus)
                        .font(.caption2)
                        .foregroundStyle(store.errorMessage == nil ? .secondary : .red)
                }
                Spacer()
                StatusPill(
                    title: store.isRunning ? "Running" : "Idle",
                    color: store.isRunning ? .green : .secondary,
                    symbol: store.isRunning ? "waveform.path.ecg" : "pause.circle.fill"
                )
            }

            HStack(spacing: 12) {
                MetricCard(title: "继续", value: "\(store.overview.continueCount)", color: .green)
                MetricCard(title: "阻塞", value: "\(store.overview.blockedCount)", color: .orange)
                MetricCard(title: "错误", value: "\(store.overview.errorCount)", color: .red)
                MetricCard(title: "平均命令", value: String(format: "%.1f", store.overview.avgCommands), color: .blue)
            }

            if store.currentCommand.isEmpty == false {
                Text(store.currentCommand)
                    .font(.system(.caption, design: .monospaced))
                    .lineLimit(2)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.white.opacity(0.72))
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }

            if let errorMessage = store.errorMessage {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
        .padding(18)
        .background(
            LinearGradient(
                colors: [Color(red: 0.93, green: 0.97, blue: 0.95), Color(red: 0.94, green: 0.95, blue: 0.99)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}

private struct MetricCard: View {
    let title: String
    let value: String
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Circle()
                .fill(color)
                .frame(width: 10, height: 10)
            Text(value)
                .font(.system(size: 22, weight: .bold, design: .rounded))
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(.white.opacity(0.72))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

private struct SessionRow: View {
    let title: String
    let subtitle: String
    let decision: SupervisorAction?
    let isSelected: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: decision?.symbol ?? "square.stack.3d.up.fill")
                .foregroundStyle(decision?.tint ?? .secondary)
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.headline)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer()
        }
        .padding(.vertical, 4)
        .opacity(isSelected ? 1 : 0.78)
    }
}

private struct IterationRow: View {
    let iteration: IterationRecord

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: iteration.decision.symbol)
                .foregroundStyle(iteration.decision.tint)
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Run \(iteration.sessionNumber) · Iteration \(iteration.index)")
                        .font(.headline)
                    Spacer()
                    Text(iteration.startedAt, style: .time)
                        .foregroundStyle(.secondary)
                }
                Text(iteration.reason)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                if iteration.commandLine.isEmpty == false {
                    Text(iteration.commandLine)
                        .font(.system(.caption2, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                if let codexSessionID = iteration.codexSessionID {
                    Text(codexSessionID)
                        .font(.system(.caption2, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                if !iteration.lastMessage.isEmpty {
                    Text(iteration.lastMessage)
                        .font(.caption)
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                }
            }
        }
        .padding(.vertical, 6)
    }
}

private struct TimelineView: View {
    @EnvironmentObject private var store: SupervisorStore

    var body: some View {
        VStack(spacing: 0) {
            TimelineHeader()
            Divider()
            if store.filteredEvents.isEmpty {
                ContentUnavailableView("没有匹配事件", systemImage: "line.3.horizontal.decrease.circle")
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 18) {
                        ForEach(store.filteredEvents) { event in
                            EventCard(event: event)
                        }
                    }
                    .padding(24)
                }
                .background(Color(nsColor: .textBackgroundColor))
            }
        }
        .navigationTitle(
            store.selectedIteration.map { "Run \($0.sessionNumber) · Iteration \($0.index)" } ?? "Timeline"
        )
    }
}

private struct TimelineHeader: View {
    @EnvironmentObject private var store: SupervisorStore

    var body: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text(store.selectedIteration?.reason ?? "No selection")
                    .font(.title3.weight(.semibold))
                Text(store.selectedIteration?.doneCommandStatus ?? "")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Text("\(store.filteredEvents.count) events shown")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let commandLine = store.selectedIteration?.commandLine, commandLine.isEmpty == false {
                    Text(commandLine)
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
            Spacer()
            Picker("Event Filter", selection: $store.selectedEventFilter) {
                ForEach(EventFilter.allCases) { filter in
                    Text(filter.rawValue).tag(filter)
                }
            }
            .pickerStyle(.menu)
            .frame(width: 150)
            TextField("搜索事件 / 输出", text: $store.searchText)
                .textFieldStyle(.roundedBorder)
                .frame(maxWidth: 260)
        }
        .padding(20)
        .background(.bar)
    }
}

private struct EventCard: View {
    let event: SupervisorEvent

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(event.accent.opacity(0.14))
                    .frame(width: 42, height: 42)
                Image(systemName: event.kind.symbol)
                    .foregroundStyle(event.accent)
            }

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(event.title)
                        .font(.headline)
                    Spacer()
                    Text(event.kind.rawValue)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(event.accent)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(event.accent.opacity(0.12))
                        .clipShape(Capsule())
                    Text(event.timestamp, style: .time)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                EventBody(event: event)
            }
        }
    }
}

private struct EventBody: View {
    let event: SupervisorEvent
    @State private var isExpanded = false

    private let collapsedLineLimit = 12

    private var lines: [Substring] {
        event.body.split(separator: "\n", omittingEmptySubsequences: false)
    }

    private var needsCollapse: Bool {
        lines.count > collapsedLineLimit
    }

    private var displayedBody: String {
        guard needsCollapse, !isExpanded else { return event.body }
        let prefix = lines.prefix(collapsedLineLimit).map(String.init).joined(separator: "\n")
        let hiddenCount = lines.count - collapsedLineLimit
        return "\(prefix)\n\n... \(hiddenCount) more lines"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(displayedBody)
                .font(.system(.body, design: .monospaced))
                .textSelection(.enabled)
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(nsColor: .controlBackgroundColor))
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

            if needsCollapse {
                Button(isExpanded ? "Collapse Output" : "Expand Output") {
                    isExpanded.toggle()
                }
                .buttonStyle(.link)
            }
        }
    }
}

private struct InspectorView: View {
    @EnvironmentObject private var store: SupervisorStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let iteration = store.selectedIteration {
                    DecisionCard(iteration: iteration)
                    ConfigCard()
                    ResumePromptCard()
                } else {
                    ContentUnavailableView("选择一次迭代", systemImage: "sidebar.left")
                }
            }
            .padding(24)
        }
        .background(Color(nsColor: .underPageBackgroundColor))
    }
}

private struct DecisionCard: View {
    let iteration: IterationRecord

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Decision Engine")
                    .font(.title3.weight(.semibold))
                Spacer()
                StatusPill(
                    title: iteration.decision.rawValue,
                    color: iteration.decision.tint,
                    symbol: iteration.decision.symbol
                )
            }
            LabeledContent("Reason", value: iteration.reason)
            LabeledContent("Exit Code", value: iteration.exitCode.map(String.init) ?? "Running")
            LabeledContent("Last Message", value: iteration.lastMessage.isEmpty ? "None" : iteration.lastMessage)
            LabeledContent("Done Command", value: iteration.doneCommandStatus)
            LabeledContent("Codex Session", value: iteration.codexSessionID ?? "Pending")
            LabeledContent("Command", value: iteration.commandLine.isEmpty ? "None" : iteration.commandLine)
        }
        .padding(18)
        .background(.background)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

private struct ConfigCard: View {
    @EnvironmentObject private var store: SupervisorStore

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Session Config")
                .font(.title3.weight(.semibold))
            LabeledContent("Prompt", value: store.configuration.prompt)
            LabeledContent("Workdir", value: store.configuration.workdir)
            LabeledContent("Codex Bin", value: store.configuration.codexBin)
            LabeledContent("Model", value: store.configuration.model)
            LabeledContent("Done Marker", value: store.configuration.doneMarker)
            LabeledContent("Done Command", value: store.configuration.doneCommand)
            LabeledContent("Resume Session", value: store.configuration.resumeSessionID.isEmpty ? "Last session" : store.configuration.resumeSessionID)
            LabeledContent("Auto Mode", value: store.configuration.autoMode.rawValue)
            LabeledContent("Start Resume", value: store.configuration.startByResumingLastSession ? "Yes" : "No")
            LabeledContent("Max Iterations", value: "\(store.configuration.maxIterations)")
            LabeledContent("Repeat Threshold", value: "\(store.configuration.repeatThreshold)")
        }
        .padding(18)
        .background(.background)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

private struct ResumePromptCard: View {
    @EnvironmentObject private var store: SupervisorStore

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Resume Prompt")
                .font(.title3.weight(.semibold))
            Text(store.configuration.resumePrompt)
                .font(.body)
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(nsColor: .controlBackgroundColor))
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .padding(18)
        .background(.background)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

private struct StatusPill: View {
    let title: String
    let color: Color
    let symbol: String

    var body: some View {
        Label(title, systemImage: symbol)
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(color.opacity(0.14))
            .foregroundStyle(color)
            .clipShape(Capsule())
    }
}

#Preview {
    ContentView()
        .environmentObject(SupervisorStore.preview)
}
