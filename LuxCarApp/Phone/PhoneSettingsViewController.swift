import UIKit
import Intents
import IntentsUI

final class PhoneSettingsViewController: UIViewController, INUIAddVoiceShortcutViewControllerDelegate {
    private let scrollView = UIScrollView()
    private let stack = UIStackView()

    private let assistantNameField = UITextField()
    private let voiceStyleSegment = UISegmentedControl(items: ["Nữ miền Bắc AI (Hot)", "Giọng iOS mặc định"])
    private let geminiKeyField = UITextField()
    private let iptvField = UITextField()
    private let webField = UITextField()
    private let speedSegment = UISegmentedControl(items: ["50", "60", "80", "100", "120"])
    private let topModuleSegment = UISegmentedControl(items: ["VietMap (52/48)", "YouTube (16:9)", "G-Maps (58/42)"])
    private let orderSummaryLabel = UILabel()
    private let statusLabel = UILabel()
    private let previewVoice = VoiceAssistantManager()

    private let speedOptions = [50, 60, 80, 100, 120]
    private let topOptions: [DashboardModule] = [.vietmap, .youtube, .googleMaps]
    private var draftArrangement: DashboardArrangement = LuxCarSettings.shared.arrangement

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "LuxCar v2.2 · Cài đặt"
        view.backgroundColor = .systemGroupedBackground
        setupUI()
        loadCurrentSettings()
    }

    private func setupUI() {
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        stack.axis = .vertical
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false

        view.addSubview(scrollView)
        scrollView.addSubview(stack)

        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            stack.topAnchor.constraint(equalTo: scrollView.topAnchor, constant: 16),
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            stack.bottomAnchor.constraint(equalTo: scrollView.bottomAnchor, constant: -24)
        ])

        addSectionLabel("Ô TRÊN mặc định (tự cân tỉ lệ theo ứng dụng)")
        topModuleSegment.addTarget(self, action: #selector(topModuleChanged), for: .valueChanged)
        stack.addArrangedSubview(topModuleSegment)

        orderSummaryLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        orderSummaryLabel.textColor = .label
        orderSummaryLabel.textAlignment = .center
        orderSummaryLabel.numberOfLines = 2
        stack.addArrangedSubview(orderSummaryLabel)

        let swapBtn = makeActionButton("⇄ Đảo vị trí 2 ô dưới (Trái ↔ Phải)", color: .systemTeal, action: #selector(swapBottomDraft))
        stack.addArrangedSubview(swapBtn)

        addSectionLabel("Tên gọi Trợ lý AI (Ví dụ: Hey Mây / Hey Linh / Hey Javiz)")
        configureField(assistantNameField, placeholder: "Nhập tên trợ lý tự đặt (mặc định: Javiz)", secure: false)
        stack.addArrangedSubview(assistantNameField)

        addSectionLabel("Giọng đọc Trợ lý AI")
        stack.addArrangedSubview(voiceStyleSegment)

        let testVoiceBtn = makeActionButton("🔊 Nghe thử giọng Nữ miền Bắc AI", color: .systemPink, action: #selector(testVoiceTapped))
        stack.addArrangedSubview(testVoiceBtn)

        addSectionLabel("Gemini API Key (cho Mic vô-lăng AI & Giọng nữ Bắc)")
        configureField(geminiKeyField, placeholder: "Dán API Key AIzaSy... từ Google AI Studio", secure: false)
        stack.addArrangedSubview(geminiKeyField)

        let pasteKeyBtn = makeActionButton("📋 Dán nhanh API Key từ bộ nhớ tạm", color: .systemGray, action: #selector(pasteGeminiKeyTapped))
        stack.addArrangedSubview(pasteKeyBtn)

        addSectionLabel("Link danh sách kênh IPTV (.m3u)")
        configureField(iptvField, placeholder: "https://.../playlist.m3u", secure: false)
        stack.addArrangedSubview(iptvField)

        addSectionLabel("Trang web mặc định (nút Web)")
        configureField(webField, placeholder: "https://m.youtube.com", secure: false)
        stack.addArrangedSubview(webField)

        addSectionLabel("Mốc cảnh báo tốc độ mặc định (km/h)")
        stack.addArrangedSubview(speedSegment)

        let saveBtn = makeActionButton("Lưu cài đặt", color: .systemBlue, action: #selector(saveTapped))
        let siriBtn = makeActionButton("Gắn Mic vô-lăng (Siri Shortcuts AI)", color: .systemGreen, action: #selector(addSiriTapped))
        let previewBtn = makeActionButton("Mở giao diện 3 ô (App Gốc + Mic AI)", color: .systemIndigo, action: #selector(previewTapped))
        let openMapsRow = UIStackView(arrangedSubviews: [
            makeActionButton("🗺 Mở G-Maps gốc", color: .systemBlue, action: #selector(openGoogleMapsTapped)),
            makeActionButton("🚨 Mở VietMap gốc", color: .systemTeal, action: #selector(openVietMapTapped))
        ])
        openMapsRow.axis = .horizontal
        openMapsRow.spacing = 8
        openMapsRow.distribution = .fillEqually
        let logBtn = makeActionButton("📋 Xem / Copy Log lỗi (Debug)", color: .systemOrange, action: #selector(showLogTapped))

        [saveBtn, siriBtn, previewBtn, openMapsRow, logBtn].forEach { stack.addArrangedSubview($0) }

        statusLabel.font = .systemFont(ofSize: 13)
        statusLabel.textColor = .secondaryLabel
        statusLabel.numberOfLines = 0
        statusLabel.textAlignment = .center
        stack.addArrangedSubview(statusLabel)
    }

    private func addSectionLabel(_ text: String) {
        let lbl = UILabel()
        lbl.text = text
        lbl.font = .systemFont(ofSize: 13, weight: .semibold)
        lbl.textColor = .secondaryLabel
        stack.addArrangedSubview(lbl)
    }

    private func configureField(_ field: UITextField, placeholder: String, secure: Bool) {
        field.placeholder = placeholder
        field.isSecureTextEntry = secure
        field.borderStyle = .roundedRect
        field.autocapitalizationType = .none
        field.autocorrectionType = .no
        field.heightAnchor.constraint(equalToConstant: 42).isActive = true
    }

    private func makeActionButton(_ title: String, color: UIColor, action: Selector) -> UIButton {
        let btn = UIButton(type: .system)
        btn.setTitle(title, for: .normal)
        btn.setTitleColor(.white, for: .normal)
        btn.titleLabel?.font = .systemFont(ofSize: 15, weight: .bold)
        btn.backgroundColor = color
        btn.layer.cornerRadius = 10
        btn.heightAnchor.constraint(equalToConstant: 44).isActive = true
        btn.addTarget(self, action: action, for: .touchUpInside)
        return btn
    }

    private func loadCurrentSettings() {
        let s = LuxCarSettings.shared
        draftArrangement = s.arrangement
        assistantNameField.text = s.assistantName
        voiceStyleSegment.selectedSegmentIndex = s.useNorthernFemaleVoice ? 0 : 1
        geminiKeyField.text = s.geminiAPIKey
        iptvField.text = s.iptvPlaylistURL
        webField.text = s.defaultWebURL
        speedSegment.selectedSegmentIndex = speedOptions.firstIndex(of: s.speedLimitKmh) ?? 1
        topModuleSegment.selectedSegmentIndex = topOptions.firstIndex(of: draftArrangement.top) ?? 0
        refreshOrderSummary()
    }

    private func refreshOrderSummary() {
        orderSummaryLabel.text = "Trên: \(draftArrangement.top.displayName) (\(draftArrangement.top.topRatioDescription))\nDưới: \(draftArrangement.bottomLeft.shortName) (Trái)  |  \(draftArrangement.bottomRight.shortName) (Phải)"
    }

    @objc private func topModuleChanged() {
        guard topModuleSegment.selectedSegmentIndex >= 0 else { return }
        draftArrangement.promoteToTop(topOptions[topModuleSegment.selectedSegmentIndex])
        refreshOrderSummary()
    }

    @objc private func swapBottomDraft() {
        draftArrangement.swapBottom()
        refreshOrderSummary()
    }

    @objc private func pasteGeminiKeyTapped() {
        if let pasted = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines), !pasted.isEmpty {
            geminiKeyField.text = pasted
            LuxCarSettings.shared.geminiAPIKey = pasted
            let preview = pasted.count > 10 ? "\(pasted.prefix(6))...\(pasted.suffix(4))" : pasted
            statusLabel.text = "✓ Đã dán & lưu Gemini API Key (\(preview))!"
        } else {
            statusLabel.text = "Bộ nhớ tạm đang trống — hãy Copy mã AIzaSy... trước rồi bấm lại."
        }
    }

    @objc private func saveTapped() {
        view.endEditing(true)
        let s = LuxCarSettings.shared
        s.arrangement = draftArrangement
        s.assistantName = assistantNameField.text ?? "Javiz"
        s.useNorthernFemaleVoice = (voiceStyleSegment.selectedSegmentIndex == 0)
        s.geminiAPIKey = geminiKeyField.text ?? ""
        s.iptvPlaylistURL = iptvField.text ?? ""
        s.defaultWebURL = (webField.text?.isEmpty == false) ? (webField.text ?? "https://m.youtube.com") : "https://m.youtube.com"
        if speedSegment.selectedSegmentIndex >= 0 {
            s.speedLimitKmh = speedOptions[speedSegment.selectedSegmentIndex]
        }
        let savedKey = s.geminiAPIKey
        let keyNote = savedKey.isEmpty ? "Chưa nhập API Key" : "Đã lưu Key (\(savedKey.prefix(6))...\(savedKey.suffix(4)))"
        statusLabel.text = "✓ Đã lưu! Gọi: \"Hey \(s.assistantName)\" · \(keyNote)"
    }

    @objc private func testVoiceTapped() {
        saveTapped()
        let name = LuxCarSettings.shared.assistantName
        statusLabel.text = "🔊 Đang phát thử giọng Nữ miền Bắc (\(name))..."
        previewVoice.speak("Chào anh Phương, em là \(name), trợ lý lái xe VinFast Lux A. Anh gọi Hey \(name) bất cứ lúc nào cần em hỗ trợ nhé!", resumeMediaWhenDone: true)
    }

    @objc private func openGoogleMapsTapped() {
        if let url = URL(string: "comgooglemaps://") {
            UIApplication.shared.open(url, options: [:], completionHandler: nil)
        }
    }

    @objc private func openVietMapTapped() {
        if let url = URL(string: "vietmaplive://") {
            UIApplication.shared.open(url, options: [:], completionHandler: nil)
        }
    }

    @objc private func addSiriTapped() {
        let shortcut = VoiceAssistantManager.makeSiriVoiceShortcut()
        let vc = INUIAddVoiceShortcutViewController(shortcut: shortcut)
        vc.delegate = self
        present(vc, animated: true)
    }

    @objc private func previewTapped() {
        saveTapped()
        let previewVC = SplitDashboardViewController()
        previewVC.modalPresentationStyle = .fullScreen
        let nav = UINavigationController(rootViewController: previewVC)
        previewVC.navigationItem.leftBarButtonItem = UIBarButtonItem(
            title: "Đóng",
            style: .done,
            target: self,
            action: #selector(dismissPreview)
        )
        present(nav, animated: true)
    }

    @objc private func showLogTapped() {
        let content = LuxCarLogger.shared.readAll()
        let alert = UIAlertController(title: "Log lỗi LuxCar", message: String(content.suffix(2500)), preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "📋 Copy toàn bộ Log", style: .default) { _ in
            UIPasteboard.general.string = content
            self.statusLabel.text = "✓ Đã copy toàn bộ Log vào bộ nhớ tạm!"
        })
        alert.addAction(UIAlertAction(title: "Xóa Log", style: .destructive) { _ in
            LuxCarLogger.shared.clear()
            self.statusLabel.text = "Đã xóa log cũ."
        })
        alert.addAction(UIAlertAction(title: "Đóng", style: .cancel))
        present(alert, animated: true)
    }

    @objc private func dismissPreview() {
        dismiss(animated: true)
    }

    func addVoiceShortcutViewController(_ controller: INUIAddVoiceShortcutViewController, didFinishWith voiceShortcut: INVoiceShortcut?, error: Error?) {
        controller.dismiss(animated: true)
        if let err = error {
            statusLabel.text = "Lỗi Siri Shortcut: \(err.localizedDescription)"
        } else {
            statusLabel.text = "✓ Đã gắn phím tắt giọng nói AI vào Siri vô-lăng!"
        }
    }

    func addVoiceShortcutViewControllerDidCancel(_ controller: INUIAddVoiceShortcutViewController) {
        controller.dismiss(animated: true)
    }
}
