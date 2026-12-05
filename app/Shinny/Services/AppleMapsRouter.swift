import MapKit
import ShinnyKit

/// Drives for "Closest to home", measured by Apple Maps (an ETA request, lighter than a full
/// route). Only the two points and the departure time go to Apple, as with any MapKit
/// directions; nothing reaches the developer, and `FeedStore` keeps the answers so each rink is
/// asked once per Home.
///
/// The ETA's distance is that of the fastest route for `departing`. For now, a jam can make a
/// highway loop the fastest (10 km instead of 4.5); `FeedStore` asks for 3 a.m. instead.
struct AppleMapsRouter: DrivingRouter {
    func drivingMetres(from: Coordinate, to: Coordinate, departing: Date) async throws -> Double {
        let request = MKDirections.Request()
        request.source = MKMapItem(location: CLLocation(latitude: from.latitude, longitude: from.longitude), address: nil)
        request.destination = MKMapItem(location: CLLocation(latitude: to.latitude, longitude: to.longitude), address: nil)
        request.transportType = .automobile
        request.departureDate = departing
        return try await MKDirections(request: request).calculateETA().distance
    }
}
