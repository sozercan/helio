import CoreFoundation
import Foundation
import HelioCore

enum WebHTMLMetadata {
  static let maxReadBytes = 262_144

  private static let blockedTitles: Set<String> = [
    "just a moment",
    "just a moment...",
    "attention required",
    "attention required!",
    "access denied",
    "client challenge",
    "please wait for verification",
    "verify you are human",
    "are you a robot?",
    "are you a robot",
    "bot check",
    "ddos-guard",
    "checking your browser",
    "checking your browser...",
  ]

  static func decodeHTML(_ data: Data, contentType: String?) -> String? {
    guard !data.isEmpty else { return nil }
    if let (bomEncoding, offset) = detectBOM(in: data) {
      return decodeLossy(data.dropFirst(offset), encoding: bomEncoding)
    }
    if let label = charsetFromContentType(contentType), let encoding = whatwgEncoding(for: label) {
      return decodeLossy(data, encoding: encoding)
    }
    if let label = prescanHTMLCharset(in: data.prefix(65_536)), let rawEncoding = whatwgEncoding(for: label) {
      let encoding = (rawEncoding == .utf16LittleEndian || rawEncoding == .utf16BigEndian) ? .utf8 : rawEncoding
      return decodeLossy(data, encoding: encoding)
    }
    if let utf8 = decodeLossyUTF8(data) {
      return utf8
    }
    return String(data: data, encoding: .windowsCP1252) ?? String(data: data, encoding: .isoLatin1)
  }

  private static func decodeLossy(_ data: Data, encoding: String.Encoding) -> String? {
    if let strict = String(data: data, encoding: encoding) {
      return strict
    }
    for trim in 1 ... min(4, data.count) {
      if let trimmed = String(data: data.dropLast(trim), encoding: encoding) {
        return trimmed
      }
    }
    if encoding == .utf8 {
      return decodeUTF8WithReplacement(data)
    }
    return nil
  }

  private static func decodeUTF8WithReplacement(_ data: Data) -> String {
    var result = ""
    result.reserveCapacity(data.count)
    var iterator = data.makeIterator()
    var decoder = UTF8()
    while true {
      switch decoder.decode(&iterator) {
      case let .scalarValue(scalar):
        result.unicodeScalars.append(scalar)
      case .emptyInput:
        return result
      case .error:
        result.append("\u{FFFD}")
      }
    }
  }

  private static func decodeLossyUTF8(_ data: Data) -> String? {
    if let strict = String(data: data, encoding: .utf8) {
      return strict
    }
    for trim in 1 ... min(3, data.count) {
      if let trimmed = String(data: data.dropLast(trim), encoding: .utf8) {
        return trimmed
      }
    }
    return nil
  }

  private static func detectBOM(in data: Data) -> (encoding: String.Encoding, offset: Int)? {
    let bytes = Array(data.prefix(3))
    if bytes.count >= 3, bytes[0] == 0xEF, bytes[1] == 0xBB, bytes[2] == 0xBF {
      return (.utf8, 3)
    }
    if bytes.count >= 2, bytes[0] == 0xFE, bytes[1] == 0xFF {
      return (.utf16BigEndian, 2)
    }
    if bytes.count >= 2, bytes[0] == 0xFF, bytes[1] == 0xFE {
      return (.utf16LittleEndian, 2)
    }
    return nil
  }

  static func charsetFromContentType(_ contentType: String?) -> String? {
    guard let contentType else { return nil }
    let pattern = #"(?i)charset\s*=\s*["']?([^"';\s]+)"#
    guard let regex = try? NSRegularExpression(pattern: pattern),
          let match = regex.firstMatch(in: contentType, range: NSRange(contentType.startIndex..., in: contentType)),
          let range = Range(match.range(at: 1), in: contentType)
    else {
      return nil
    }
    return String(contentType[range])
  }

  static func prescanHTMLCharset(in data: Data) -> String? {
    guard let ascii = String(data: data, encoding: .isoLatin1) else { return nil }
    let cleaned = stripCommentsAndRawText(ascii)
    for attrs in parseAllMetaAttributes(in: cleaned) {
      if let charset = attrs["charset"], !charset.isEmpty {
        return charset
      }
      if attrs["http-equiv"]?.lowercased() == "content-type",
         let content = attrs["content"],
         let charset = charsetFromContentType(content)
      {
        return charset
      }
    }
    let xmlPattern = #"(?i)<\?xml[^>]+encoding\s*=\s*["']([^"'\s]+)"#
    if let regex = try? NSRegularExpression(pattern: xmlPattern),
       let match = regex.firstMatch(in: cleaned, range: NSRange(cleaned.startIndex..., in: cleaned)),
       let range = Range(match.range(at: 1), in: cleaned)
    {
      return String(cleaned[range])
    }
    return nil
  }

