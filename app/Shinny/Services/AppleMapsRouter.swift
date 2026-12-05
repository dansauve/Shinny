import MapKit
import ShinnyKit

/// Drives for "Closest to home", measured by Apple Maps (an ETA request, lighter than a full
/// route). Only the two points go to Apple, as with any MapKit directions; nothing reaches the
/// developer, and `FeedStore` keeps the answers so each rink is asked once per Home.
struct AppleMapsRouter: DrivingRouter {
    func drivingMetres(from: Coordinate, to: Coordinate) async throws -> Double {
        let request = MKDirections.Request()
        request.source = MKMapItem(location: CLLocation(latitude: from.latitude, longitude: from.longitude), address: nil)
        request.destination = MKMapItem(location: CLLocation(latitude: to.latitude, longitude: to.longitude), address: nil)
        request.transportType = .automobile
        return try await MKDirections(request: request).calculateETA().distance
    }
}
