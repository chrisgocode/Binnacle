import Foundation

enum AlertStyle: String, Codable, CaseIterable, Identifiable {
    case voice
    case tone
    case off

    var id: Self { self }

    var title: String {
        switch self {
        case .voice: "Voice"
        case .tone: "Tone"
        case .off: "Off"
        }
    }
}

enum AlertKind: String, CaseIterable, Identifiable {
    case overLimit
    case camera
    case crossing
    case bump
    case greenLight
    case trafficMoving
    case tooClose

    var id: Self { self }

    var title: String {
        switch self {
        case .overLimit: "Over the speed limit"
        case .camera: "Speed and red-light cameras"
        case .crossing: "Rail crossings"
        case .bump: "Speed bumps"
        case .greenLight: "Light turned green"
        case .trafficMoving: "Traffic ahead is moving"
        case .tooClose: "Too close to the car ahead"
        }
    }

    var symbol: String {
        switch self {
        case .overLimit: "speedometer"
        case .camera: "camera.fill"
        case .crossing: "tram.fill"
        case .bump: "road.lanes"
        case .greenLight: "arrow.up.circle.fill"
        case .trafficMoving, .tooClose: "car.2.fill"
        }
    }

    var usualStyle: AlertStyle {
        switch self {
        case .camera, .crossing: .voice
        case .overLimit, .bump, .greenLight, .trafficMoving: .tone
        // Camera distances are rough, so this one has to be asked for.
        case .tooClose: .off
        }
    }

    var chime: Chime {
        switch self {
        case .overLimit, .tooClose: .warning
        case .camera, .crossing: .attention
        case .bump: .soft
        case .greenLight, .trafficMoving: .go
        }
    }

    static let onTheMap: [Self] = [.camera, .crossing, .bump]
    static let fromTheCamera: [Self] = [.greenLight, .trafficMoving, .tooClose]
}

extension Preferences {
    func style(of kind: AlertKind) -> AlertStyle { alertStyles[kind.rawValue] ?? kind.usualStyle }

    mutating func setStyle(_ style: AlertStyle, of kind: AlertKind) { alertStyles[kind.rawValue] = style }
}
