import UIKit
import MapKit
import CoreLocation

final class NavigationSpeedView: UIView, MKMapViewDelegate, CLLocationManagerDelegate {
    private let mapView = MKMapView()
    private let locationManager = CLLocationManager()
    private let speedFilter = SpeedFilter()

    private let speedCard = UIView()
    private let speedValueLabel = UILabel()
    private let speedLimitButton = UIButton(type: .system)
    private let routeInfoLabel = UILabel()
    private let recenterButton = UIButton(type: .system)
    private let openVietMapButton = UIButton(type: .system)

    private let limitPresets = [50, 60, 70, 80, 90, 100, 120]

    override init(frame: CGRect) {
        super.init(frame: frame)
        setupUI()
        setupLocation()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupUI() {
        backgroundColor = .black

        mapView.delegate = self
        mapView.showsUserLocation = true
        mapView.showsCompass = true
        mapView.showsTraffic = true
        mapView.userTrackingMode = .followWithHeading
        mapView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(mapView)

        speedCard.backgroundColor = UIColor(red: 0.06, green: 0.08, blue: 0.12, alpha: 0.92)
        speedCard.layer.cornerRadius = 16
        speedCard.layer.borderWidth = 2.5
        speedCard.layer.borderColor = UIColor(red: 0.2, green: 0.78, blue: 0.95, alpha: 1.0).cgColor
        speedCard.translatesAutoresizingMaskIntoConstraints = false
        addSubview(speedCard)

        speedValueLabel.text = "0"
        speedValueLabel.textColor = .white
        speedValueLabel.font = .monospacedDigitSystemFont(ofSize: 32, weight: .heavy)
        speedValueLabel.textAlignment = .center
        speedValueLabel.translatesAutoresizingMaskIntoConstraints = false

        let unitLabel = UILabel()
        unitLabel.text = "km/h"
        unitLabel.textColor = UIColor(white: 0.75, alpha: 1.0)
        unitLabel.font = .systemFont(ofSize: 11, weight: .semibold)
        unitLabel.textAlignment = .center
        unitLabel.translatesAutoresizingMaskIntoConstraints = false

        speedLimitButton.backgroundColor = .white
        speedLimitButton.setTitleColor(.black, for: .normal)
        speedLimitButton.titleLabel?.font = .monospacedDigitSystemFont(ofSize: 14, weight: .bold)
        speedLimitButton.layer.cornerRadius = 18
        speedLimitButton.layer.borderWidth = 3.5
        speedLimitButton.layer.borderColor = UIColor(red: 0.86, green: 0.12, blue: 0.14, alpha: 1.0).cgColor
        speedLimitButton.addTarget(self, action: #selector(cycleSpeedLimit), for: .touchUpInside)
        speedLimitButton.translatesAutoresizingMaskIntoConstraints = false

        speedCard.addSubview(speedValueLabel)
        speedCard.addSubview(unitLabel)
        speedCard.addSubview(speedLimitButton)

        routeInfoLabel.backgroundColor = UIColor(white: 0.08, alpha: 0.88)
        routeInfoLabel.textColor = .white
        routeInfoLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        routeInfoLabel.textAlignment = .center
        routeInfoLabel.layer.cornerRadius = 10
        routeInfoLabel.clipsToBounds = true
        routeInfoLabel.isHidden = true
        routeInfoLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(routeInfoLabel)

        recenterButton.setTitle("◎ Định vị", for: .normal)
        recenterButton.setTitleColor(.white, for: .normal)
        recenterButton.titleLabel?.font = .systemFont(ofSize: 12, weight: .bold)
        recenterButton.backgroundColor = UIColor(white: 0.12, alpha: 0.9)
        recenterButton.layer.cornerRadius = 10
        recenterButton.addTarget(self, action: #selector(recenterMap), for: .touchUpInside)
        recenterButton.translatesAutoresizingMaskIntoConstraints = false
        addSubview(recenterButton)

        openVietMapButton.setTitle("🚨 Mở VIETMAP LIVE gốc", for: .normal)
        openVietMapButton.setTitleColor(.white, for: .normal)
        openVietMapButton.titleLabel?.font = .systemFont(ofSize: 12, weight: .bold)
        openVietMapButton.backgroundColor = UIColor(red: 0.05, green: 0.56, blue: 0.72, alpha: 0.95)
        openVietMapButton.layer.cornerRadius = 10
        openVietMapButton.addTarget(self, action: #selector(openNativeVietMapLive), for: .touchUpInside)
        openVietMapButton.translatesAutoresizingMaskIntoConstraints = false
        addSubview(openVietMapButton)

        NSLayoutConstraint.activate([
            mapView.topAnchor.constraint(equalTo: topAnchor),
            mapView.leadingAnchor.constraint(equalTo: leadingAnchor),
            mapView.trailingAnchor.constraint(equalTo: trailingAnchor),
            mapView.bottomAnchor.constraint(equalTo: bottomAnchor),

            speedCard.topAnchor.constraint(equalTo: topAnchor, constant: 36),
            speedCard.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            speedCard.widthAnchor.constraint(equalToConstant: 82),
            speedCard.heightAnchor.constraint(equalToConstant: 102),

            speedValueLabel.topAnchor.constraint(equalTo: speedCard.topAnchor, constant: 6),
            speedValueLabel.leadingAnchor.constraint(equalTo: speedCard.leadingAnchor, constant: 4),
            speedValueLabel.trailingAnchor.constraint(equalTo: speedCard.trailingAnchor, constant: -4),

            unitLabel.topAnchor.constraint(equalTo: speedValueLabel.bottomAnchor, constant: -2),
            unitLabel.centerXAnchor.constraint(equalTo: speedCard.centerXAnchor),

            speedLimitButton.bottomAnchor.constraint(equalTo: speedCard.bottomAnchor, constant: -6),
            speedLimitButton.centerXAnchor.constraint(equalTo: speedCard.centerXAnchor),
            speedLimitButton.widthAnchor.constraint(equalToConstant: 36),
            speedLimitButton.heightAnchor.constraint(equalToConstant: 36),

            routeInfoLabel.topAnchor.constraint(equalTo: topAnchor, constant: 10),
            routeInfoLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            routeInfoLabel.trailingAnchor.constraint(lessThanOrEqualTo: speedCard.leadingAnchor, constant: -8),
            routeInfoLabel.heightAnchor.constraint(equalToConstant: 34),

            recenterButton.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -10),
            recenterButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            recenterButton.widthAnchor.constraint(equalToConstant: 86),
            recenterButton.heightAnchor.constraint(equalToConstant: 34),

            openVietMapButton.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -10),
            openVietMapButton.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            openVietMapButton.widthAnchor.constraint(equalToConstant: 168),
            openVietMapButton.heightAnchor.constraint(equalToConstant: 34)
        ])

        refreshSpeedLimitBadge()
    }

    private func setupLocation() {
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        if locationManager.authorizationStatus == .notDetermined {
            locationManager.requestWhenInUseAuthorization()
        }
        locationManager.startUpdatingLocation()
    }

    func refreshSpeedLimitBadge() {
        let limit = LuxCarSettings.shared.speedLimitKmh
        speedLimitButton.setTitle("\(limit)", for: .normal)
        updateSpeedVisuals(kmh: speedFilter.displayedKmh)
    }

    @objc private func cycleSpeedLimit() {
        let current = LuxCarSettings.shared.speedLimitKmh
        let idx = limitPresets.firstIndex(of: current) ?? 0
        LuxCarSettings.shared.speedLimitKmh = limitPresets[(idx + 1) % limitPresets.count]
        refreshSpeedLimitBadge()
    }

    @objc private func recenterMap() {
        mapView.setUserTrackingMode(.followWithHeading, animated: true)
    }

    @objc private func openNativeVietMapLive() {
        let schemes = ["vietmaplive://", "vietmap://"]
        for scheme in schemes {
            if let url = URL(string: scheme), UIApplication.shared.canOpenURL(url) {
                LuxCarLogger.shared.log("VIETMAP", "Opening native VietMap Live: \(scheme)")
                UIApplication.shared.open(url, options: [:], completionHandler: nil)
                return
            }
        }
        // Try direct open even if canOpenURL was restricted
        if let url = URL(string: "vietmaplive://") {
            LuxCarLogger.shared.log("VIETMAP", "Direct opening vietmaplive://")
            UIApplication.shared.open(url, options: [:], completionHandler: nil)
        }
    }

    func searchAndRoute(to destination: String, completion: @escaping (String) -> Void) {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = destination
        request.region = mapView.region

        MKLocalSearch(request: request).start { [weak self] response, error in
            DispatchQueue.main.async {
                guard let self = self else { return }
                guard error == nil, let item = response?.mapItems.first else {
                    completion("Không tìm thấy địa điểm \(destination)")
                    return
                }
                self.calculateRoute(to: item, label: item.name ?? destination, completion: completion)
            }
        }
    }

    private func calculateRoute(to destinationItem: MKMapItem, label: String, completion: @escaping (String) -> Void) {
        let req = MKDirections.Request()
        req.source = MKMapItem.forCurrentLocation()
        req.destination = destinationItem
        req.transportType = .automobile

        MKDirections(request: req).calculate { [weak self] response, _ in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.mapView.removeOverlays(self.mapView.overlays)
                if let route = response?.routes.first {
                    self.mapView.addOverlay(route.polyline)
                    self.mapView.setVisibleMapRect(
                        route.polyline.boundingMapRect,
                        edgePadding: UIEdgeInsets(top: 40, left: 30, bottom: 40, right: 110),
                        animated: true
                    )
                    let km = String(format: "%.1f km", route.distance / 1000.0)
                    let mins = Int(ceil(route.expectedTravelTime / 60.0))
                    let summary = "  \(label) • \(km) (\(mins) phút)  "
                    self.routeInfoLabel.text = summary
                    self.routeInfoLabel.isHidden = false
                    completion("Đã dẫn đường đến \(label), cách \(km), khoảng \(mins) phút.")
                } else {
                    completion("Đã định vị \(label) nhưng chưa tính được lộ trình.")
                }
            }
        }
    }

    private func updateSpeedVisuals(kmh: Int) {
        speedValueLabel.text = "\(kmh)"
        let overspeed = speedFilter.isOverspeed(limitKmh: LuxCarSettings.shared.speedLimitKmh)
        if overspeed {
            speedCard.layer.borderColor = UIColor(red: 1.0, green: 0.2, blue: 0.2, alpha: 1.0).cgColor
            speedValueLabel.textColor = UIColor(red: 1.0, green: 0.35, blue: 0.3, alpha: 1.0)
        } else {
            speedCard.layer.borderColor = UIColor(red: 0.2, green: 0.78, blue: 0.95, alpha: 1.0).cgColor
            speedValueLabel.textColor = .white
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let latest = locations.last else { return }
        let kmh = speedFilter.ingest(speedMetersPerSecond: latest.speed, horizontalAccuracy: latest.horizontalAccuracy)
        DispatchQueue.main.async {
            self.updateSpeedVisuals(kmh: kmh)
        }
    }

    func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
        if let polyline = overlay as? MKPolyline {
            let renderer = MKPolylineRenderer(polyline: polyline)
            renderer.strokeColor = UIColor.systemBlue
            renderer.lineWidth = 6
            return renderer
        }
        return MKOverlayRenderer(overlay: overlay)
    }
}
