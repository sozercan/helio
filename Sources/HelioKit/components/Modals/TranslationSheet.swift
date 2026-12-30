import Foundation
import NaturalLanguage
import SwiftUI
#if canImport(Translation)
  import Translation
#endif

enum OnDeviceTranslation {
  private final class CachedOffer: NSObject {
    let shouldOffer: Bool
    init(_ shouldOffer: Bool) {
      self.shouldOffer = shouldOffer
    }
  }

  private static let inlineOfferCache: NSCache<NSString, CachedOffer> = {
    let cache = NSCache<NSString, CachedOffer>()
    cache.countLimit = 256
    return cache
  }()

  static func detectLanguageCode(for text: String) -> String? {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return nil }
    let recognizer = NLLanguageRecognizer()
    recognizer.processString(trimmed)
    guard let dominant = recognizer.dominantLanguage, dominant != .undetermined else {
      return nil
    }
    return canonicalLanguageCode(dominant.rawValue)
  }

  static func canonicalLanguageCode(_ raw: String) -> String {
    let normalized = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !normalized.isEmpty else { return "" }
    let components = Locale.Language.Components(identifier: normalized)
    guard let language = components.languageCode?.identifier.lowercased(), !language.isEmpty else {
      return ""
    }
    if let script = components.script?.identifier, !script.isEmpty {
      return "\(language)-\(script)"
    }
    return language
  }

  static func makeLanguage(_ code: String) -> Locale.Language {
    let canonical = canonicalLanguageCode(code)
    let components = Locale.Language.Components(identifier: canonical)
    if let languageCode = components.languageCode {
      return Locale.Language(languageCode: languageCode, script: components.script, region: nil)
    }
    return Locale.Language(identifier: canonical)
  }

  static func targetLanguageCode(preferredLanguages: [String] = Locale.preferredLanguages) -> String {
    for lang in preferredLanguages {
      let code = canonicalLanguageCode(lang)
      if !code.isEmpty {
        return code
      }
    }
    return "en"
  }

  static func postTranslationText(title: String, selftext: RedditMarkdown?) -> String {
    let trimmedBody = selftext?.source.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    if trimmedBody.isEmpty {
      return title
    }
    return "\(title)\n\n\(trimmedBody)"
  }

  static func shouldOfferInlineTranslation(for text: String, preferredLanguages: [String] = Locale.preferredLanguages) -> Bool {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard trimmed.count >= 8 else { return false }
    let target = targetLanguageCode(preferredLanguages: preferredLanguages)
    let key = "\(target)|\(trimmed)" as NSString
    if let cached = inlineOfferCache.object(forKey: key) {
      return cached.shouldOffer
    }
    let result = detectLanguageCode(for: trimmed).map { $0 != target } ?? false
    inlineOfferCache.setObject(CachedOffer(result), forKey: key)
    return result
  }
}

final class InlineTranslationState {
  var source: String?
  var target: String?
  var expanded = false
  var text: String?
  var detected: String?
}

struct InlineTranslationView: View {
  let sourceText: String
  var saved: InlineTranslationState?
  @State private var isExpanded = false
  @State private var translatedText: String?
  @State private var errorMessage: String?
  @State private var isTranslating = false
  @State private var detectedCode: String?
  #if canImport(Translation)
    @State private var configuration: TranslationSession.Configuration?
  #endif

  private var targetCode: String {
    OnDeviceTranslation.targetLanguageCode()
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack(spacing: 8) {
        Button {
          toggleTranslation()
        } label: {
          HStack(spacing: 4) {
            Image(systemName: "translate")
            Text(isExpanded ? "Hide Translation" : "Translate Inline")
          }
          .font(.caption.weight(.medium))
          .foregroundStyle(.secondary)
        }
        .buttonStyle(.plain)

        if isTranslating {
          ProgressView()
            .controlSize(.mini)
        }
      }

      if isExpanded {
        if let translatedText {
          VStack(alignment: .leading, spacing: 4) {
            if let detectedCode {
              let sourceName = Locale.current.localizedString(forLanguageCode: detectedCode) ?? detectedCode
              let targetName = Locale.current.localizedString(forLanguageCode: targetCode) ?? targetCode
              Text("Translated on device (\(sourceName) → \(targetName))")
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
            Text(translatedText)
              .font(.subheadline)
              .textSelection(.enabled)
              .frame(maxWidth: .infinity, alignment: .leading)
          }
          .padding(10)
          .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        } else if let errorMessage {
          Text(errorMessage)
            .font(.caption)
            .foregroundStyle(.secondary)
        }
      }
    }
    .onAppear {
      guard let saved, saved.source == sourceText, saved.target == targetCode else { return }
      translatedText = saved.text
      detectedCode = saved.detected
      isExpanded = saved.expanded && saved.text != nil
    }
    .onChange(of: isExpanded) { saved?.expanded = isExpanded }
    .onChange(of: translatedText) {
      saved?.source = sourceText
      saved?.target = targetCode
      saved?.text = translatedText
      saved?.detected = detectedCode
      saved?.expanded = isExpanded
    }
    #if canImport(Translation)
    .translationTask(configuration) { session in
      await runTranslation(using: session)
    }
    #endif
  }

