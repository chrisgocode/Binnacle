import SceneKit
import UIKit

/// Small renders of the car from every side, so the map marker is your actual car.
struct CarSprites {
    /// Where the car is seen from.
    enum Angle {
        /// Behind and above, for the tilted 3D map.
        case chase
        /// Straight above, for the flat 2D map.
        case overhead

        init(mapPitch: Double) { self = mapPitch < 20 ? .overhead : .chase }
    }

    static let count = 36
    private static let pixels = 216

    private let chase: [UIImage]
    private let overhead: [UIImage]

    func images(from angle: Angle) -> [UIImage] { angle == .overhead ? overhead : chase }

    /// In each set the first faces up the screen, and each next one is turned 10° clockwise. Drawn off the main thread,
    /// because all of them together take long enough to notice.
    static func render(_ style: BodyStyle, paint: String) async -> CarSprites {
        await Task.detached(priority: .userInitiated) { draw(style, paint: paint) }.value
    }

    private static func draw(_ style: BodyStyle, paint: String) -> CarSprites {
        let scene = SCNScene()
        scene.background.contents = UIColor.clear
        scene.lightingEnvironment.contents = CarArt.studio(night: false)
        scene.lightingEnvironment.intensity = 1.1
        let car = CarBuilder.build(style, paint: UIColor(hex: paint))
        scene.rootNode.addChildNode(car)

        let camera = SCNNode()
        camera.camera = SCNCamera()
        camera.camera?.fieldOfView = 24
        scene.rootNode.addChildNode(camera)

        let renderer = SCNRenderer(device: MTLCreateSystemDefaultDevice())
        renderer.scene = scene
        renderer.pointOfView = camera
        camera.position = .init(0, 9.6, 10.4)
        camera.look(at: .init(0, 0.45, 0))
        // The very first picture can come out black, before the shaders and reflections are ready. Throw it away.
        renderer.prepare(scene, shouldAbortBlock: nil)
        _ = renderer.snapshot(atTime: 0, with: .init(width: pixels, height: pixels), antialiasingMode: .none)
        let chase = turnaround(of: car, with: renderer)
        // As far away as before, so the car keeps its size.
        camera.position = .init(0, 14.3, 0)
        camera.eulerAngles = .init(-Float.pi / 2, 0, 0)
        return .init(chase: chase, overhead: turnaround(of: car, with: renderer))
    }

    private static func turnaround(of car: SCNNode, with renderer: SCNRenderer) -> [UIImage] {
        (0..<count).map { index in
            car.eulerAngles.y = -Float(index) * 2 * .pi / Float(count)
            SCNTransaction.flush()
            let picture = renderer.snapshot(
                atTime: 0,
                with: .init(width: pixels, height: pixels),
                antialiasingMode: .multisampling4X
            )
            return UIImage(cgImage: picture.cgImage!, scale: 3, orientation: .up)
        }
    }
}
