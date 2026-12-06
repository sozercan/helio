import Foundation
import OSLog

enum DiagnosticLogRedactor {
  private static let bearerRegex = try? NSRegularExpression(
    pattern: #"(?i)(bearer|basic)\s+[A-Za-z0-9\-._~+/]+=*"#,
  )
  private static let secretParamRegex = try? NSRegularExpression(
    pattern: #"(?i)([?&](?:access_token|refresh_token|token|code|secret|password|auth|session|cookie|reddit_session|token_v2)=)[^&\s#]+"#,
  )
  private static let cookieHeaderRegex = try? NSRegularExpression(
    pattern: #"(?i)((?:set-)?cookie\s*:\s*)[^\r\n]+"#,
  )
  private static let emailRegex = try? NSRegularExpression(
    pattern: #"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}"#,
  )
  private static let homePathRegex = try? NSRegularExpression(
    pattern: #"(?:/Users/[^/\s]+/Library/Developer/CoreSimulator/Devices/[A-Fa-f0-9-]+/data/Containers/Data/Application/[A-Fa-f0-9-]+|/Users/[^/\s]+/Library/Developer/CoreSimulator/Devices/[A-Fa-f0-9-]+|/Users/[^/\s]+|/var/mobile/Containers/Data/Application/[A-Fa-f0-9-]+)"#,
  )
  private static let userPrefixRegex = try? NSRegularExpression(
    pattern: #"(?i)((?<![A-Za-z0-9_])u/|/user/)([A-Za-z0-9_-]{3,24})"#,
  )

  static func redact(_ raw: String) -> String {
    var result = raw
    result = replace(result, regex: bearerRegex, template: "$1 [REDACTED]")
    result = replace(result, regex: secretParamRegex, template: "$1[REDACTED]")
    result = replace(result, regex: cookieHeaderRegex, template: "$1[REDACTED]")
    result = replace(result, regex: emailRegex, template: "[REDACTED_EMAIL]")
    result = replace(result, regex: homePathRegex, template: "[REDACTED_PATH]")
    result = replace(result, regex: userPrefixRegex, template: "$1[REDACTED_USER]")
    return result
  }

  static func exportRedactedLogFile(subsystem: String = "com.sertacozercan.helio", hoursBack: TimeInterval = 24) throws -> URL {
    let text = try collectRedactedLogs(subsystem: subsystem, hoursBack: hoursBack)
    let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
    let unique = UUID().uuidString.prefix(8)
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("Helio-Diagnostics-\(stamp)-\(unique).log")
    try text.write(to: url, atomically: true, encoding: .utf8)
    return url
  }

  static func collectRedactedLogs(subsystem: String = "com.sertacozercan.helio", hoursBack: TimeInterval = 24) throws -> String {
    let store = try OSLogStore(scope: .currentProcessIdentifier)
    let since = store.position(date: Date().addingTimeInterval(-hoursBack * 3600))
    let predicate = NSPredicate(format: "subsystem == %@", subsystem)
    let entries = try store.getEntries(at: since, matching: predicate)
    let formatter = ISO8601DateFormatter()
    var lines: [String] = []
    lines.append("Helio Local Diagnostics (Redacted)")
    lines.append("Generated: \(formatter.string(from: Date()))")
    lines.append("")
    for case let entry as OSLogEntryLog in entries {
      let timestamp = formatter.string(from: entry.date)
      let message = redact(entry.composedMessage)
      lines.append("[\(timestamp)] [\(entry.category)] \(message)")
    }
    if lines.count == 3 {
      lines.append("(No recent Helio log entries recorded in this process.)")
    }
    return lines.joined(separator: "\n") + "\n"
  }

  private static func replace(_ input: String, regex: NSRegularExpression?, template: String) -> String {
    guard let regex else { return input }
    let range = NSRange(input.startIndex ..< input.endIndex, in: input)
    return regex.stringByReplacingMatches(in: input, options: [], range: range, withTemplate: template)
  }
}
