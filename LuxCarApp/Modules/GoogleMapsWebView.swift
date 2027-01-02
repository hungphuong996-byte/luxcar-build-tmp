import UIKit

/// Native Google Maps launcher & quick-route card (replaces heavy WKWebView with 100% native Google Maps app)
final class GoogleMapsWebView: UIView {
    private let headerLabel = UILabel()
    private let subtitleLabel = UILabel()
    private let openNativeButton = UIButton(type: .system)
    private let quickGasButton = UIButton(type: .system)
    private let quickParkingButton = UIButton(type: .system)

    private var lastDestination: String = ""

    override init(frame: CGRect) {
        super.init(frame: frame)
        setupUI()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupUI() {
        backgroundColor = UIColor(red: 0.06, green: 0.11, blue: 0.20, alpha: 1.0)
        layer.cornerRadius = 12
        clipsToBounds = true

        headerLabel.text = "🗺 Google Maps (Bản gốc)"
        headerLabel.textColor = .white
        headerLabel.font = .systemFont(ofSize: 15, weight: .bold)
        headerLabel.textAlignment = .center
        headerLabel.translatesAutoresizingMaskIntoConstraints = false

        subtitleLabel.text = "Chạm để mở app Google Maps gốc\nhoặc ra lệnh \"Dẫn đường đến...\""
        subtitleLabel.textColor = UIColor(white: 0.76, alpha: 1.0)
        subtitleLabel.font = .systemFont(ofSize: 12, weight: .medium)
        subtitleLabel.textAlignment = .center
        subtitleLabel.numberOfLines = 2
        subtitleLabel.translatesAutoresizingMaskIntoConstraints = false

        openNativeButton.setTitle("🚗 Mở Google Maps gốc", for: .normal)
        openNativeButton.setTitleColor(.white, for: .normal)
        openNativeButton.titleLabel?.font = .systemFont(ofSize: 14, weight: .bold)
        openNativeButton.backgroundColor = UIColor(red: 0.11, green: 0.43, blue: 0.92, alpha: 1.0)
        openNativeButton.layer.cornerRadius = 10
        openNativeButton.addTarget(self, action: #selector(openNativeGoogleMaps), for: .touchUpInside)
        openNativeButton.translatesAutoresizingMaskIntoConstraints = false

        configureQuickButton(quickGasButton, title: "⛽ Trạm xăng", action: #selector(searchGasStation))
        configureQuickButton(quickParkingButton, title: "🅿 Bãi đỗ xe", action: #selector(searchParking))

        let quickRow = UIStackView(arrangedSubviews: [quickGasButton, quickParkingButton])
        quickRow.axis = .horizontal
        quickRow.spacing = 6
        quickRow.distribution = .fillEqually
        quickRow.translatesAutoresizingMaskIntoConstraints = false

        let centerStack = UIStackView(arrangedSubviews: [headerLabel, subtitleLabel, openNativeButton, quickRow])
        centerStack.axis = .vertical
        centerStack.spacing = 8
        centerStack.alignment = .fill
        centerStack.translatesAutoresizingMaskIntoConstraints = false

        addSubview(centerStack)

        NSLayoutConstraint.activate([
            centerStack.centerYAnchor.constraint(equalTo: centerYAnchor, constant: 6),
            centerStack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            centerStack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),

            openNativeButton.heightAnchor.constraint(equalToConstant: 40),
            quickRow.heightAnchor.constraint(equalToConstant: 32)
        ])
    }

    private func configureQuickButton(_ btn: UIButton, title: String, action: Selector) {
        btn.setTitle(title, for: .normal)
        btn.setTitleColor(.white, for: .normal)
        btn.titleLabel?.font = .systemFont(ofSize: 12, weight: .semibold)
        btn.backgroundColor = UIColor(white: 0.16, alpha: 0.95)
        btn.layer.cornerRadius = 8
        btn.addTarget(self, action: action, for: .touchUpInside)
    }

    func openHomeMap() {
        openNativeGoogleMaps()
    }

    func searchRoute(to destination: String) {
        lastDestination = destination
        subtitleLabel.text = "Đang dẫn đường (G-Maps gốc):\n\(destination)"
        let encoded = destination.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? destination
        let scheme = "comgooglemaps://?daddr=\(encoded)&directionsmode=driving"
        openURLString(scheme)
    }

    @objc private func openNativeGoogleMaps() {
        let encoded = lastDestination.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        let scheme = encoded.isEmpty
            ? "comgooglemaps://"
            : "comgooglemaps://?daddr=\(encoded)&directionsmode=driving"
        openURLString(scheme)
    }

    @objc private func searchGasStation() {
        openURLString("comgooglemaps://?q=tram+xang")
    }

    @objc private func searchParking() {
        openURLString("comgooglemaps://?q=bai+do+xe")
    }

    private func openURLString(_ urlStr: String) {
        guard let url = URL(string: urlStr) else { return }
        LuxCarLogger.shared.log("GMAPS", "Opening native Google Maps: \(urlStr)")
        UIApplication.shared.open(url, options: [:]) { success in
            if !success {
                LuxCarLogger.shared.log("GMAPS", "Failed to open \(urlStr)")
            }
        }
    }

    func pauseAndFreeMemory() {
        // No WebView memory to free
    }
}
