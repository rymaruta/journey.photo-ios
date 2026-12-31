import MapKit

extension MKCoordinateRegion {
    /// 点の集まりから決めた枠（`MapFraming`）
    init(_ frame: MapFraming.Frame) {
        self.init(center: CLLocationCoordinate2D(latitude: frame.latitude, longitude: frame.longitude),
                  span: MKCoordinateSpan(latitudeDelta: frame.latitudeSpan, longitudeDelta: frame.longitudeSpan))
    }
}
