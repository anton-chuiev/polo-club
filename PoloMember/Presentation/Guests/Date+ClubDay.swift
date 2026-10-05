import Foundation
import PoloDomain

extension FormatStyle where Self == Date.FormatStyle {
    /// A visit day as the club counts it — "Mon, 12 Oct 2026" — wherever the phone is.
    static var clubDay: Date.FormatStyle {
        var style = Date.FormatStyle(date: .abbreviated, time: .omitted).weekday(.abbreviated)
        style.timeZone = Calendar.club.timeZone
        return style
    }
}
