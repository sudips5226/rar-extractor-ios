import UIKit
import SwiftUI
import UniformTypeIdentifiers

/// Entry point of the "Extract" Share-sheet action (see Info.plist).
final class ActionViewController: UIViewController, UIDocumentPickerDelegate {
    private var model: ExtractActionModel?
    private var folderCompletion: ((URL?) -> Void)?

    override func viewDidLoad() {
        super.viewDidLoad()

        let model = ExtractActionModel(context: extensionContext)
        model.pickFolder = { [weak self] completion in
            self?.presentFolderPicker(completion)
        }
        self.model = model

        let host = UIHostingController(rootView: ExtractActionView(model: model))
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

        Task { await model.load() }
    }

    private func presentFolderPicker(_ completion: @escaping (URL?) -> Void) {
        folderCompletion = completion
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.folder])
        picker.delegate = self
        present(picker, animated: true)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        folderCompletion?(urls.first)
        folderCompletion = nil
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        folderCompletion?(nil)
        folderCompletion = nil
    }
}
