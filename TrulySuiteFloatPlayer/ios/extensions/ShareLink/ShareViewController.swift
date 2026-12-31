// Surf and Float Browser in the iPhone's Share sheet (the user, 2026-12-29: "accepts
// shares from youtube and any other website"). It shows nothing of its own:
// the link shared opens the app at trulyfloat://share?text=<what was shared>,
// where truly_share_receive (TrulyShareReceive.linkScheme) hears it. No App
// Group: a link fits in the address.
//
// iOS gives a Share Extension no promised way to open its app. It is asked
// through the responder chain, as receive_sharing_intent does for Truly One.
// When iOS refuses, the link is copied and the person is told what to do.
import UIKit
import UniformTypeIdentifiers

final class ShareViewController: UIViewController {
  private static let scheme = "trulyfloat"
  private var started = false

  override func viewDidAppear(_ animated: Bool) {
    super.viewDidAppear(animated)
    guard !started else { return }
    started = true
    Task { @MainActor in
      guard let text = await self.sharedText() else {
        self.say("There is no link in what was shared.")
        return
      }
      self.openApp(with: text)
    }
  }

  /// The link shared, else the words (YouTube shares either).
  @MainActor
  private func sharedText() async -> String? {
    let items = extensionContext?.inputItems.compactMap { $0 as? NSExtensionItem } ?? []
    let providers = items.flatMap { $0.attachments ?? [] }
    for provider in providers
    where provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
      let item = try? await provider.loadItem(forTypeIdentifier: UTType.url.identifier)
      if let url = item as? URL, !url.isFileURL { return url.absoluteString }
    }
    for provider in providers
    where provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
      let item = try? await provider.loadItem(forTypeIdentifier: UTType.plainText.identifier)
      if let words = item as? String, !words.isEmpty { return words }
    }
    return items.compactMap { $0.attributedContentText?.string }.first { !$0.isEmpty }
  }

  @MainActor
  private func openApp(with text: String) {
    var link = URLComponents()
    link.scheme = Self.scheme
    link.host = "share"
    link.queryItems = [URLQueryItem(name: "text", value: text)]
    // URLComponents leaves "+" as it is, which Dart reads as a space.
    link.percentEncodedQuery = link.percentEncodedQuery?
      .replacingOccurrences(of: "+", with: "%2B")
    var responder: UIResponder? = self
    while let now = responder {
      if let application = now as? UIApplication, let url = link.url {
        application.open(url, options: [:]) { opened in
          if opened { self.finish() } else { self.copy(text) }
        }
        return
      }
      responder = now.next
    }
    copy(text)
  }

  @MainActor
  private func copy(_ text: String) {
    UIPasteboard.general.string = text
    say("The link is copied. Open Surf and Float Browser and tap Paste link.")
  }

  @MainActor
  private func say(_ words: String) {
    let alert = UIAlertController(
      title: "Surf and Float Browser", message: words, preferredStyle: .alert)
    alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in self.finish() })
    present(alert, animated: true)
  }

  private func finish() {
    extensionContext?.completeRequest(returningItems: nil)
  }
}
