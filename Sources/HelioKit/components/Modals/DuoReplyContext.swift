import MarkdownUI
import SwiftUI

extension RedditMarkdown {
  var quotationText: String {
    content(showSpoiler: false).renderPlainText().trimmingCharacters(in: .whitespacesAndNewlines)
  }
}

struct DuoReplyContext: View {
  let target: ReplyModalInstance.Target
  let text: String
  @Binding var quote: String?
  @State private var preview = false

  var body: some View {
    VStack(spacing: 0) {
      Picker("Show", selection: $preview) {
        Text("Conversation").tag(false)
        Text("Live Preview").tag(true)
      }
      .pickerStyle(.segmented)
      .padding()
      ScrollView {
        if preview {
          DraftPreview(text: text).padding(.horizontal)
        } else {
          ReplyConversation(target: target, quote: $quote)
        }
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(.background)
  }
}

private struct ReplyConversation: View {
  let target: ReplyModalInstance.Target
  @Binding var quote: String?

  var body: some View {
    LazyVStack(alignment: .leading, spacing: 12) {
      switch target {
      case let .post(post):
        if let data = post.data {
          Text(data.title).font(.headline)
          if let body = data.selftext, !body.isEmpty, !data.sensitivity.contains(.nsfw), !data.sensitivity.contains(.spoiler) {
            Quotation(text: body.quotationText, quote: $quote)
          }
          if let thread = post.helioData?.openThreads.allObjects.first {
            ForEach(thread.roots.compactMap(\.comment).filter { !$0.isCollapsed }) { comment in
              row(comment)
            }
          }
        }
      case let .comment(comment), let .commentEdit(comment):
        row(comment)
        if let thread = comment.helioData?.thread {
          ForEach(thread.path(to: comment.id).dropLast().reversed().filter { !$0.isCollapsed }) { parent in
            row(parent)
          }
        }
      }
    }
    .padding(.horizontal)
  }

  @ViewBuilder private func row(_ comment: Comment) -> some View {
    if let data = comment.data {
      Divider()
      Text("u/\(data.author)").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
      Quotation(text: data.body.quotationText, quote: $quote)
    }
  }
}

private struct DraftImagePlaceholder: ImageProvider, InlineImageProvider {
  func makeImage(url: URL?) -> some View {
    Label(url?.host() ?? String(localized: "Image"), systemImage: "photo")
  }

  func image(with url: URL, label: String) async throws -> Image {
    Image(systemName: "photo")
  }
}

struct DraftPreview: View {
  let text: String
  @Environment(\.contentTypeSize) private var dynamicTypeSize

  var body: some View {
    if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      Text("Nothing to preview").foregroundStyle(.secondary)
    } else {
      Markdown(MarkdownUtil.formatForMarkdown(text, showSpoiler: true))
        .markdownImageProvider(DraftImagePlaceholder())
        .markdownInlineImageProvider(DraftImagePlaceholder())
        .markdownTheme(.helioMarkdown(fontSize: ContentTextScale.size(16, dynamicTypeSize: dynamicTypeSize), textSelection: true))
        .environment(\.openURL, OpenURLAction { _ in .discarded })
        .frame(maxWidth: .infinity, alignment: .leading)
    }
  }
}

struct Quotation: View {
  let text: String
  @Binding var quote: String?
  @State private var selection = ""

  var body: some View {
    SelectablePassage(text: text, selection: $selection)
    Button(selection.isEmpty ? "Quote" : "Quote Selection", systemImage: "text.quote") {
      quote = selection.isEmpty ? text : selection
    }
    .buttonStyle(.borderless)
    .disabled(text.isEmpty)
  }
}

private struct SelectablePassage: UIViewRepresentable {
  let text: String
  @Binding var selection: String
  @Environment(\.contentTypeSize) private var contentTypeSize

  func makeCoordinator() -> Coordinator {
    Coordinator(selection: $selection)
  }

  func makeUIView(context: Context) -> UITextView {
    let view = UITextView()
    view.isEditable = false
    view.isScrollEnabled = false
    view.backgroundColor = .clear
    view.textContainerInset = .zero
    view.textContainer.lineFragmentPadding = 0
    view.delegate = context.coordinator
    return view
  }

  func updateUIView(_ view: UITextView, context: Context) {
    let font = ContentTextScale.font(ofSize: 17, dynamicTypeSize: contentTypeSize)
    if view.font != font {
      view.font = font
    }
    if view.text != text {
      view.text = text
    }
  }

  func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextView, context: Context) -> CGSize? {
    guard let width = proposal.width else { return nil }
    return uiView.sizeThatFits(CGSize(width: width, height: CGFloat.greatestFiniteMagnitude))
  }

  final class Coordinator: NSObject, UITextViewDelegate {
    @Binding var selection: String
    init(selection: Binding<String>) {
      _selection = selection
    }

    func textViewDidChangeSelection(_ textView: UITextView) {
      selection = textView.selectedTextRange.flatMap { textView.text(in: $0) } ?? ""
    }
  }
}
