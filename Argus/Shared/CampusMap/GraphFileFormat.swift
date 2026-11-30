// GraphFileFormat.swift
//
// This file converts a map file on disk into a `CampusGraph` value. Argus accepts two formats. The
// first is its own internal JSON, which matches the Swift structs exactly and can be decoded directly
// with `JSONDecoder`. The second is GeoJSON, a standard format for geographic data that tools like
// QGIS and geojson.io can open and edit. In GeoJSON, nodes are stored as `Point` features and edges
// as `LineString` features, and coordinates are written as [longitude, latitude] pairs. The decoder
// below walks through each GeoJSON feature, rewrites it into the internal shape (named latitude and
// longitude fields), and then hands the result to the normal JSON decoder. This way both formats end
// up going through the same decoding and validation code.

import Foundation

/// Accept the internal JSON format and a GeoJSON FeatureCollection with the same documented attributes.
/// Geometry is standard GeoJSON; graph metadata is a foreign member named `campusGraph`.
enum GraphFileFormat {
    static func decode(_ data: Data) throws -> CampusGraph {
        // Parse the file as a loosely typed dictionary first to check what kind of file it is.
        // If it is not a GeoJSON FeatureCollection, decode it as the internal format directly.
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
            root["type"] as? String == "FeatureCollection"
        else {
            return try JSONDecoder().decode(CampusGraph.self, from: data)
        }
        // A GeoJSON map must carry the graph's metadata (id, version, sources...) under the extra
        // key `campusGraph`, plus the standard `features` array.
        guard var metadata = root["campusGraph"] as? [String: Any],
            let features = root["features"] as? [[String: Any]]
        else {
            throw GraphLoadError.invalid("GeoJSON needs campusGraph metadata and features.")
        }
        var nodes: [[String: Any]] = []
        var edges: [[String: Any]] = []
        for feature in features {
            // Each feature has `properties` (our attributes) and `geometry` (its shape).
            guard var properties = feature["properties"] as? [String: Any],
                let geometry = feature["geometry"] as? [String: Any]
            else {
                throw GraphLoadError.invalid("Every graph feature needs properties and geometry.")
            }
            if geometry["type"] as? String == "Point", let c = geometry["coordinates"] as? [Double], c.count == 2 {
                // A Point is a node. GeoJSON order is [longitude, latitude], so c[0] is longitude.
                properties["coordinate"] = ["longitude": c[0], "latitude": c[1]]
                nodes.append(properties)
            } else if geometry["type"] as? String == "LineString", let c = geometry["coordinates"] as? [[Double]],
                c.allSatisfy({ $0.count == 2 })
            {
                // A LineString is an edge: convert every [lon, lat] pair into a named coordinate.
                properties["geometry"] = c.map { ["longitude": $0[0], "latitude": $0[1]] }
                edges.append(properties)
            } else {
                // Polygons and other shapes have no meaning in a route graph, so reject them.
                throw GraphLoadError.invalid("Only Point nodes and LineString edges are supported in a route graph.")
            }
        }
        // Put the converted nodes and edges into the metadata dictionary, turn it back into JSON
        // bytes, and decode those bytes into the strongly typed `CampusGraph`.
        metadata["nodes"] = nodes
        metadata["edges"] = edges
        return try JSONDecoder().decode(CampusGraph.self, from: JSONSerialization.data(withJSONObject: metadata))
    }
}
