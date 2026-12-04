import Foundation

// Everything a video can be told to be, in one place. The app checks what Claude asks against it,
// Claude reads it (prompts say {{values KEY}} and get the list, with what each one is), and the engine
// draws by these same names: a kind added here and not drawn there doesn't build.

/// One thing a piece can be: its name as Claude says it, and what it is, in Claude's words ("" says nothing more)
struct Option { let name: String; let about: String }

/// How a zoom goes in and comes back
enum ZoomStyle: String, CaseIterable {
    case normal, gentle, strong, dramatic, punch, push, shake
    var about: String {
        switch self {
        case .normal: return "the usual"
        case .gentle: return "a little and slowly, and stays a while"
        case .strong: return "closer and firm"
        case .dramatic: return "very close and very fast, overshooting a little and coming back: for effect"
        case .punch: return "all at once, no movement: a punch-in"
        case .push: return "a slow, slight push-in through the whole sentence, like a dolly"
        case .shake: return "a brief camera shake, without getting closer: an impact"
        }
    }
}
/// The colour and air of the camera's picture
enum GradeLook: String, CaseIterable {
    case plain = "none", blackAndWhite = "black and white", noir, sepia, warm, cool, vintage, cinema, vivid, muted, contrast, soft
    var about: String {
        switch self {
        case .noir: return "hard black and white, with contrast"
        case .vintage: return "old, faded"
        case .cinema: return "cinematic: greenish shadows, orange highlights, dark corners"
        case .vivid: return "intense colours"
        case .muted: return "little colour"
        case .soft: return "soft, dreamy light"
        default: return ""
        }
    }
}
/// From one part to the next, or from and to a colour at the start and the end
enum FadeLook: String, CaseIterable {
    case crossfade, black, white, blur
    var about: String {
        switch self {
        case .crossfade: return "a crossfade, one image melts into the next"
        case .black: return "a dip to black and back"
        case .white: return "a flash"
        case .blur: return ""
        }
    }
}
/// Where a fade is: from the start, to the end, or around a moment
enum FadeSide: String { case `in`, out, mid }
enum Catalog {
    private static func plainList(_ names: [String]) -> [Option] { names.map { Option(name: $0, about: "") } }
    private static let enter = plainList(["appear", "slide", "slide left", "slide right", "slide up", "slide down", "grow", "cut"])
    /// The letters, by what they look like (Letters.swift has the family each one is)
    static let letters: [Option] = [
        ("modern", "the usual"), ("neutral", "Helvetica-like"), ("geometric", ""), ("futuristic", ""), ("rounded", ""), ("humanist", ""),
        ("classic", "serif, newspaper-like"), ("book", ""), ("elegant", "luxury, thin and thick"), ("fashion", "magazine-like"), ("sturdy", ""),
        ("condensed", "narrow"), ("industrial", ""), ("poster", "meme-like, Impact"), ("solid", "very heavy"), ("typewriter", ""),
        ("code", "computer code"), ("handwritten", ""), ("calligraphy", "wedding calligraphy"), ("marker", ""), ("comic", ""), ("engraved", ""), ("retro", ""),
    ].map { Option(name: $0.0, about: $0.1) }
    /// What each property can be: "kind.property" when it's that kind's own, "property" for every kind
    static let values: [String: [Option]] = [
        "size": plainList(["mini", "small", "normal", "large", "huge", "full"]), "closeness": plainList(["normal", "close", "very close"]),
        "shape": plainList(["sharp", "soft", "round", "circle"]), "opacity": plainList(["none", "low", "medium", "high"]),
        "marks": plainList(["numbers", "dots", "none"]), "flow": plainList(["vertical", "horizontal", "one"]),
        "enter": enter, "exit": enter, "speed": plainList(["slow", "normal", "fast"]), "type": plainList(["color", "camera", "image"]),
        "role": plainList(["title", "paragraph"]), "weight": plainList(["thin", "normal", "medium", "bold", "heavy"]),
        "align": plainList(["center", "left", "right"]), "letter_spacing": plainList(["tight", "normal", "wide"]),
        "line_spacing": plainList(["tight", "normal", "wide"]), "strength": plainList(["low", "medium", "high"]),
        "filter.style": GradeLook.allCases.map { Option(name: $0.rawValue, about: $0.about) },
        "transition.style": FadeLook.allCases.map { Option(name: $0.rawValue, about: $0.about) },
        "zoom.style": ZoomStyle.allCases.map { Option(name: $0.rawValue, about: $0.about) },
        "font": letters,
    ]
    /// The names a property can take, for this kind of piece; nil: it isn't a list
    static func names(_ kind: String, _ property: String) -> [String]? { (values["\(kind).\(property)"] ?? values[property])?.map(\.name) }
    /// As Claude reads it: "a (what a is), b, c (what c is)"
    static func line(_ key: String) -> String {
        (values[key] ?? []).map { $0.about.isEmpty ? $0.name : "\($0.name) (\($0.about))" }.joined(separator: ", ")
    }
}
