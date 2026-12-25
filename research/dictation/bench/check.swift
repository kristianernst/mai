import Foundation
import Speech

// The archived baseline would otherwise install a missing language automatically.
let installed = await DictationTranscriber.installedLocales
let english = Locale.current.language.languageCode == .english ? Locale.current : Locale(identifier: "en_US")
guard let first = await DictationTranscriber.supportedLocale(equivalentTo: english),
      installed.contains(where: { $0.identifier == first.identifier }),
      installed.contains(where: { $0.language.languageCode == .danish }) else {
    print("This comparison needs installed English and Danish Dictation. Nothing downloaded.")
    exit(1)
}
let module = DictationTranscriber(locale: first, preset: .progressiveShortDictation)
if try await AssetInventory.assetInstallationRequest(supporting: [module]) != nil {
    print("An asset is missing. Nothing downloaded.")
    exit(1)
}
print("Dictation", installed.map(\.identifier))
print("General English", SpeechTranscriber.isAvailable, await SpeechTranscriber.installedLocales.map(\.identifier))
