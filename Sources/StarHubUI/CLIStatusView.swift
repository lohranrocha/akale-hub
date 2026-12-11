import AppKit
import StarHubCore
import SwiftUI

/// Rodapé da barra lateral: quanto de cada assinatura já foi usado.
struct CLIStatusView: View {
    let model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Uso nas últimas 5 horas").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.muted)
                Spacer()
                Button {
                    Task { await model.detectCLIs() }
                } label: {
                    Image(systemName: "arrow.clockwise").font(.system(size: 11))
                }
                .buttonStyle(.plain)
                .foregroundStyle(Theme.muted)
                .help("Verificar de novo")
            }
            // O tempo até renovar anda sozinho.
            TimelineView(.periodic(from: .now, by: 60)) { context in
                VStack(spacing: 7) {
                    if model.config.connected.isEmpty {
                        Button("Conectar uma IA") { model.showingProviders = true }
                            .buttonStyle(HubButtonStyle(prominent: true))
                    }
                    ForEach(ProviderID.allCases.filter(model.isConnected), id: \.self) { id in
                        CLIRow(
                            id: id, result: model.clis[id], usage: model.usage[id], readAt: model.usageReadAt,
                            now: context.date)
                    }
                }
            }
        }
        .padding(12)
    }
}

private struct CLIRow: View {
    let id: ProviderID
    let result: DetectResult?
    let usage: Result<Usage, UsageReader.Unavailable>?
    let readAt: Date?
    let now: Date
    @State private var showingDetails = false
    @AppStorage("mostrarRestante") private var showRemaining = false

    private var known: Usage? { try? usage?.get() }

    var body: some View {
        Button { showingDetails = true } label: {
            VStack(spacing: 3) {
                HStack(spacing: 7) {
                    Circle().fill(Theme.color(of: id)).frame(width: 7, height: 7)
                    Text(id.executableName).font(.custom("Menlo", size: 11.5))
                    if needsAttention {
                        Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 9)).foregroundStyle(Theme.warning)
                    }
                    Spacer()
                    Text(summary)
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(known?.blockedUntil == nil ? Theme.muted : Theme.warning)
                }
                if let used = known?.fiveHour?.usedPercent {
                    bar(used)
                }
                if let week = known?.weekAlert, known?.blockedUntil == nil {
                    Text("semana em \(week.usedPercent)%")
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.warning)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(result == nil)
        .popover(isPresented: $showingDetails, arrowEdge: .trailing) { details }
    }

    private func bar(_ used: Int) -> some View {
        GeometryReader { area in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.elevated)
                Capsule()
                    .fill(used >= 90 ? Theme.danger : used >= 70 ? Theme.warning : Theme.color(of: id))
                    .frame(width: area.size.width * CGFloat(min(used, 100)) / 100)
            }
        }
        .frame(height: 3)
    }

    private var needsAttention: Bool {
        switch result {
        case .installed(let installation): installation.isOutdated || installation.loginWarning != nil
        case .missing, .failed: true
        case nil: false
        }
    }

    private var summary: String {
        switch result {
        case .missing: return "ausente"
        case .failed: return "erro"
        case nil: return "…"
        case .installed:
            if let until = known?.blockedUntil {
                // Passada a hora, a próxima consulta traz o número novo.
                return until > now ? "renova em \(Usage.remaining(until: until, from: now))" : "renovando…"
            }
            if let window = known?.fiveHour {
                return showRemaining ? "\(max(100 - window.usedPercent, 0))% resta" : "\(window.usedPercent)% usado"
            }
            return usage == nil ? "…" : "sem dado"
        }
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(id.displayName).font(.headline)
            if let known {
                ForEach(known.windows, id: \.label) { window in
                    HStack {
                        Text(window.label)
                        Spacer()
                        Text("\(window.usedPercent)% usado").monospacedDigit()
                    }
                    if let reset = window.resetsAt {
                        Text("Renova em \(Usage.remaining(until: reset, from: now)), \(reset.formatted(date: .abbreviated, time: .shortened))")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                }
                if let readAt {
                    Text("Lido às \(readAt.formatted(date: .omitted, time: .shortened))").font(.caption).foregroundStyle(.secondary)
                }
            } else if case .failure(let problem) = usage {
                Text(problem.message).foregroundStyle(Theme.warning)
            }
            Divider()
            switch result {
            case .installed(let installation):
                Text(installation.executable.path(percentEncoded: false)).font(.system(.callout, design: .monospaced))
                if installation.matchesPin {
                    Text("Versão \(installation.version), a testada.")
                } else if installation.isOutdated {
                    Text("Instalada \(installation.version), mais antiga que a testada (\(installation.pinnedVersion)). Vale atualizar.")
                        .foregroundStyle(Theme.warning)
                } else {
                    Text("Versão \(installation.version). A testada é a \(installation.pinnedVersion).")
                }
                if let warning = installation.loginWarning {
                    Text(warning).foregroundStyle(Theme.warning)
                }
            case .missing(let hint):
                install(hint, message: "Não encontrada. Para instalar, rode no Terminal:")
            case .failed(let message, let hint):
                install(hint, message: "\(message) Se precisar reinstalar:")
            case nil:
                EmptyView()
            }
        }
        .textSelection(.enabled)
        .padding()
        .frame(width: 360, alignment: .leading)
    }

    @ViewBuilder
    private func install(_ hint: InstallHint, message: String) -> some View {
        Text(message)
        Text(hint.command).font(.system(.callout, design: .monospaced))
        Button("Copiar comando") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(hint.command, forType: .string)
        }
        Text(hint.note).foregroundStyle(.secondary)
        Link("Documentação", destination: hint.docsURL)
    }
}