  static func whatwgEncoding(for rawLabel: String) -> String.Encoding? {
    let label = rawLabel.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    switch label {
    case "utf-8", "utf8", "unicode-1-1-utf-8":
      return .utf8
    case "iso-8859-1", "latin1", "latin-1", "l1", "us-ascii", "ascii", "windows-1252", "cp1252", "x-cp1252":
      return .windowsCP1252
    case "shift_jis", "shift-jis", "sjis", "xsjis", "ms932", "windows-31j", "csshiftjis":
      return String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.dosJapanese.rawValue)))
    case "euc-kr", "cseuckr", "ks_c_5601-1987", "ksc5601", "ksc_5601", "windows-949", "cp949":
      return String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.dosKorean.rawValue)))
    case "gbk", "gb2312", "gb_2312", "gb_2312-80", "gb18030", "x-gbk", "csgb2312":
      return String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)))
    case "big5", "big5-hkscs", "cn-big5", "csbig5", "x-x-big5":
      return String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.big5_HKSCS_1999.rawValue)))
    case "utf-16", "utf-16le":
      return .utf16LittleEndian
    case "utf-16be":
      return .utf16BigEndian
    default:
      let cfEncoding = CFStringConvertIANACharSetNameToEncoding(label as CFString)
      guard cfEncoding != kCFStringEncodingInvalidId else { return nil }
      return String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(cfEncoding))
    }
  }

  static func isAntiBotTitle(_ title: String?) -> Bool {
    guard let raw = title?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !raw.isEmpty else {
      return false
    }
    if blockedTitles.contains(raw) {
      return true
    }
    let head = raw.split(separator: "|", maxSplits: 1).first.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) } ?? raw
    return blockedTitles.contains(head)
  }

  static func extract(from html: String, baseURL: URL) -> LinkMetadataLoader.Metadata? {
    let cleaned = stripCommentsAndRawText(html)
    let meta = parseMetaTags(in: cleaned)
    return metadata(from: meta, titleTag: extractTitleTag(in: cleaned), baseURL: baseURL)
  }

  private static let openGraphKeys = ["og:url", "og:image", "og:description", "og:title"]
  private static let headTags = ["<!doctype", "<html", "<head", "<title", "<base", "<link", "<meta"]

  static func completeOpenGraph(in data: Data, contentType: String?, baseURL: URL) -> LinkMetadataLoader.Metadata? {
    let bom = detectBOM(in: data)
    guard let html = decodeLossyUTF8(data.dropFirst(bom?.offset ?? 0)) else { return nil }
    let lower = html.lowercased()
    guard openGraphKeys.allSatisfy({ lower.range(of: $0, options: .literal) != nil }),
          (bom?.encoding ?? charsetFromContentType(contentType).flatMap(whatwgEncoding)) == .utf8
    else { return nil }
    let meta = parseMetaTags(in: stripCommentsAndRawText(html, stablePrefixOnly: true))
    guard openGraphKeys.allSatisfy({ meta[$0] != nil }) else { return nil }
    return metadata(from: meta, titleTag: nil, baseURL: baseURL)
  }

  private static func metadata(from meta: [String: String], titleTag: String?, baseURL: URL) -> LinkMetadataLoader.Metadata? {
    let rawTitle = firstNonEmpty(meta["og:title"], meta["twitter:title"], titleTag)
    let title = rawTitle.map(decodeHTMLEntities)
    guard !isAntiBotTitle(title) else { return nil }
    let description = firstNonEmpty(meta["og:description"], meta["twitter:description"], meta["description"]).map(decodeHTMLEntities)
    let rawImage = firstNonEmpty(meta["og:image"], meta["og:image:secure_url"], meta["twitter:image"], meta["twitter:image:src"])
    let resolvedImage = rawImage.flatMap { URL(string: decodeHTMLEntities($0), relativeTo: baseURL)?.absoluteURL.absoluteString }
    let canonicalURL = firstNonEmpty(meta["og:url"]).flatMap { URL(string: decodeHTMLEntities($0), relativeTo: baseURL)?.absoluteURL.absoluteString } ?? baseURL.absoluteString
    guard title != nil || description != nil || resolvedImage != nil else { return nil }
    return LinkMetadataLoader.Metadata(title: title, description: description, image: resolvedImage, url: canonicalURL)
  }

  private static func stripCommentsAndRawText(_ html: String, stablePrefixOnly: Bool = false) -> String {
    let pattern = #"(?is)<!--(?:.*?-->|.*$)|<(script|style|noscript)\b[^>]*>(?:.*?</\1\s*>|.*$)|<(title|textarea)\b[^>]*>(?:.*?</\2\s*>|.*$)|<(?:[^>"']|"[^"]*"|'[^']*')*>"#
    guard let regex = try? NSRegularExpression(pattern: pattern) else { return stablePrefixOnly ? "" : html }
    let ns = html as NSString
    let matches = regex.matches(in: html, range: NSRange(location: 0, length: ns.length))
    guard !matches.isEmpty else { return stablePrefixOnly ? "" : html }
    var out = ""
    out.reserveCapacity(html.count)
    var cursor = 0
    for match in matches {
      let range = match.range
      if range.location > cursor {
        let gap = ns.substring(with: NSRange(location: cursor, length: range.location - cursor))
        if stablePrefixOnly, gap.range(of: "<", options: .literal) != nil {
          return out
        }
        out.append(gap)
      }
      let token = ns.substring(with: range)
      let lower = token.lowercased()
      if !lower.hasPrefix("<!--"),
         !lower.hasPrefix("<script"),
         !lower.hasPrefix("<style"),
         !lower.hasPrefix("<noscript")
      {
        if stablePrefixOnly {
          guard headTags.contains(where: lower.hasPrefix), !lower.dropFirst().contains("<meta") else { return out }
        }
        out.append(token)
      }
      cursor = range.location + range.length
    }
    if !stablePrefixOnly, cursor < ns.length {
      out.append(ns.substring(from: cursor))
    }
    return out
  }

  private static func firstNonEmpty(_ values: String?...) -> String? {
    for value in values {
      if let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty {
        return trimmed
      }
    }
    return nil
  }

  private static func parseAllMetaAttributes(in html: String) -> [[String: String]] {
    var results: [[String: String]] = []
    guard let tagRegex = try? NSRegularExpression(pattern: #"(?is)<(?:[^>"']|"[^"]*"|'[^']*')*>"#),
          let metaNameRegex = try? NSRegularExpression(pattern: #"(?i)^<meta(?:\s|/|>)"#)
    else {
      return results
    }
    let fullRange = NSRange(html.startIndex..., in: html)
    for tagMatch in tagRegex.matches(in: html, range: fullRange) {
      guard let tagRange = Range(tagMatch.range, in: html) else { continue }
      let tag = String(html[tagRange])
      let tagNSRange = NSRange(tag.startIndex..., in: tag)
      guard metaNameRegex.firstMatch(in: tag, range: tagNSRange) != nil else { continue }
      results.append(attributes(ofTag: tag))
    }
    return results
  }

  private static let attribute = try? NSRegularExpression(pattern: #"(?is)([a-zA-Z_:][-a-zA-Z0-9_:.]*)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'=<>`]+))"#)

  static func attributes(ofTag tag: String) -> [String: String] {
    var attributes: [String: String] = [:]
    for match in attribute?.matches(in: tag, range: NSRange(tag.startIndex..., in: tag)) ?? [] {
      guard let nameRange = Range(match.range(at: 1), in: tag) else { continue }
      let valueRange = [2, 3, 4].compactMap { Range(match.range(at: $0), in: tag) }.first
      if let valueRange {
        attributes[tag[nameRange].lowercased()] = String(tag[valueRange])
      }
    }
    return attributes
  }

  private static func parseMetaTags(in html: String) -> [String: String] {
    var result: [String: String] = [:]
    for attrs in parseAllMetaAttributes(in: html) {
      if let key = attrs["property"] ?? attrs["name"],
         let content = attrs["content"],
         !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
         result[key.lowercased()] == nil
      {
        result[key.lowercased()] = content
      }
    }
    return result
  }

  private static func extractTitleTag(in html: String) -> String? {
    guard let regex = try? NSRegularExpression(pattern: #"(?is)<title\b[^>]*>(.*?)</title>"#),
          let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
          let range = Range(match.range(at: 1), in: html)
    else {
      return nil
    }
    let collapsed = String(html[range])
      .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
      .trimmingCharacters(in: .whitespacesAndNewlines)
    return collapsed.isEmpty ? nil : collapsed
  }

  static func decodeHTMLEntities(_ text: String) -> String {
    guard text.contains("&") else { return text }
    return text.escape
  }

  static func fetchBounded(url: URL, session: URLSession = .shared, timeout: TimeInterval = 15) async -> LinkMetadataLoader.Metadata? {
    var request = URLRequest(url: url)
    request.httpShouldHandleCookies = false
    request.setValue("facebookexternalhit/1.1", forHTTPHeaderField: "User-Agent")
    request.setValue("bytes=0-\(maxReadBytes - 1)", forHTTPHeaderField: "Range")
    request.timeoutInterval = timeout

    guard let (bytes, response) = try? await session.bytes(for: request) else {
      return nil
    }
    defer { bytes.task.cancel() }
    guard let http = response as? HTTPURLResponse,
          (200 ... 299).contains(http.statusCode)
    else {
      return nil
    }

    let contentType = http.value(forHTTPHeaderField: "Content-Type")
    let finalURL = http.url ?? url
    var buffer = Data()
    buffer.reserveCapacity(min(maxReadBytes, 32_768))
    do {
      for try await byte in bytes {
        buffer.append(byte)
        if buffer.count == 4096, let metadata = completeOpenGraph(in: buffer, contentType: contentType, baseURL: finalURL) {
          return metadata
        }
        if buffer.count >= maxReadBytes {
          break
        }
      }
    } catch {
      if buffer.isEmpty {
        return nil
      }
    }

    guard let html = decodeHTML(buffer, contentType: contentType) else { return nil }
    return extract(from: html, baseURL: finalURL)
  }
}
