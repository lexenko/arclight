import ArclightPrompts
import Foundation

extension SoundLibrary {
    public static func motionItem(_ take: MotionRecording) -> Item {
        let title: String, tags: String, events: String, duration: Double, contact: Double
        switch take {
        case .transfer:
            title = "Soft rising digital handoff"
            tags = "ui signal transfer digital motion glide cursor data network flow move travel interface send return"
            duration = 0.62
            contact = 0.095
            events = "Rounded electronic flutter. Reverse to descend. Match one transfer, leave steady travel open."
        case .divide:
            title = "Fine granular separation"
            tags = "cut slice split divide tear detach zip zipper line pixel digital motion swipe texture"
            duration = 1.75
            contact = 0.095
            events = "Fine teeth from 0.095, softer by 1.0. Trim to the visible stroke and fade the exit."
        case .unfold:
            title = "Soft expanding interface pop"
            tags = "ui open expand unfold button interface appear reveal digital motion panel pop"
            duration = 0.26
            contact = 0.055
            events = "Round opening followed by a soft stop. Sync to the expansion."
        case .settle:
            title = "Light digital confirmation"
            tags = "ui settle confirm button interface click pop latch arrive finish digital motion response"
            duration = 0.29
            contact = 0.07
            events = "Brief rounded landing. Check whether it suggests a user action that did not happen."
        case .pressure:
            title = "Muted low pressure and rebound"
            tags = "soft bump impact press elastic contact weight resistance low motion stop touch"
            duration = 0.21
            contact = 0.02
            events = "Close low thump with a second pulse at 0.13."
        }
        return Item(
            id: take.id, title: title, creator: "Arclight · generated with Sound",
            duration: duration, license: "included", source: "Arclight Motion", fileURL: take.asset.absoluteString,
            fileType: "wav", tags: tags.split(separator: " ").map(String.init), contact: contact, events: events)
    }
}
