import Foundation

func L(_ key: String) -> String {
  let preference = UserDefaults.standard.string(forKey: "appLanguage") ?? "system"
  let language =
    preference == "system"
    ? (Locale.preferredLanguages.first?.hasPrefix("zh") == true ? "zh-Hans" : "en") : preference
  guard let path = Bundle.module.path(forResource: language, ofType: "lproj"), let bundle = Bundle(path: path)
  else { return key }
  let patterns = [
    (
      "^The destination rejected the upload \\(HTTP (-?[0-9]+)\\)\\.$",
      "The destination rejected the upload (HTTP %d)."
    ),
    (
      "^Device unlock is unavailable \\(Keychain (-?[0-9]+)\\)\\. Keep using your project password\\.$",
      "Device unlock is unavailable (Keychain %d). Keep using your project password."
    ),
  ]
  for (pattern, formatKey) in patterns {
    if let regex = try? NSRegularExpression(pattern: pattern),
      let match = regex.firstMatch(in: key, range: NSRange(key.startIndex..., in: key)),
      let range = Range(match.range(at: 1), in: key), let number = Int(key[range])
    {
      return String(format: bundle.localizedString(forKey: formatKey, value: formatKey, table: nil), number)
    }
  }
  return bundle.localizedString(forKey: key, value: key, table: nil)
}
