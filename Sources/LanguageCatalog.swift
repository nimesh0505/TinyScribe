import Foundation

// Exact TinyASR decoder codes, including non-BCP-47 spellings from the model headers.
// File sizes and Git blob IDs correspond to the same upstream revision as Scripts/prepare.sh.
struct ModelPack: Hashable, Sendable {
    let file: String
    let bytes: Int
    let blob: String
    var bundled: Bool { file == "en-ru-uk.tzf" }
    var size: String { String(format: "%.1f MB", Double(bytes) / 1_000_000) }
    static let revision = "c2e03f26442ab2e4b9e14c3919a85eede2f86d84"
    var url: URL {
        URL(string: "https://raw.githubusercontent.com/dkaraush/tinyasr/\(Self.revision)/models/\(file).gz")!
    }
}

struct SpeechLanguage: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let nativeName: String
    let pack: ModelPack
    var isEnglish: Bool { id == "en" }
    var usesWordSpaces: Bool { !["zh", "ja", "yue", "th", "lo", "km", "my"].contains(baseCode) }
    private var baseCode: String { String(id.prefix { $0 != "-" && $0 != "_" }) }

    func matches(_ search: String) -> Bool {
        search.isEmpty || name.localizedStandardContains(search) || nativeName.localizedStandardContains(search)
            || id.localizedCaseInsensitiveCompare(search) == .orderedSame
    }

    static let english = all.first { $0.id == "en" }!
    static let all: [SpeechLanguage] = {
        var languages: [SpeechLanguage] = []
        func add(_ file: String, _ bytes: Int, _ blob: String, _ options: [(String, String)]) {
            let pack = ModelPack(file: file, bytes: bytes, blob: blob)
            for (code, name) in options {
                let base = String(code.prefix { $0 != "-" && $0 != "_" })
                let native = Locale(identifier: code).localizedString(forLanguageCode: base) ?? ""
                languages.append(SpeechLanguage(id: code, name: name, nativeName: native, pack: pack))
            }
        }
        add("en-ru-uk.tzf", 33400935, "b3c9fc7d8f0270eaeae847dfb85d43e81450308f", [
            ("en", "English"),
            ("ru", "Russian"),
            ("uk", "Ukrainian"),
        ])
        add("en-es-it-pt.tzf", 32201841, "fa7fd4dd5521159511303a93b307cef17dfbd7b7", [
            ("es", "Spanish"),
            ("it", "Italian"),
            ("pt", "Portuguese"),
        ])
        add("uz.tzf", 34192850, "c401f86636f691edb358866ac1deafed68cc812f", [
            ("uz-Latn", "Uzbek (Latin)"),
            ("uz-Latin-Russian", "Uzbek (Latin with Russian)"),
            ("uz-Cyrl", "Uzbek (Cyrillic)"),
        ])
        add("fa.tzf", 35815700, "548616f1c77cf1bc24e23b851b1d4f83310f2871", [
            ("fa", "Persian"),
        ])
        add("en-km.tzf", 30127841, "d27d2c9df9ecf6fdb60a7a4f5a08e22a402c2264", [
            ("km", "Khmer"),
        ])
        add("ar.tzf", 31288207, "e5b5af55e1ffcb6a8810ac80c3f84070c519e02d", [
            ("ar", "Arabic"),
            ("ar-EG", "Arabic (Egyptian)"),
            ("ar-Levantine", "Arabic (Levantine)"),
            ("ar-Gulf", "Arabic (Gulf)"),
            ("ar-IQ", "Arabic (Iraqi)"),
            ("ar-MA", "Arabic (Moroccan)"),
            ("ar-DZ", "Arabic (Algerian)"),
            ("ar-TN", "Arabic (Tunisian)"),
            ("ar-LY", "Arabic (Libyan)"),
            ("ar-SD", "Arabic (Sudanese)"),
            ("ar-YE", "Arabic (Yemeni)"),
            ("ar-MR", "Arabic (Mauritanian)"),
        ])
        add("id-ms.tzf", 31307751, "e62b09365ba24bfeb475a8704dd6c37104669bf6", [
            ("id", "Indonesian"),
            ("ms", "Malay"),
        ])
        add("fr-de.tzf", 32274593, "12ade73014b8d33d2b7b12fa23b8e8fd5e9180e0", [
            ("fr", "French"),
            ("de", "German"),
        ])
        add("zh.tzf", 37248441, "ba43ae0609a817720c61a403bf7f7dd3039740b4", [
            ("zh-Hans", "Chinese (Simplified)"),
            ("zh-Hant", "Chinese (Traditional)"),
        ])
        add("tr-az.tzf", 31313514, "1aaa2c366bd33dc6d269f126d5704a2b4aecc2c7", [
            ("tr", "Turkish"),
            ("az", "Azerbaijani"),
        ])
        add("hi-mr-ur.tzf", 31845599, "27176a4e7ca0cb5f1b4fe709a5c60c257c372aeb", [
            ("hi", "Hindi"),
            ("hi-Deva", "Hindi (Devanagari only)"),
            ("mr", "Marathi"),
            ("mr-Deva", "Marathi (Devanagari only)"),
            ("ur", "Urdu"),
        ])
        add("pl-cs-sk.tzf", 31813790, "793fdfaa21522e330f0e2d62b8bd8154be4d40df", [
            ("pl", "Polish"),
            ("cs", "Czech"),
            ("sk", "Slovak"),
        ])
        add("bg-sr-hr-bs-sl-mk.tzf", 36792926, "b9ac452fb4267758da0232cb4420d6fa2fa7e804", [
            ("bg", "Bulgarian"),
            ("sr", "Serbian (Cyrillic)"),
            ("sr_latn", "Serbian (Latin)"),
            ("hr", "Croatian"),
            ("bs", "Bosnian"),
            ("sl", "Slovenian"),
            ("mk", "Macedonian"),
        ])
        add("ko.tzf", 37771646, "f9bdfb76ffc02fc10a2ae16b1b759f62f5679b08", [
            ("ko", "Korean"),
        ])
        add("vi.tzf", 36794081, "eeb9ddeb0ea627bf6e808eb1381d3c5a2d6fd790", [
            ("vi", "Vietnamese"),
        ])
        add("nl-sv-no-da-is-af.tzf", 38278216, "3899856af968762647f00c6d296a93497e87b93b", [
            ("nl", "Dutch"),
            ("sv", "Swedish"),
            ("no-Bokmål", "Norwegian (Bokmål)"),
            ("no-Nynorsk", "Norwegian (Nynorsk)"),
            ("da", "Danish"),
            ("is", "Icelandic"),
            ("af", "Afrikaans"),
        ])
        add("ja.tzf", 38764152, "72c82e4d2acc91d8a00adabec8f50d2e7c1266e4", [
            ("ja", "Japanese"),
            ("ja-Hira", "Japanese (Hiragana)"),
            ("ja-Kana", "Japanese (Katakana)"),
        ])
        add("he.tzf", 37799563, "31950e1a4d12af7f8964f91aefaf7d0b8449eb45", [
            ("he", "Hebrew"),
        ])
        add("kk-ky.tzf", 37766871, "2c7ee4f5d434a94861f4b47bc2fa406a59605ee1", [
            ("kk", "Kazakh"),
            ("ky", "Kyrgyz"),
        ])
        add("th-lo.tzf", 36804890, "63c26a1290c918b402e7cb198f3a9e934bc73ff5", [
            ("th", "Thai"),
            ("lo", "Lao"),
        ])
        add("my.tzf", 35838550, "43675ed1906ef782fd3e6638925d9512b7a50d9a", [
            ("my", "Burmese"),
        ])
        add("gu-bn-pa-si-or-as.tzf", 38290793, "55dd275c1bdfaf5ed1d01f5681bac8d145a0c1f2", [
            ("gu", "Gujarati"),
            ("pa", "Punjabi"),
            ("si", "Sinhala"),
            ("or", "Odia"),
            ("as", "Assamese"),
        ])
        add("ta-te-kn-ml.tzf", 38749394, "023013fca051f4992c716fc187a42eb3ffd15deb", [
            ("ta", "Tamil"),
            ("te", "Telugu"),
            ("kn", "Kannada"),
            ("ml", "Malayalam"),
        ])
        add("hu-fi-et.tzf", 37774766, "06470ed242f8447ce4fbd9ff5474ab6a1bc18161", [
            ("hu", "Hungarian"),
            ("fi", "Finnish"),
            ("et", "Estonian"),
        ])
        add("ro-sq.tzf", 36809390, "46092b338d97dc2892daa5025f33ea5ce5cccf6c", [
            ("ro", "Romanian"),
            ("sq", "Albanian"),
        ])
        add("el.tzf", 35845004, "5818dac493899ecc51719473660717419e3ff072", [
            ("el", "Greek"),
        ])
        add("ka-hy.tzf", 36813389, "912d07579523bce90740b97f6c34507873ecd3dd", [
            ("ka", "Georgian"),
            ("hy", "Armenian"),
        ])
        add("yue.tzf", 39728127, "072482a3ba57013df0d1028769ff7af8dfa1e42d", [
            ("yue", "Cantonese"),
        ])
        add("lt-lv.tzf", 36807639, "86b59bf69fd4cba0d93dbf651f8c6f20320f57d8", [
            ("lt", "Lithuanian"),
            ("lv", "Latvian"),
        ])
        add("ku.tzf", 36787172, "de6b8d4792a4e1aaaba0ccf8cc228ff0fa72f65a", [
            ("ku-Kurmanji", "Kurdish (Kurmanji)"),
            ("ku-Sorani", "Kurdish (Sorani)"),
        ])
        add("tt-ba.tzf", 37754690, "a1416247f9cfb009222f5ae4fe6ee2463b132fdb", [
            ("tt", "Tatar"),
            ("ba", "Bashkir"),
        ])
        add("mn.tzf", 36715471, "a41a44c3da359041fa0ba9e0a9220cd4bd11a799", [
            ("mn", "Mongolian"),
        ])
        add("tg.tzf", 36742404, "4890e8659d226ac50c34392eb592f522c1387aa7", [
            ("tg", "Tajik"),
        ])
        add("tk.tzf", 36778359, "4747052681da3087fc354083ac8924fad98e2e24", [
            ("tk", "Turkmen"),
        ])
        add("am.tzf", 36730123, "16a7dd25be899759c681947841406842d7687f32", [
            ("am", "Amharic"),
        ])
        add("be.tzf", 36771925, "4511fad2161cfce94c09f848f9a7ce9930f0c2af", [
            ("be", "Belarusian"),
        ])
        add("bn.tzf", 35834382, "ee34ebaeaf5d2688142e9a1fb9daab21744f19a0", [
            ("bn", "Bengali"),
        ])
        return languages.sorted { $0.name < $1.name }
    }()
}
