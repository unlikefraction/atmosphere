import SwiftUI

/// Stays inside the overlay so the model list shares the panel's capture policy.
struct ModelPickerSheet: View {
    @ObservedObject var viewModel: ChatViewModel
    let phase: SkyPhase
    let finish: (AssistantModel?, Bool) -> Void
    @State private var selection: AssistantModel

    init(viewModel: ChatViewModel, phase: SkyPhase, finish: @escaping (AssistantModel?, Bool) -> Void) {
        self.viewModel = viewModel
        self.phase = phase
        self.finish = finish
        _selection = State(initialValue: viewModel.activeModel)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 9) {
                AtmosphereMark(size: 17, phase: phase)
                Text("Choose a model").font(Atmo.Font.display(size: 17))
                Spacer()
                Text("High reasoning effort")
                    .font(Atmo.Font.footnote)
                    .foregroundStyle(Atmo.Palette.secondary)
                Button { finish(nil, false) } label: {
                    Image(systemName: "xmark").font(.system(size: 10, weight: .semibold))
                }
                .buttonStyle(AtmoIconButtonStyle(side: 22))
                .accessibilityLabel("Close model picker")
                .help("Close  Esc")
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)

            Divider()
            HStack(alignment: .top, spacing: 14) {
                ModelColumn(provider: .openAI, viewModel: viewModel, selection: $selection)
                Divider()
                ModelColumn(provider: .anthropic, viewModel: viewModel, selection: $selection)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)

            Divider()
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Changing models starts a new chat.")
                    Text("Set as Default saves this choice for \(selection.provider.name) and opens it at launch.")
                        .foregroundStyle(Atmo.Palette.secondary)
                }
                .font(Atmo.Font.footnote)
                Spacer(minLength: 4)
                Button("Use Model") { finish(selection, false) }
                    .disabled(selection == viewModel.activeModel)
                Button("Set as Default") { finish(selection, true) }
                    .buttonStyle(.borderedProminent)
                    .disabled(selection == viewModel.startupModel && selection == viewModel.activeModel)
            }
            .disabled(!viewModel.canSwitchModel)
            .padding(.horizontal, 18)
            .padding(.vertical, 13)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: Atmo.Radius.panel, style: .continuous))
    }
}

private struct ModelColumn: View {
    let provider: AssistantProvider
    @ObservedObject var viewModel: ChatViewModel
    @Binding var selection: AssistantModel
    @State private var models: [AssistantModel] = []
    @State private var isLoading = true
    @State private var error: String?
    @State private var hovered: AssistantModel?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 7) {
                Text(provider.name).font(.system(size: 13, weight: .semibold))
                Text(provider == .openAI ? "ChatGPT" : "Claude Code")
                    .font(Atmo.Font.footnote)
                    .foregroundStyle(Atmo.Palette.secondary)
                Spacer()
                if isLoading { ProgressView().controlSize(.small) }
            }
            .padding(.horizontal, 9)
            .frame(height: 20)

            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    row(provider.defaultModel)
                    ForEach(models, id: \.self) { model in row(model) }
                    if let error {
                        Text(error)
                            .font(Atmo.Font.footnote)
                            .foregroundStyle(Atmo.Palette.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(9)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .task {
            do {
                models = try await viewModel.availableModels(for: provider)
                if models.isEmpty { error = "No versions with High effort are available." }
            } catch CodexAppServerError.executableNotFound {
                error = "Install ChatGPT or Codex to see available models."
            } catch ClaudeCodeError.executableNotFound {
                error = "Install Claude Code to see available models."
            } catch {
                self.error = error.localizedDescription
            }
            isLoading = false
        }
    }

    private func row(_ model: AssistantModel) -> some View {
        let selected = selection == model
        let preferred = viewModel.defaultModel(for: provider) == model
        return Button {
            selection = model
        } label: {
            HStack(spacing: 7) {
                Image(systemName: "checkmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(Atmo.Palette.accent)
                    .opacity(selected ? 1 : 0)
                Text(model.title)
                    .font(.system(size: 12, weight: selected ? .semibold : .regular))
                    .lineLimit(1)
                Spacer(minLength: 2)
                if preferred {
                    Text(viewModel.startupModel == model ? "Default · On launch" : "Default")
                        .font(Atmo.Font.micro)
                        .foregroundStyle(Atmo.Palette.secondary)
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 27)
            .background {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(selected ? Atmo.Palette.accent.opacity(0.16) : Color.primary.opacity(hovered == model ? 0.06 : 0))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { inside in hovered = inside ? model : nil }
        .accessibilityAddTraits(selected ? .isSelected : [])
        .help(model == provider.defaultModel ? "Automatically follow the latest available version" : model.id)
    }
}
