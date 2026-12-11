import AppKit
import StarHubCore
import SwiftUI

/// "Primeiros passos": o que falta neste Mac e como resolver.
struct SetupSheet: View {
    let model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var email = ""
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                AppLogo(size: 40)
                Text("Primeiros passos").font(.system(size: 20, weight: .semibold))
            }
            Text("Cada pessoa entra com as próprias contas. Rode os comandos no app Terminal e depois clique em Verificar de novo. Uma IA já basta para começar.")
                .foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
            ScrollView {
                VStack(spacing: 8) {
                    if model.setupChecks.isEmpty { ProgressView() }
                    ForEach(model.setupChecks) { row($0) }
                }
            }
            if let error { Text(error).foregroundStyle(Theme.warning) }
            HStack {
                Button("Verificar de novo") { Task { await model.detectCLIs() } }.buttonStyle(HubButtonStyle())
                Spacer()
                Button("Fechar") { dismiss() }.keyboardShortcut(.cancelAction).buttonStyle(HubButtonStyle(prominent: true))
            }
        }
        .padding(20)
        .frame(width: 600, height: 620)
        .background(Theme.surface)
    }

    private func row(_ check: SetupCheck) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: icon(check.state)).foregroundStyle(color(check.state))
                Text(check.title).font(.system(size: 12.5, weight: .semibold))
                Spacer()
            }
            Text(MarkdownView.styled(check.detail)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
            if check.id == .gitIdentity, check.state == .missing { identityForm }
            if let command = check.command {
                HStack {
                    Text(command).font(Theme.mono).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button("Copiar") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(command, forType: .string)
                    }
                    .buttonStyle(HubButtonStyle())
                }
                .padding(8)
                .background(Theme.background, in: .rect(cornerRadius: 7))
            }
            if let link = check.link { Link("Saber mais", destination: link).font(Theme.small) }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.chrome, in: .rect(cornerRadius: 9))
    }

    private var identityForm: some View {
        HStack {
            TextField("Nome", text: $name)
            TextField("E-mail", text: $email)
            Button("Salvar") {
                Task {
                    do {
                        try await model.setGitIdentity(name: name, email: email)
                        error = nil
                    } catch {
                        self.error = (error as? GitError)?.message ?? error.localizedDescription
                    }
                }
            }
            .buttonStyle(HubButtonStyle())
            .disabled(name.isEmpty || email.isEmpty)
        }
        .textFieldStyle(.roundedBorder)
    }

    private func icon(_ state: SetupCheck.State) -> String {
        switch state {
        case .ready: "checkmark.circle.fill"
        case .missing: "xmark.circle.fill"
        case .attention: "exclamationmark.circle.fill"
        }
    }

    private func color(_ state: SetupCheck.State) -> Color {
        switch state {
        case .ready: Theme.success
        case .missing: Theme.danger
        case .attention: Theme.warning
        }
    }
}
