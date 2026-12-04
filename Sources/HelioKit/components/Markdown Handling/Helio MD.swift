import MarkdownUI
import SwiftUI
import Synchronization

private struct MarkdownThemeKey: Hashable {
  let fontSize: CGFloat
  let lineSpacing: CGFloat
  let textSelection: Bool
  let quoteText: ColorSchemes<ThemeColor>
  let linkText: ColorSchemes<ThemeColor>?
}

private let markdownThemeCache = Mutex<[MarkdownThemeKey: Theme]>([:])

extension Theme {
  static func helioMarkdown(fontSize: CGFloat, lineSpacing: CGFloat = 0.2, textSelection: Bool = false, quoteText: ColorSchemes<ThemeColor> = themeQuoteText, linkText: ColorSchemes<ThemeColor>? = nil) -> Theme {
    let key = MarkdownThemeKey(fontSize: fontSize, lineSpacing: lineSpacing, textSelection: textSelection, quoteText: quoteText, linkText: linkText)
    if let cached = markdownThemeCache.withLock({ $0[key] }) {
      return cached
    }
    let theme = buildHelioMarkdown(fontSize: fontSize, lineSpacing: lineSpacing, textSelection: textSelection, quoteText: quoteText, linkText: linkText)
    markdownThemeCache.withLock { cache in
      if cache.count > 64 {
        cache.removeAll()
      }
      cache[key] = theme
    }
    return theme
  }

  private static func buildHelioMarkdown(fontSize: CGFloat, lineSpacing: CGFloat, textSelection: Bool, quoteText: ColorSchemes<ThemeColor>, linkText: ColorSchemes<ThemeColor>?) -> Theme {
    let quoteTextColor = quoteText.color()
    var theme = Theme()
      .text {
        FontSize(fontSize)
      }
      .paragraph { configuration in
        configuration.label
          .lineSpacing(lineSpacing)
          .fontSize(fontSize)
          .helioTextSelection(textSelection)
      }
      .heading1 { configuration in
        configuration.label
          .markdownTextStyle {
            FontSize(fontSize * 2)
          }
          .helioTextSelection(textSelection)
      }
      .heading2 { configuration in
        configuration.label
          .markdownTextStyle {
            FontSize(fontSize * 1.5)
          }
          .helioTextSelection(textSelection)
      }
      .heading3 { configuration in
        configuration.label
          .markdownTextStyle {
            FontSize(fontSize * 1.25)
          }
          .helioTextSelection(textSelection)
      }
      .listItem { configuration in
        configuration.label
          .markdownMargin(top: .em(0.3))
          .helioTextSelection(textSelection)
      }
      .codeBlock { configuration in
        configuration.label
          .markdownTextStyle {
            FontSize(.em(0.85))
            FontFamilyVariant(.monospaced)
          }
          .padding()
          .background(Color(.secondarySystemBackground))
          .clipShape(RoundedRectangle(cornerRadius: 8))
          .markdownMargin(top: .zero, bottom: .em(0.8))
          .helioTextSelection(textSelection)
      }
      .table { configuration in
        ScrollView(.horizontal) {
          configuration.label
            .fixedSize(horizontal: false, vertical: true)
            .markdownTableBackgroundStyle(
              .alternatingRows(Color(.systemBackground), Color(.secondarySystemBackground)),
            )
            .markdownMargin(top: 0, bottom: 16)
        }
      }
      .tableCell { configuration in
        configuration.label
          .markdownTextStyle {
            if configuration.row == 0 {
              FontWeight(.semibold)
            }
            BackgroundColor(nil)
          }
          .fixedSize(horizontal: false, vertical: true)
          .padding(.vertical, 6)
          .padding(.horizontal, 13)
          .relativeLineSpacing(.em(0.25))
      }
      .blockquote { configuration in
        HStack(spacing: 0) {
          RoundedRectangle(cornerRadius: 6)
            .fill(Color(rgba: 0x4244_4EFF))
            .relativeFrame(width: .em(0.2))
          configuration.label
            .markdownTextStyle { ForegroundColor(quoteTextColor) }
            .relativePadding(.horizontal, length: .em(1))
        }
        .fixedSize(horizontal: false, vertical: true)
      }
      .image { configuration in
        MarkdownImagePadding { configuration.label }
      }
    if let linkText {
      let linkColor = linkText.color()
      theme = theme.link { ForegroundColor(linkColor) }
    }
    return theme
  }
}

private extension View {
  @ViewBuilder
  func helioTextSelection(_ enabled: Bool) -> some View {
    if enabled {
      textSelection(.enabled)
    } else {
      textSelection(.disabled)
    }
  }
}

private struct MarkdownImagePadding<Content: View>: View {
  @Environment(\.windowMetrics) private var windowMetrics
  @ViewBuilder let content: () -> Content

  var body: some View {
    content()
      .relativePadding(.horizontal, length: .em(windowMetrics.isWide ? 4 : 1))
  }
}
