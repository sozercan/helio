import Foundation

extension RedditAPI {
  struct SearchListingPayload: Encodable {
    let q: String
    let after: String?
    let limit: Int
    let show = "all"
    let search_query_id = UUID().uuidString
    let typeahead_active = true
    let sr_detail = true
    let sort = "relevance"
    let raw_json = 1
  }
}
