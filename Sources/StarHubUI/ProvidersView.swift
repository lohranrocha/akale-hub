import AppKit
import StarHubCore
import SwiftUI

/// Cada pessoa conecta as IAs que quer usar, com a própria conta.
struct ProvidersView: View {
    let model: AppModel
    @AppStorage("mostrarRestante") private var showRemaining = false
    @AppStorage("esconderEmail") private var maskEmail = true

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Provedores").font(.system(size: 22, weight: .semibold)).tracking(-0.4)
                Text("Conecte as IAs que você quer usar. Cada uma entra com a sua própria conta; o Akale Hub não guarda senha nem token, e não consulta nem abre o que você não conectou.")
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                ForEach(ProviderID.allCases, id: \.self) { ProviderCard(model: model, id: $0) }
                VStack(spacing: 10) {
                    Toggle("Mostrar o que resta do limite, em vez do que foi usado", isOn: $showRemaining)
                    Toggle("Esconder o e-mail das contas até clicar", isOn: $maskEmail)
                }
                .toggleStyle(SwitchRow())
                .padding(14)
                .background(Theme.surface, in: .rect(cornerRadius: 10))
            }
            .frame(maxWidth: 720, alignment: .leading)
            .padding(28)
            .frame(maxWidth: .infinity)
        }
    }
}

private struct SwitchRow: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack {
            configuration.label
            Spacer()
            Toggle("", isOn: configuration.$isOn).toggleStyle(.switch).labelsHidden().controlSize(.small)
        }
    }
}

private struct ProviderCard: View {
    let model: AppModel
    let id: ProviderID
    @AppStorage("mostrarRestante") private var showRemaining = false
    @AppStorage("esconderEmail") private var maskEmail = true
    @State private var revealed = false

    private var connected: Bool { model.isConnected(id) }
    private var usage: Usage? { try? model.usage[id]?.get() }
    private var installation: Installation? {
        if case .installed(let installation) = model.clis[id] { return installation }
        return nil
    }

    /// Para o `agy`, que não informa o login, a falha na consulta é o sinal.
    private var needsLogin: Bool {
        if installation?.account.loggedIn == false { return true }
        if id == .gemini, connected, case .failure = model.usage[id] { return true }
        return false
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Emblem(kind: .ai(id), size: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Text(id.displayName).font(.system(size: 14, weight: .semibold))
                    HStack(spacing: 5) {
                        Circle().fill(state.color).frame(width: 6, height: 6)
                        Text(state.text).font(Theme.small).foregroundStyle(Theme.muted)
                    }
                }
                Spacer()
                buttons
            }
            if let installation { account(installation) }
            if connected, let usage {
                HStack(spacing: 22) {
                    ForEach(usage.windows, id: \.label) { meter($0) }
                }
            }
            if case .missing(let hint) = model.clis[id] { install(hint) }
            if case .failed(let message, let hint) = model.clis[id] {
                Text(message).foregroundStyle(Theme.warning)
                install(hint)
            }
        }
        .padding(14)
        .background(Theme.surface, in: .rect(cornerRadius: 10))
        .overlay { RoundedRectangle(cornerRadius: 10).stroke(connected ? Theme.accent.opacity(0.35) : Theme.border) }
    }

    private var state: (text: String, color: Color) {
        if model.clis[id] == nil { return ("Verificando…", Theme.subtle) }
        guard installation != nil else { return ("Não instalada", Theme.subtle) }
        if needsLogin { return ("Sem login", Theme.warning) }
        return connected ? ("Conectada", Theme.success) : ("Instalada, não conectada", Theme.subtle)
    }

    @ViewBuilder
    private var buttons: some View {
        if installation != nil {
            if needsLogin {
                Button("Entrar na conta") { model.startLogin(id) }.buttonStyle(HubButtonStyle(prominent: true))
            }
            if connected {
                Button("Desconectar") { model.disconnect(id) }
                    .buttonStyle(HubButtonStyle())
                    .help("O app deixa de usar. A conta continua conectada na própria CLI.")
            } else if !needsLogin {
                Button("Conectar") { Task { await model.connect(id) } }.buttonStyle(HubButtonStyle(prominent: true))
            }
        }
    }

    @ViewBuilder
    private func account(_ installation: Installation) -> some View {
        HStack(spacing: 8) {
            if let email = installation.account.email {
                Button { revealed.toggle() } label: {
                    Text(maskEmail && !revealed ? Account.masked(email) : email)
                }
                .buttonStyle(.plain)
            }
            if let plan = installation.account.plan {
                Text(plan)
                    .font(.system(size: 10.5, weight: .medium))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Theme.elevated, in: .capsule)
            }
            Spacer()
            Text("versão \(installation.version)").font(Theme.mono).foregroundStyle(Theme.subtle)
        }
        if let warning = installation.loginWarning {
            Text(warning).font(Theme.small).foregroundStyle(Theme.warning)
        }
    }

    private func meter(_ window: UsageWindow) -> some View {
        let shown = showRemaining ? max(100 - window.usedPercent, 0) : min(window.usedPercent, 100)
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(window.label).foregroundStyle(Theme.muted)
                Spacer()
                Text("\(shown)% \(showRemaining ? "resta" : "usado")").monospacedDigit()
            }
            .font(Theme.small)
            GeometryReader { area in
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.elevated)
                    Capsule()
                        .fill(window.usedPercent >= 90 ? Theme.danger : Theme.color(of: id))
                        .frame(width: area.size.width * CGFloat(shown) / 100)
                }
            }
            .frame(height: 4)
        }
        .frame(maxWidth: 220)
    }

    private func install(_ hint: InstallHint) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Para instalar, rode no Terminal e depois clique em Verificar de novo, na barra lateral.")
                .font(Theme.small)
                .foregroundStyle(Theme.muted)
            HStack {
                Text(hint.command).font(Theme.mono).textSelection(.enabled)
                Spacer()
                Button("Copiar") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(hint.command, forType: .string)
                }
                .buttonStyle(HubButtonStyle())
            }
            .padding(8)
            .background(Theme.background, in: .rect(cornerRadius: 7))
        }
    }
}

/// O login da própria CLI, num terminal. O Akale Hub não vê a senha.
struct LoginSheet: View {
    let model: AppModel
    let id: ProviderID
    let session: TerminalSession

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Entrar no \(id.displayName)").font(.system(size: 16, weight: .semibold))
            Text("Siga as instruções abaixo; o login costuma abrir no navegador. Quando terminar, clique em Concluir.")
                .foregroundStyle(Theme.muted)
            TerminalContainer(terminal: session.view)
                .frame(height: 320)
                .background(Theme.background)
                .clipShape(.rect(cornerRadius: 8))
            HStack {
                Spacer()
                Button("Concluir") { Task { await model.finishLogin() } }
                    .buttonStyle(HubButtonStyle(prominent: true))
            }
        }
        .padding(18)
        .frame(width: 680)
        .background(Theme.surface)
    }
}
