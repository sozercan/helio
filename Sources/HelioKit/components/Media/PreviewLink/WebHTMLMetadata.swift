import CoreFoundation
import Foundation

enum WebHTMLMetadata {
  static let maxReadBytes = 262_144

  private static let blockedTitles: [String] = [
    "just a moment",
    "attention required",
    "access denied",
    "client challenge",
    "please wait for verification",
    "verify you are human",
    "are you a robot",
    "bot check",
    "ddos-guard",
    "checking your browser",
  ]

  static func decodeHTML(_ data: Data, contentType: String?) -> String? {
    guard !data.isEmpty else { return nil }
    if let (bomEncoding, offset) = detectBOM(in: data) {
      return decodeLossy(data.dropFirst(offset), encoding: bomEncoding)
    }
    if let label = charsetFromContentType(contentType), let encoding = whatwgEncoding(for: label) {
      return decodeLossy(data, encoding: encoding)
    }
    if let label = prescanHTMLCharset(in: data.prefix(65_536)), let encoding = whatwgEncoding(for: label) {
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
    return nil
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

  private static func detectBOM(in data: Data) -> (String.Encoding, Int)? {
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
    let patterns = [
      #"(?i)<meta[^>]+charset\s*=\s*["']?([^"'\s/>;]+)"#,
      #"(?i)<\?xml[^>]+encoding\s*=\s*["']([^"'\s]+)"#,
    ]
    for pattern in patterns {
      if let regex = try? NSRegularExpression(pattern: pattern),
         let match = regex.firstMatch(in: ascii, range: NSRange(ascii.startIndex..., in: ascii)),
         let range = Range(match.range(at: 1), in: ascii)
      {
        return String(ascii[range])
      }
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
    guard let normalized = title?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !normalized.isEmpty else {
      return false
    }
    return blockedTitles.contains { normalized.contains($0) }
  }

  static func extract(from html: String, baseURL: URL) -> LinkMetadataLoader.Metadata? {
    let meta = parseMetaTags(in: html)
    let rawTitle = firstNonEmpty(meta["og:title"], meta["twitter:title"], extractTitleTag(in: html))
    guard !isAntiBotTitle(rawTitle) else { return nil }
    let title = rawTitle.map(decodeHTMLEntities)
    let description = firstNonEmpty(meta["og:description"], meta["twitter:description"], meta["description"]).map(decodeHTMLEntities)
    let rawImage = firstNonEmpty(meta["og:image"], meta["og:image:secure_url"], meta["twitter:image"], meta["twitter:image:src"])
    let resolvedImage = rawImage.flatMap { URL(string: decodeHTMLEntities($0), relativeTo: baseURL)?.absoluteURL.absoluteString }
    let canonicalURL = firstNonEmpty(meta["og:url"]).flatMap { URL(string: decodeHTMLEntities($0), relativeTo: baseURL)?.absoluteURL.absoluteString } ?? baseURL.absoluteString
    guard title != nil || description != nil || resolvedImage != nil else { return nil }
    return LinkMetadataLoader.Metadata(title: title, description: description, image: resolvedImage, url: canonicalURL)
  }

  private static func firstNonEmpty(_ values: String?...) -> String? {
    for value in values {
      if let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty {
        return trimmed
      }
    }
    return nil
  }

  private static func parseMetaTags(in html: String) -> [String: String] {
    var result: [String: String] = [:]
    guard let tagRegex = try? NSRegularExpression(pattern: #"(?is)<meta\b(?:"[^"]*"|'[^']*'|[^>"'])*>"#),
          let attrRegex = try? NSRegularExpression(pattern: #"(?is)([a-zA-Z_:][-a-zA-Z0-9_:.]*)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'=<>`]+))"#)
    else {
      return result
    }
    let fullRange = NSRange(html.startIndex..., in: html)
    for tagMatch in tagRegex.matches(in: html, range: fullRange) {
      guard let tagRange = Range(tagMatch.range, in: html) else { continue }
      let tag = String(html[tagRange])
      var attrs: [String: String] = [:]
      let tagNSRange = NSRange(tag.startIndex..., in: tag)
      for attrMatch in attrRegex.matches(in: tag, range: tagNSRange) {
        guard let nameRange = Range(attrMatch.range(at: 1), in: tag) else { continue }
        let name = tag[nameRange].lowercased()
        let valueRange = [2, 3, 4].compactMap { Range(attrMatch.range(at: $0), in: tag) }.first
        if let valueRange {
          attrs[name] = String(tag[valueRange])
        }
      }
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
    guard text.contains("&"),
          let entityRegex = try? NSRegularExpression(pattern: #"&(?:#x([0-9a-fA-F]+)|#([0-9]+)|([a-zA-Z]+));"#)
    else { return text }
    let named: [String: String] = [
      "amp": "&",
      "lt": "<",
      "gt": ">",
      "quot": "\"",
      "apos": "'",
      "nbsp": " ",
      "ndash": "–",
      "mdash": "—",
      "hellip": "…",
      "lsquo": "‘",
      "rsquo": "’",
      "ldquo": "“",
      "rdquo": "”",
    ]
    let matches = entityRegex.matches(in: text, range: NSRange(text.startIndex..., in: text))
    guard !matches.isEmpty else { return text }
    var output = ""
    var cursor = text.startIndex
    for match in matches {
      guard let fullRange = Range(match.range, in: text) else { continue }
      output.append(contentsOf: text[cursor ..< fullRange.lowerBound])
      let replacement: String? = if let hexRange = Range(match.range(at: 1), in: text),
                                    let scalar = UInt32(text[hexRange], radix: 16).flatMap(UnicodeScalar.init)
      {
        String(scalar)
      } else if let decRange = Range(match.range(at: 2), in: text),
                let scalar = UInt32(text[decRange], radix: 10).flatMap(UnicodeScalar.init)
      {
        String(scalar)
      } else if let nameRange = Range(match.range(at: 3), in: text) {
        named[text[nameRange].lowercased()]
      } else {
        nil
      }
      output.append(replacement ?? String(text[fullRange]))
      cursor = fullRange.upperBound
    }
    output.append(contentsOf: text[cursor...])
    return output
  }

  static func fetchBounded(url: URL, session: URLSession = .shared) async -> LinkMetadataLoader.Metadata? {
    var request = URLRequest(url: url)
    request.httpShouldHandleCookies = false
    request.setValue("facebookexternalhit/1.1", forHTTPHeaderField: "User-Agent")
    request.setValue("bytes=0-\(maxReadBytes - 1)", forHTTPHeaderField: "Range")
    request.timeoutInterval = 15

    guard let (bytes, response) = try? await session.bytes(for: request) else {
      return nil
    }
    defer { bytes.task.cancel() }
    guard let http = response as? HTTPURLResponse,
          (200 ... 299).contains(http.statusCode)
    else {
      return nil
    }

    var buffer = Data()
    buffer.reserveCapacity(min(maxReadBytes, 32_768))
    do {
      for try await byte in bytes {
        buffer.append(byte)
        if buffer.count >= maxReadBytes {
          break
        }
      }
    } catch {
      if buffer.isEmpty {
        return nil
      }
    }

    let contentType = http.value(forHTTPHeaderField: "Content-Type")
    let finalURL = http.url ?? url
    guard let html = decodeHTML(buffer, contentType: contentType) else { return nil }
    return extract(from: html, baseURL: finalURL)
  }
}
