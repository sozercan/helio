import MarkdownUI
import SwiftUI

private let placeholders: [String] = [
  "Say what again, SAY WHAT AGAIN! I dare you, I double dare you...",
  "Look, I get your point, but if we put a ruler in the horizon...",
  "Yesterday I found a horse in my room, then...",
  "This is the best placeholder you'll find...",
  "When you get to Hell, John, tell them Daisy sent you.",
  "I have a dream that one day this nation will rise up...",
  "It's gonna change the world for good. After years we finally found...",
  "The cosmos is within us. We are made of star-stuff. We are...",
  "I like the way you die, boy...",
  "— Don’t you hate that?\n— What?\n— Uncomfortable silences...",
  "All we have to decide is what to do with the time that is given us...",
  "FLY, YOU FOOLS! ...yes, it's fly, not run...",
  "Houston, we have a problem!...",
  "I would have gone with you to the end, into the very fires of mordor...",
]

struct MDEditor: View {
  @Binding var text: String
  var quote: Binding<String?>?
  @State var placeholder: String = placeholders.randomElement()!
  @State private var selection: TextSelection?
  @State private var previewing = false
  @Environment(\.contentTypeSize) private var dynamicTypeSize

  private static let toolbarFormats: [MarkdownFormat] = [.bold, .italic, .strikethrough, .link, .quote, .spoiler, .code, .bulletList, .numberedList, .heading, .superscript, .codeBlock]

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(spacing: 8) {
        Picker("Mode", selection: $previewing) {
          Text("Write").tag(false)
          Text("Preview").tag(true)
        }
        .pickerStyle(.segmented)
        .fixedSize()
        Spacer(minLength: 0)
      }

      if previewing {
        Group {
          if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            Text("Nothing to preview")
              .foregroundStyle(.secondary)
          } else {
            Markdown(MarkdownUtil.formatForMarkdown(text, showSpoiler: true))
              .markdownTheme(.helioMarkdown(fontSize: ContentTextScale.size(16, dynamicTypeSize: dynamicTypeSize), textSelection: true))
              .environment(\.openURL, OpenURLAction { _ in .discarded })
          }
        }
        .frame(maxWidth: .infinity, minHeight: 120, alignment: .topLeading)
        .padding(.top, 4)
      } else {
        ScrollView(.horizontal) {
          HStack(spacing: 4) {
            ForEach(Self.toolbarFormats) { format in
              Button {
                apply(format)
              } label: {
                Image(systemName: format.systemImage)
                  .frame(width: 34, height: 30)
              }
              .buttonStyle(.borderless)
              .accessibilityLabel(format.label)
              .help(format.label)
            }
          }
        }
        .scrollIndicators(.hidden)

        ZStack(alignment: .topLeading) {
          if text.isEmpty {
            Text(placeholder)
              .opacity(0.35)
              .padding(.top, 8)
              .padding(.leading, 5)
              .allowsHitTesting(false)
              .accessibilityHidden(true)
          }
          TextEditor(text: $text, selection: $selection)
            .scrollContentBackground(.hidden)
            .background(.clear)
            .frame(minHeight: 120)
            .accessibilityLabel("Text")
        }
        .animation(nil, value: text.isEmpty)
      }
    }
    .onChange(of: quote?.wrappedValue) { _, requested in
      guard let requested else { return }
      let result = Self.insertingQuote(requested, into: text, selection: selectedOffsets())
      text = result.text
      selection = TextSelection(insertionPoint: text.index(text.startIndex, offsetBy: result.cursor))
      previewing = false
      quote?.wrappedValue = nil
    }
  }

  static func insertingQuote(_ source: String, into text: String, selection: Range<Int>) -> (text: String, cursor: Int) {
    let prefix = String(text.prefix(selection.lowerBound))
    let suffix = text.dropFirst(selection.upperBound)
    let lines = source.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map { line in
      var quoted = "> "
      var leading = true
      var number = false
      for character in line {
        if let ascii = character.asciiValue, "&<>".contains(character) || (leading && character.isWhitespace) {
          quoted += "&#\(ascii);"
        } else {
          if "\\`*_[]~|^".contains(character) || (leading && "#-+=".contains(character)) || (number && ".)".contains(character)) {
            quoted.append("\\")
          }
          quoted.append(character)
        }
        number = (leading || number) && character.isNumber
        leading = leading && character.isWhitespace
      }
      return quoted
    }.joined(separator: "\n")
    let beforeCursor = prefix + (prefix.isEmpty || prefix.hasSuffix("\n") ? "" : "\n") + lines + "\n\n"
    return (beforeCursor + suffix, beforeCursor.count)
  }

  private func selectedOffsets() -> Range<Int> {
    let end = text.count
    guard let selection, case let .selection(range) = selection.indices else { return end ..< end }
    let lower = text.distance(from: text.startIndex, to: range.lowerBound)
    let upper = text.distance(from: text.startIndex, to: range.upperBound)
    return lower ..< upper
  }

  private func apply(_ format: MarkdownFormat) {
    let result = format.apply(to: text, selection: selectedOffsets())
    text = result.text
    let lower = text.index(text.startIndex, offsetBy: result.selection.lowerBound)
    let upper = text.index(text.startIndex, offsetBy: result.selection.upperBound)
    selection = TextSelection(range: lower ..< upper)
  }
}
