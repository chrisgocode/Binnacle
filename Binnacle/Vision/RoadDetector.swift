import CoreML
import Vision

/// Finds cars, people and traffic lights in a picture with the bundled YOLOv9-S model. It takes 896 × 512 pictures,
/// nearly the camera's own shape.
final class RoadDetector: @unchecked Sendable {
    private let request: VNCoreMLRequest

    init() throws {
        guard let url = Bundle.main.url(forResource: "RoadObjects", withExtension: "mlmodelc") else {
            throw CocoaError(.fileNoSuchFile)
        }
        let configuration = MLModelConfiguration()
        #if targetEnvironment(simulator)
            configuration.computeUnits = .cpuOnly
        #endif
        let model = try MLModel(contentsOf: url, configuration: configuration)
        request = VNCoreMLRequest(model: try VNCoreMLModel(for: model))
    }

    /// The whole picture. An upright one is looked at twice: once whole, and once more closely at the band in the
    /// middle, where the road is. Whole, it only fills a third of the model's wide input.
    func detect(_ handler: VNImageRequestHandler, verticalFOV: Double, aspect: Double) -> [Sighting] {
        let isUpright = aspect < 1
        // Two looks find more but are also wrong more often, so upright pictures need a higher score.
        let threshold: Float = isUpright ? 0.42 : 0.35
        var objects = look(handler, in: .init(x: 0, y: 0, width: 1, height: 1), above: threshold, isUpright: isUpright)
        if isUpright {
            let band = CGRect(x: 0, y: (1 - aspect) / 2, width: 1, height: aspect)
            objects = Self.merge(objects, look(handler, in: band, above: threshold, isUpright: isUpright))
        }
        return objects.map { object in
            let position = Sighting.locate(
                box: object.box,
                height: object.realHeight,
                verticalFOV: verticalFOV,
                aspect: aspect
            )
            return .init(
                id: 0,
                kind: object.kind,
                ahead: position.ahead,
                side: position.side,
                box: object.box,
                confidence: object.confidence
            )
        }
    }

    struct Found {
        var kind: Sighting.Kind
        var realHeight: Double
        var box: CGRect
        var confidence: Double
    }

    /// Looks at one part of the picture. Both the part and the boxes have their origin at the top left.
    private func look(_ handler: VNImageRequestHandler, in part: CGRect, above threshold: Float, isUpright: Bool)
        -> [Found]
    {
        // Squeezing a narrow part into the wide model would ruin it, so that one gets empty sides instead.
        request.imageCropAndScaleOption = isUpright ? .scaleFit : .scaleFill
        request.regionOfInterest = .init(x: part.minX, y: 1 - part.maxY, width: part.width, height: part.height)
        try? handler.perform([request])
        let objects = request.results as? [VNRecognizedObjectObservation] ?? []
        return objects.compactMap { object in
            guard let label = object.labels.first, label.confidence > threshold,
                let type = Sighting.labels[label.identifier.lowercased()]
            else { return nil }
            // Vision puts the origin at the bottom left, and measures within the part.
            let bounds = object.boundingBox
            let box = CGRect(
                x: part.minX + bounds.minX * part.width,
                y: part.minY + (1 - bounds.maxY) * part.height,
                width: bounds.width * part.width,
                height: bounds.height * part.height
            )
            // The band's edge may have cut this one short. The look at the whole picture has all of it.
            let isCut = part.height < 1 && (box.minY < part.minY + 0.005 || box.maxY > part.maxY - 0.005)
            if isCut { return nil }
            return .init(kind: type.kind, realHeight: type.height, box: box, confidence: Double(label.confidence))
        }
    }

    /// Keeps the surer of two boxes around the same thing.
    static func merge(_ first: [Found], _ second: [Found]) -> [Found] {
        (first + second).sorted { $0.confidence > $1.confidence }.reduce(into: []) { kept, new in
            let isKnown = kept.contains { $0.kind == new.kind && SightingTracker.overlap($0.box, new.box) > 0.5 }
            if !isKnown { kept.append(new) }
        }
    }
}
