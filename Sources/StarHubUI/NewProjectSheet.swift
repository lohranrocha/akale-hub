import StarHubCore
import SwiftUI

struct NewProjectSheet: View {
    let model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    /// `nil` enquanto o nome da pasta acompanha o nome do projeto.
    @State private var customSlug: String?
    @State private var remote = ""
    @State private var error: String?
    @State private var creating = false

    private var slug: String { customSlug ?? Projects.slug(from: name) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Form {
                TextField("Nome", text: $name)
                TextField("Pasta", text: Binding(get: { slug }, set: { customSlug = $0 }))
                    .font(.system(.body, design: .monospaced))
                TextField("GitHub (opcional)", text: $remote, prompt: Text("git@github.com:voce/projeto.git"))
                Text("Cria hub/contexto.md, hub/backlog.md, hub/decisoes.md, CLAUDE.md, AGENTS.md e o repositório git.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                if let error {
                    Text(error).foregroundStyle(Theme.warning)
                }
            }
            .formStyle(.grouped)

            HStack {
                Spacer()
                Button("Cancelar", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Criar projeto", action: create)
                    .keyboardShortcut(.defaultAction)
                    .disabled(creating || name.trimmingCharacters(in: .whitespaces).isEmpty || slug.isEmpty)
            }
            .padding()
        }
        .frame(width: 480)
        .interactiveDismissDisabled(creating)
    }

    private func create() {
        creating = true
        error = nil
        Task {
            do {
                try await model.createProject(name: name, slug: slug, remote: remote)
                dismiss()
            } catch {
                self.error = (error as? GitError)?.message ?? error.localizedDescription
            }
            creating = false
        }
    }
}
