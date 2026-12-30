import MarkdownUI
import SwiftUI

struct SubredditRulesTab: View {
  var subreddit: Subreddit
  @State var loading = true
  @Environment(\.screenAccount) private var account
  @State var data: RedditAPI.FetchSubRulesResponse?
  var body: some View {
    if loading {
      ProgressView()
        .frame(maxWidth: .infinity, minHeight: 400)
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
        .onAppear {
          Task(priority: .userInitiated) {
            let newData = await subreddit.fetchRules(account: account?.credential)
            withAnimation {
              data = newData
              loading = false
            }
          }
        }
    } else {
      if let rules = data?.rules, !rules.isEmpty {
        Section {
          ForEach(Array(rules.enumerated()), id: \.offset) { i, rule in
            HStack(alignment: .top, spacing: 12) {
              Text(String(i + 1))
                .frame(width: 24, height: 24)
                .fontSize(16, .semibold)
                .background(Color.accentColor, in: Circle())
                .foregroundStyle(Color.onAccent)

              VStack(alignment: .leading) {
                Text(rule.short_name ?? String(localized: "Unnamed rule"))
                  .fontSize(22, .bold)

                let text = MarkdownUtil.formatForMarkdown(rule.description ?? "")
                Markdown(text.isEmpty ? "Rule without description." : text)
                  .markdownTheme(.helioMarkdown(fontSize: 16))
                  .opensLinksInItsColumn()
              }
            }
            .multilineTextAlignment(.leading)
          }
        }
      } else if data != nil {
        Text("This sub doesn't have any rules")
      } else {
        ContentUnavailableView {
          Label("Couldn't load the rules", systemImage: "exclamationmark.triangle")
        } actions: {
          Button("Try Again") {
            withAnimation { loading = true }
          }
        }
        .listRowBackground(Color.clear)
      }
    }
  }
}
