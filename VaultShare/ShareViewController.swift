import UIKit
import Observation
import SwiftUI
import UniformTypeIdentifiers

/// Share › "UnboxR Vault": puts the shared files into the Vault.
///
/// Extensions can't reach the Vault directly, so files are copied into a private App Group
/// folder (`VaultInbox`) and moved into the Vault the next time it opens in UnboxR.
/// iOS only hands share extensions copies, so the originals stay where they were.
final class ShareViewController: UIViewController {
    private let model = VaultShareModel()

    override func viewDidLoad() {
        super.viewDidLoad()
        model.finish = { [weak self] in
            self?.extensionContext?.completeRequest(returningItems: nil)
        }

        let host = UIHostingController(rootView: VaultShareView(model: model))
        addChild(host)
        host.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])
        host.didMove(toParent: self)

        let providers = (extensionContext?.inputItems as? [NSExtensionItem] ?? []).flatMap { $0.attachments ?? [] }
        Task { await model.run(providers) }
    }
}

@MainActor
@Observable
final class VaultShareModel {
    enum Phase {
        case adding(done: Int, total: Int)
        case added(Int)
        case needsPro
        case failed(String)
    }

    var phase: Phase = .adding(done: 0, total: 0)
    @ObservationIgnored var finish: () -> Void = {}

    func run(_ providers: [NSItemProvider]) async {
        guard SharedProStatus.isPro else {
            phase = .needsPro
            return
        }
        guard !providers.isEmpty else {
            phase = .failed(String(localized: "There was nothing to add."))
            return
        }
        let batch: URL
        do {
            batch = try VaultInbox.newBatch()
        } catch {
            phase = .failed(String(localized: "The Vault isn't available. Open UnboxR once, then try again."))
            return
        }

        var added = 0
        phase = .adding(done: 0, total: providers.count)
        for provider in providers {
            if await Self.copy(provider, into: batch) { added += 1 }
            phase = .adding(done: added, total: providers.count)
        }
        VaultInbox.finish(batch)

        if added == 0 {
            try? FileManager.default.removeItem(at: batch)
            phase = .failed(String(localized: "These items couldn't be added to the Vault."))
        } else {
            phase = .added(added)
        }
    }

    /// Copies one shared item (file, photo or video) into the batch folder.
    private static func copy(_ provider: NSItemProvider, into batch: URL) async -> Bool {
        // Prefer the most specific type the item offers that is real file data.
        let type = provider.registeredTypeIdentifiers
            .compactMap { UTType($0) }
            .first { $0.conforms(to: .data) || $0.conforms(to: .directory) }
            ?? .item
        let suggested = provider.suggestedName

        return await withCheckedContinuation { continuation in
            _ = provider.loadFileRepresentation(forTypeIdentifier: type.identifier) { url, _ in
                guard let url else {
                    continuation.resume(returning: false)
                    return
                }
                // The temporary file is deleted when this closure returns, so copy it now.
                var name = url.lastPathComponent
                if let suggested, !suggested.isEmpty {
                    let ext = url.pathExtension
                    name = (suggested as NSString).pathExtension.isEmpty && !ext.isEmpty
                        ? "\(suggested).\(ext)" : suggested
                }
                let target = VaultInbox.uniqueName(name, in: batch)
                let ok = (try? FileManager.default.copyItem(at: url, to: target)) != nil
                continuation.resume(returning: ok)
            }
        }
    }
}

struct VaultShareView: View {
    let model: VaultShareModel

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                switch model.phase {
                case .adding(let done, let total):
                    ProgressView(value: total == 0 ? 0 : Double(done), total: Double(max(total, 1)))
                        .padding(.horizontal, 40)
                    Text("Adding to your Vault…")
                        .font(.headline)
                    if total > 0 {
                        Text("\(done) of \(total)")
                            .foregroundStyle(.secondary)
                    }
                case .added(let count):
                    Image(systemName: "lock.shield.fill")
                        .font(.system(size: 48))
                        .foregroundStyle(.tint)
                    Text("Added \(count) items to your Vault")
                        .font(.headline)
                    Text("Open the Vault in UnboxR to see them. The originals are still where they were, so delete them there if you want them only in the Vault.")
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.secondary)
                case .needsPro:
                    Image(systemName: "star.circle.fill")
                        .font(.system(size: 48))
                        .foregroundStyle(.yellow, Color.accentColor)
                    Text("The Vault is part of UnboxR Pro")
                        .font(.headline)
                    Text("Open UnboxR › About › UnboxR Pro to start your free 7-day trial or unlock Pro.")
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.secondary)
                case .failed(let message):
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 48))
                        .foregroundStyle(.orange)
                    Text(message)
                        .multilineTextAlignment(.center)
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .navigationTitle("UnboxR Vault")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { model.finish() }
                        .disabled(isAdding)
                }
            }
        }
    }

    private var isAdding: Bool {
        if case .adding = model.phase { return true }
        return false
    }
}
