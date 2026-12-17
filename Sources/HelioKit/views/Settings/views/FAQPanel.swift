import SwiftUI

struct FAQPanel: View {
  @Environment(\.useTheme) private var theme

  var body: some View {
    List {
      Section {
        QuestionAnswer(question: "What's Helio Everywhere?", answer: "Helio Everywhere is a Safari extension that automatically redirects Reddit links to Helio.", systemImage: "safari")
        QuestionAnswer(question: "Do I need an API key?", answer: "No. Sign in with Reddit, or use your own API key if you already have one.", systemImage: "key.horizontal")
        QuestionAnswer(question: "Where do I report bugs?", answer: "File an issue on GitHub at [sozercan/helio](https://github.com/sozercan/helio/issues).", systemImage: "ladybug")
        QuestionAnswer(question: "Where does Helio come from?", answer: "Helio is maintained by [sozercan](https://github.com/sozercan). It builds on the open-source Winston app and its community.", systemImage: "person")
      }
      .themedListSection()
    }
    .themedListBG(theme.lists.bg)
    .navigationBarTitle("Frequently Asked Questions", displayMode: .inline)
  }
}

struct QuestionAnswer: View {
  var question: LocalizedStringKey
  var answer: LocalizedStringKey
  var systemImage: String?
  var body: some View {
    VStack {
      HStack {
        if let systemImage {
          Image(systemName: systemImage)
        }
        Text(question)
        Spacer()
      }
      .fontWeight(.bold)
      .font(.system(.headline))
      .padding(.bottom, 5)
      HStack {
        Text(answer)
        Spacer()
      }
    }
  }
}
