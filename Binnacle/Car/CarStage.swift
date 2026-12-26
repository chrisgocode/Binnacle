import SwiftUI

/// The car on its stage. Parked: a studio you can spin. Driving: a chase view with road and traffic.
struct CarStage: UIViewRepresentable, Equatable {
    var style: BodyStyle
    var paint: String
    var night: Bool
    var driving = false
    /// m/s, and m/s² for the forces.
    var speed = 0.0
    var accel = 0.0
    var lateral = 0.0
    var sightings: [Sighting] = []
    /// Moves the parked camera closer.
    var zoom = 1.0

    func makeUIView(context: Context) -> CarStageView { CarStageView() }
    func updateUIView(_ view: CarStageView, context: Context) { view.show(self) }
    static func dismantleUIView(_ view: CarStageView, coordinator: ()) { view.stop() }
}
