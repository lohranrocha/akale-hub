import StarHubCore
import SwiftUI

/// A página "novo repositório" do GitHub, feita pelo `gh`.
struct NewRepositorySheet: View {
    let model: AppModel
    let project: ProjectSummary
    /// Chamado depois de criar.
    var created: () -> Void = {}
    @Environment(\.dismiss) private var dismiss
    @State private var catalog: GitHubCatalog?
    @State private var options = RepositoryOptions()
    @State private var confirmedPublic = false
    @State private var error: String?
    @State private var creating = false

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section("Novo repositório no GitHub") {
                    Picker("Dono", selection: $options.owner) {
                        ForEach(catalog?.owners ?? [], id: \.self) { Text($0).tag($0) }
                    }
                    TextField("Nome", text: $options.name)
                    TextField("Descrição (opcional)", text: $options.description)
                    TextField("Site (opcional)", text: $options.homepage)
                }
                Section("Visibilidade") {
                    Picker("Quem vê", selection: $options.isPublic) {
                        Text("Privado").tag(false)
                        Text("Público").tag(true)
                    }
                    .pickerStyle(.segmented)
                    if options.isPublic {
                        Toggle(
                            "Entendo que qualquer pessoa verá os arquivos, o hub/ (contexto e decisões) e o histórico.",
                            isOn: $confirmedPublic)
                            .foregroundStyle(Theme.warning)
                    }
                }
                Section("Arquivos iniciais") {
                    Toggle("README", isOn: $options.addReadme)
                    Picker(".gitignore", selection: $options.gitignore) {
                        Text("Só o do Akale Hub").tag(String?.none)
                        ForEach(catalog?.gitignores ?? [], id: \.self) { Text($0).tag(String?.some($0)) }
                    }
                    Picker("Licença", selection: $options.license) {
                        Text("Nenhuma").tag(String?.none)
                        ForEach(catalog?.licenses ?? []) { Text($0.name).tag(String?.some($0.key)) }
                    }
                }
                Section("Recursos") {
                    Toggle("Issues", isOn: $options.issues)
                    Toggle("Wiki", isOn: $options.wiki)
                }
                if let error {
                    Text(error).foregroundStyle(Theme.warning).textSelection(.enabled)
                }
            }
            .formStyle(.grouped)

            HStack {
                if catalog == nil && error == nil || creating { ProgressView().controlSize(.small) }
                Spacer()
                Button("Cancelar", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .disabled(creating)
                Button("Criar repositório", action: create)
                    .keyboardShortcut(.defaultAction)
                    .disabled(catalog == nil || creating || options.name.isEmpty || (options.isPublic && !confirmedPublic))
            }
            .padding()
        }
        .frame(width: 540, height: 640)
        .interactiveDismissDisabled(creating)
        .task { await load() }
    }

    private func load() async {
        options.name = project.slug
        do {
            let loaded = try await model.github.catalog()
            options.owner = loaded.owners.first ?? ""
            catalog = loaded
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func create() {
        creating = true
        error = nil
        Task {
            do {
                try await model.createRepository(options, for: project)
                created()
                dismiss()
            } catch {
                self.error = (error as? GitError)?.message ?? error.localizedDescription
            }
            creating = false
        }
    }
}