  private func toggleTranslation() {
    if isExpanded {
      isExpanded = false
      return
    }
    isExpanded = true
    guard translatedText == nil, !isTranslating else { return }
    errorMessage = nil
    let detected = OnDeviceTranslation.detectLanguageCode(for: sourceText)
    detectedCode = detected
    guard let detected else {
      errorMessage = "Could not detect the source language for on-device translation."
      return
    }
    if detected == targetCode {
      translatedText = sourceText
      return
    }
    #if canImport(Translation)
      isTranslating = true
      let targetConfig = TranslationSession.Configuration(
        source: OnDeviceTranslation.makeLanguage(detected),
        target: OnDeviceTranslation.makeLanguage(targetCode),
      )
      if configuration == targetConfig {
        configuration?.invalidate()
      } else {
        configuration = targetConfig
      }
    #else
      errorMessage = "On-device translation is unavailable on this platform."
    #endif
  }

  #if canImport(Translation)
    private func runTranslation(using session: TranslationSession) async {
      defer { isTranslating = false }
      do {
        try await session.prepareTranslation()
        let response = try await session.translate(sourceText)
        translatedText = response.targetText
      } catch {
        errorMessage = error.localizedDescription
      }
    }
  #endif
}

struct TranslationSheet: View {
  let sourceText: String
  @Environment(\.dismiss) private var dismiss
  @State private var translatedText: String?
  @State private var errorMessage: String?
  @State private var isTranslating = false
  @State private var detectedCode: String?
  #if canImport(Translation)
    @State private var configuration: TranslationSession.Configuration?
  #endif

  private var targetCode: String {
    OnDeviceTranslation.targetLanguageCode()
  }

  var body: some View {
    DuoPair { split in
      if split != nil {
        NavigationStack {
          ScrollView { original.padding() }
            .navigationTitle("Original")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
              ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
              ToolbarItem(placement: .primaryAction) {
                Button("Copy Original", systemImage: "doc.on.doc") { UIPasteboard.general.string = sourceText }
              }
            }
        }
      } else {
        translation(paired: false)
      }
    } second: { _ in
      translation(paired: true)
    }
    .task(id: sourceText) { prepareTranslation() }
    #if canImport(Translation)
      .translationTask(configuration) { session in
        await runTranslation(using: session)
      }
    #endif
  }

  private var original: some View {
    Text(sourceText)
      .textSelection(.enabled)
      .frame(maxWidth: .infinity, alignment: .leading)
  }

  private func translation(paired: Bool) -> some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 16) {
          if let detectedCode {
            let sourceName = Locale.current.localizedString(forLanguageCode: detectedCode) ?? detectedCode
            let targetName = Locale.current.localizedString(forLanguageCode: targetCode) ?? targetCode
            Text("\(sourceName) → \(targetName)")
              .font(.caption)
              .foregroundStyle(.secondary)
          }

          if isTranslating {
            HStack(spacing: 8) {
              ProgressView()
              Text("Translating on device…")
                .foregroundStyle(.secondary)
            }
          } else if let translatedText {
            Text(translatedText)
              .textSelection(.enabled)
              .frame(maxWidth: .infinity, alignment: .leading)
          } else if let errorMessage {
            Text(errorMessage)
              .foregroundStyle(.secondary)
          }

          if !paired {
            Divider()
            VStack(alignment: .leading, spacing: 6) {
              Text("Original").font(.caption).foregroundStyle(.secondary)
              original.foregroundStyle(.secondary)
            }
          }
        }
        .padding()
      }
      .navigationTitle("Translate")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        if !paired {
          ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
        }
        if let translatedText {
          ToolbarItem(placement: .primaryAction) {
            Button("Copy", systemImage: "doc.on.doc") {
              UIPasteboard.general.string = translatedText
            }
          }
        }
      }
    }
  }

  private func prepareTranslation() {
    translatedText = nil
    errorMessage = nil
    let detected = OnDeviceTranslation.detectLanguageCode(for: sourceText)
    detectedCode = detected

    guard let detected else {
      errorMessage = "Could not detect the source language for on-device translation."
      return
    }
    if detected == targetCode {
      translatedText = sourceText
      return
    }

    #if canImport(Translation)
      isTranslating = true
      let targetConfig = TranslationSession.Configuration(
        source: OnDeviceTranslation.makeLanguage(detected),
        target: OnDeviceTranslation.makeLanguage(targetCode),
      )
      if configuration == targetConfig {
        configuration?.invalidate()
      } else {
        configuration = targetConfig
      }
    #else
      errorMessage = "On-device translation is unavailable on this platform."
    #endif
  }

  #if canImport(Translation)
    private func runTranslation(using session: TranslationSession) async {
      defer { isTranslating = false }
      do {
        try await session.prepareTranslation()
        let response = try await session.translate(sourceText)
        translatedText = response.targetText
      } catch {
        errorMessage = error.localizedDescription
      }
    }
  #endif
}
