import SceneKit

/// Stitches a grid of points into a smooth surface.
enum CarMesh {
    typealias Point = SIMD3<Double>

    /// - Parameters:
    ///   - grid: Rows of equal length.
    ///   - wraps: The last column repeats the first, as in a ring.
    ///   - inside: A point the surface encloses, used to face normals outwards.
    ///   - texture: Where in the picture each point falls, given its position, row and column.
    static func surface(
        _ grid: [[Point]],
        wraps: Bool = false,
        inside: Point,
        texture: (Point, Int, Int) -> CGPoint
    ) -> SCNGeometry {
        let rows = grid.count
        let columns = grid[0].count
        var positions: [SCNVector3] = []
        var normals: [SCNVector3] = []
        var textureCoordinates: [CGPoint] = []
        for row in 0..<rows {
            for column in 0..<columns {
                let point = grid[row][column]
                let normal = outwardNormal(of: grid, row: row, column: column, wraps: wraps, inside: inside)
                positions.append(.init(point.x, point.y, point.z))
                normals.append(.init(normal.x, normal.y, normal.z))
                textureCoordinates.append(texture(point, row, column))
            }
        }

        // Two-sided materials flip the light on a triangle whose corners run clockwise seen from outside.
        func facesOut(_ square: [Int32]) -> Bool {
            let (a, b, c) = (positions[Int(square[0])], positions[Int(square[1])], positions[Int(square[5])])
            let (d, e) = (simd_float3(b) - simd_float3(a), simd_float3(c) - simd_float3(a))
            return simd_dot(simd_cross(d, e), simd_float3(normals[Int(square[0])])) >= 0
        }

        var triangles: [Int32] = []
        for row in 0..<rows - 1 {
            for column in 0..<columns - 1 {
                let corner = Int32(row * columns + column)
                let across = corner + 1
                let down = corner + Int32(columns)
                let square = [corner, down, across, across, down, down + 1]
                triangles += facesOut(square) ? square : square.reversed()
            }
        }
        return SCNGeometry(
            sources: [
                .init(vertices: positions), .init(normals: normals), .init(textureCoordinates: textureCoordinates),
            ],
            elements: [.init(indices: triangles, primitiveType: .triangles)]
        )
    }

    /// Perpendicular to the lines through the neighbouring points.
    private static func outwardNormal(
        of grid: [[Point]],
        row: Int,
        column: Int,
        wraps: Bool,
        inside: Point
    ) -> Point {
        let lastRow = grid.count - 1
        let lastColumn = grid[row].count - 1
        let along = grid[min(lastRow, row + 1)][column] - grid[max(0, row - 1)][column]
        let across =
            wraps
            ? grid[row][(column + 1) % lastColumn] - grid[row][(column - 1 + lastColumn) % lastColumn]
            : grid[row][min(lastColumn, column + 1)] - grid[row][max(0, column - 1)]

        var normal = Point(
            along.y * across.z - along.z * across.y,
            along.z * across.x - along.x * across.z,
            along.x * across.y - along.y * across.x
        )
        let length = (normal * normal).sum().squareRoot()
        normal = length > 1e-12 ? normal / length : Point(0, 1, 0)

        let point = grid[row][column]
        let outward = point - inside * Point(point.x == 0 ? 0 : 1, 1, 1)
        return (normal * outward).sum() < 0 ? -normal : normal
    }
}
