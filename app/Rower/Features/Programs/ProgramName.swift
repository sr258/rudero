import RowerKit
import SwiftUI

/// Localized program names (S06 Decision 22): one literal per program, so the String Catalog
/// extraction sees them and views never need `String(localized:)`. The rowing-themed English
/// names replace the original app's cycling names (S06 correction C1); translations come in S12.
enum ProgramName {
    static func key(for program: ResistanceProgram) -> LocalizedStringKey {
        switch program.key {
        case "pro_0": "Rising tide"
        case "pro_1": "Tide turn"
        case "pro_2": "Swell"
        case "pro_3": "Choppy water"
        case "pro_4": "Slack water"
        case "pro_5": "Headwind"
        case "pro_6": "Pyramid"
        case "pro_7": "Rapids"
        case "pro_8": "Upstream"
        case "pro_9": "Power pieces"
        default: LocalizedStringKey(program.nameEN)
        }
    }
}
