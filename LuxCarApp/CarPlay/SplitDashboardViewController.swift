import UIKit

final class SplitDashboardViewController: UIViewController, VoiceAssistantDelegate {
    private enum MediaSource {
        case youtubeWeb
        case iptv
    }

    private let stageContainer = UIView()
    private let vietmapTile = UIView()
    private let youtubeTile = UIView()
    private let googleMapsTile = UIView()
    private let controlBar = UIStackView()
    private let statusBanner = UILabel()

    private let navSpeedView = NavigationSpeedView()
    private let webPlayer = MediaWebPlayerView()
    private let iptvPlayer = IPTVPlayerView()
    private let googleMapsView = GoogleMapsWebView()
    private let voiceAssistant = VoiceAssistantManager()
    private let siriOverlay = SiriStyleVoiceOverlayView()

    private var activeSource: MediaSource = .youtubeWeb
    private var arrangement: DashboardArrangement = LuxCarSettings.shared.arrangement
    private var expandedModule: DashboardModule?
    private var hasPausedMediaForVoice = false

    private let micButton = UIButton(type: .system)
    private let mediaToggleButton = UIButton(type: .system)

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        voiceAssistant.delegate = self
        setupViews()
        applyMediaSource(.youtubeWeb)

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleSiriTrigger(_:)),
            name: Notification.Name("LuxCarSiriActivityReceived"),
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleSettingsChanged),
            name: LuxCarSettings.didChangeNotification,
            object: nil
        )
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        applyComputedFrames()
    }

    override func didReceiveMemoryWarning() {
        super.didReceiveMemoryWarning()
        if activeSource == .iptv {
            webPlayer.pauseMediaAndFreeMemory()
        } else {
            iptvPlayer.stopPlayback()
        }
        if expandedModule != nil && expandedModule != .googleMaps {
            googleMapsView.pauseAndFreeMemory()
        }
    }

    private func setupViews() {
        stageContainer.translatesAutoresizingMaskIntoConstraints = false
        controlBar.translatesAutoresizingMaskIntoConstraints = false
        statusBanner.translatesAutoresizingMaskIntoConstraints = false

        configureTileContainer(vietmapTile, accent: UIColor(red: 0.20, green: 0.78, blue: 0.95, alpha: 0.75))
        configureTileContainer(youtubeTile, accent: UIColor(red: 0.86, green: 0.16, blue: 0.18, alpha: 0.75))
        configureTileContainer(googleMapsTile, accent: UIColor(red: 0.15, green: 0.48, blue: 0.92, alpha: 0.75))

        navSpeedView.translatesAutoresizingMaskIntoConstraints = false
        webPlayer.translatesAutoresizingMaskIntoConstraints = false
        iptvPlayer.translatesAutoresizingMaskIntoConstraints = false
        googleMapsView.translatesAutoresizingMaskIntoConstraints = false

        vietmapTile.addSubview(navSpeedView)
        youtubeTile.addSubview(webPlayer)
        youtubeTile.addSubview(iptvPlayer)
        googleMapsTile.addSubview(googleMapsView)

        pin(navSpeedView, to: vietmapTile)
        pin(webPlayer, to: youtubeTile)
        pin(iptvPlayer, to: youtubeTile)
        pin(googleMapsView, to: googleMapsTile)

        attachTileOverlayButtons(to: vietmapTile, module: .vietmap)
        attachTileOverlayButtons(to: youtubeTile, module: .youtube)
        attachTileOverlayButtons(to: googleMapsTile, module: .googleMaps)

        [vietmapTile, youtubeTile, googleMapsTile].forEach { stageContainer.addSubview($0) }

        controlBar.axis = .horizontal
        controlBar.spacing = 6
        controlBar.distribution = .fillEqually

        let rotateBtn = makeControlButton("⇄ Đổi 3 ô", bg: UIColor(white: 0.22, alpha: 1.0), action: #selector(rotateModulesTapped))
        let swapBottomBtn = makeControlButton("↔ Trái/Phải", bg: UIColor(red: 0.12, green: 0.45, blue: 0.78, alpha: 1.0), action: #selector(swapBottomTapped))

        mediaToggleButton.setTitle("YT / IPTV", for: .normal)
        mediaToggleButton.setTitleColor(.white, for: .normal)
        mediaToggleButton.titleLabel?.font = .systemFont(ofSize: 13, weight: .bold)
        mediaToggleButton.backgroundColor = UIColor(red: 0.72, green: 0.12, blue: 0.14, alpha: 1.0)
        mediaToggleButton.layer.cornerRadius = 10
        mediaToggleButton.addTarget(self, action: #selector(toggleMediaSource), for: .touchUpInside)

        configureMicButton()
        [rotateBtn, swapBottomBtn, mediaToggleButton, micButton].forEach { controlBar.addArrangedSubview($0) }

        statusBanner.backgroundColor = UIColor(red: 0.08, green: 0.12, blue: 0.18, alpha: 0.94)
        statusBanner.textColor = .white
        statusBanner.font = .systemFont(ofSize: 13, weight: .medium)
        statusBanner.textAlignment = .center
        statusBanner.numberOfLines = 2
        statusBanner.layer.cornerRadius = 10
        statusBanner.clipsToBounds = true
        statusBanner.isHidden = true

        view.addSubview(stageContainer)
        view.addSubview(controlBar)
        view.addSubview(statusBanner)

        siriOverlay.translatesAutoresizingMaskIntoConstraints = false
        siriOverlay.onDismissTapped = { [weak self] in
            self?.voiceAssistant.cancelSession()
            self?.siriOverlay.dismiss()
        }
        view.addSubview(siriOverlay)

        let guide = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            siriOverlay.topAnchor.constraint(equalTo: view.topAnchor),
            siriOverlay.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            siriOverlay.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            siriOverlay.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            controlBar.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: 6),
            controlBar.trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -6),
            controlBar.bottomAnchor.constraint(equalTo: guide.bottomAnchor, constant: -6),
            controlBar.heightAnchor.constraint(equalToConstant: 42),

            stageContainer.topAnchor.constraint(equalTo: guide.topAnchor, constant: 4),
            stageContainer.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: 6),
            stageContainer.trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -6),
            stageContainer.bottomAnchor.constraint(equalTo: controlBar.topAnchor, constant: -6),

            statusBanner.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: 12),
            statusBanner.trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -12),
            statusBanner.bottomAnchor.constraint(equalTo: controlBar.topAnchor, constant: -8),
            statusBanner.heightAnchor.constraint(greaterThanOrEqualToConstant: 36)
        ])
    }

    private func configureTileContainer(_ container: UIView, accent: UIColor) {
        container.backgroundColor = .black
        container.layer.cornerRadius = 12
        container.layer.borderWidth = 1.2
        container.layer.borderColor = accent.cgColor
        container.clipsToBounds = true
    }

    private func attachTileOverlayButtons(to container: UIView, module: DashboardModule) {
        let promoteBtn = UIButton(type: .system)
        promoteBtn.setTitle("⬆", for: .normal)
        promoteBtn.setTitleColor(.white, for: .normal)
        promoteBtn.titleLabel?.font = .systemFont(ofSize: 12, weight: .bold)
        promoteBtn.backgroundColor = UIColor(white: 0.08, alpha: 0.84)
        promoteBtn.layer.cornerRadius = 7
        promoteBtn.tag = tagForModule(module)
        promoteBtn.addTarget(self, action: #selector(promoteTileTapped(_:)), for: .touchUpInside)
        promoteBtn.translatesAutoresizingMaskIntoConstraints = false

        let expandBtn = UIButton(type: .system)
        expandBtn.setTitle("⤢", for: .normal)
        expandBtn.setTitleColor(.white, for: .normal)
        expandBtn.titleLabel?.font = .systemFont(ofSize: 12, weight: .bold)
        expandBtn.backgroundColor = UIColor(white: 0.08, alpha: 0.84)
        expandBtn.layer.cornerRadius = 7
        expandBtn.tag = tagForModule(module)
        expandBtn.addTarget(self, action: #selector(expandTileTapped(_:)), for: .touchUpInside)
        expandBtn.translatesAutoresizingMaskIntoConstraints = false

        container.addSubview(promoteBtn)
        container.addSubview(expandBtn)

        NSLayoutConstraint.activate([
            expandBtn.topAnchor.constraint(equalTo: container.topAnchor, constant: 4),
            expandBtn.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -4),
            expandBtn.widthAnchor.constraint(equalToConstant: 28),
            expandBtn.heightAnchor.constraint(equalToConstant: 26),

            promoteBtn.topAnchor.constraint(equalTo: container.topAnchor, constant: 4),
            promoteBtn.trailingAnchor.constraint(equalTo: expandBtn.leadingAnchor, constant: -4),
            promoteBtn.widthAnchor.constraint(equalToConstant: 28),
            promoteBtn.heightAnchor.constraint(equalToConstant: 26)
        ])
    }

    private func tagForModule(_ module: DashboardModule) -> Int {
        switch module {
        case .vietmap: return 101
        case .youtube: return 102
        case .googleMaps: return 103
        }
    }

    private func moduleForTag(_ tag: Int) -> DashboardModule {
        switch tag {
        case 102: return .youtube
        case 103: return .googleMaps
        default: return .vietmap
        }
    }

    private func tileView(for module: DashboardModule) -> UIView {
        switch module {
        case .vietmap: return vietmapTile
        case .youtube: return youtubeTile
        case .googleMaps: return googleMapsTile
        }
    }

    private func applyComputedFrames(animated: Bool = false) {
        let bounds = stageContainer.bounds
        guard bounds.width > 10, bounds.height > 10 else { return }

        let applyBlock = {
            if let expanded = self.expandedModule {
                for mod in DashboardModule.allCases {
                    let tile = self.tileView(for: mod)
                    tile.isHidden = (mod != expanded)
                    if mod == expanded {
                        tile.frame = bounds
                    }
                }
            } else {
                let layout = DashboardLayoutEngine.computeFrames(
                    in: bounds,
                    arrangement: self.arrangement,
                    spacing: 6.0
                )
                for mod in DashboardModule.allCases {
                    self.tileView(for: mod).isHidden = false
                }
                self.tileView(for: self.arrangement.top).frame = layout.topFrame
                self.tileView(for: self.arrangement.bottomLeft).frame = layout.bottomLeftFrame
                self.tileView(for: self.arrangement.bottomRight).frame = layout.bottomRightFrame
            }
        }

        if animated {
            UIView.animate(withDuration: 0.25, delay: 0, options: [.curveEaseInOut], animations: applyBlock)
        } else {
            applyBlock()
        }
    }

    private func configureMicButton() {
        micButton.setTitle("🎙 Hey \(LuxCarSettings.shared.assistantName)", for: .normal)
        micButton.setTitleColor(.white, for: .normal)
        micButton.titleLabel?.font = .systemFont(ofSize: 13, weight: .bold)
        micButton.backgroundColor = UIColor(red: 0.10, green: 0.58, blue: 0.36, alpha: 1.0)
        micButton.layer.cornerRadius = 10
        micButton.addTarget(self, action: #selector(toggleVoice), for: .touchUpInside)
    }

    private func makeControlButton(_ title: String, bg: UIColor, action: Selector) -> UIButton {
        let btn = UIButton(type: .system)
        btn.setTitle(title, for: .normal)
        btn.setTitleColor(.white, for: .normal)
        btn.titleLabel?.font = .systemFont(ofSize: 13, weight: .bold)
        btn.backgroundColor = bg
        btn.layer.cornerRadius = 10
        btn.addTarget(self, action: action, for: .touchUpInside)
        return btn
    }

    private func pin(_ child: UIView, to parent: UIView) {
        NSLayoutConstraint.activate([
            child.topAnchor.constraint(equalTo: parent.topAnchor),
            child.leadingAnchor.constraint(equalTo: parent.leadingAnchor),
            child.trailingAnchor.constraint(equalTo: parent.trailingAnchor),
            child.bottomAnchor.constraint(equalTo: parent.bottomAnchor)
        ])
    }

    private func applyMediaSource(_ source: MediaSource) {
        activeSource = source
        switch source {
        case .youtubeWeb:
            iptvPlayer.stopPlayback()
            iptvPlayer.isHidden = true
            webPlayer.isHidden = false
            mediaToggleButton.setTitle("YouTube", for: .normal)
        case .iptv:
            webPlayer.pauseMediaAndFreeMemory()
            webPlayer.isHidden = true
            iptvPlayer.isHidden = false
            iptvPlayer.loadPlaylistFromSettings()
            mediaToggleButton.setTitle("IPTV", for: .normal)
        }
    }

    private func persistAndRefreshArrangement(banner: String) {
        expandedModule = nil
        LuxCarSettings.shared.arrangement = arrangement
        applyComputedFrames(animated: true)
        showTransientBanner(banner, duration: 3.5)
    }

    @objc private func promoteTileTapped(_ sender: UIButton) {
        let module = moduleForTag(sender.tag)
        arrangement.promoteToTop(module)
        persistAndRefreshArrangement(banner: "Ô trên: \(module.displayName) (\(module.topRatioDescription))")
    }

    @objc private func expandTileTapped(_ sender: UIButton) {
        let module = moduleForTag(sender.tag)
        expandedModule = (expandedModule == module) ? nil : module
        applyComputedFrames(animated: true)
        if let exp = expandedModule {
            showTransientBanner("Phóng to: \(exp.displayName) (bấm ⤢ để về 3 ô)", duration: 3.0)
        } else {
            showTransientBanner("Đã về bố cục 3 ô (\(arrangement.top.topRatioDescription))", duration: 2.5)
        }
    }

    @objc private func rotateModulesTapped() {
        arrangement.rotateClockwise()
        persistAndRefreshArrangement(banner: "Ô trên: \(arrangement.top.displayName) (\(arrangement.top.topRatioDescription))")
    }

    @objc private func swapBottomTapped() {
        arrangement.swapBottom()
        persistAndRefreshArrangement(banner: "Đã đảo 2 ô dưới: \(arrangement.bottomLeft.shortName) ⇄ \(arrangement.bottomRight.shortName)")
    }

    @objc private func toggleMediaSource() {
        applyMediaSource(activeSource == .youtubeWeb ? .iptv : .youtubeWeb)
    }

    @objc private func toggleVoice() {
        voiceAssistant.toggleListening()
    }

    @objc private func handleSiriTrigger(_ note: Notification) {
        DispatchQueue.main.async {
            self.voiceAssistant.startListening()
        }
    }

    @objc private func handleSettingsChanged() {
        DispatchQueue.main.async {
            self.arrangement = LuxCarSettings.shared.arrangement
            self.navSpeedView.refreshSpeedLimitBadge()
            if !self.voiceAssistant.isListening {
                self.micButton.setTitle("🎙 Hey \(LuxCarSettings.shared.assistantName)", for: .normal)
            }
            self.applyComputedFrames(animated: true)
        }
    }

    func handleCarPlayDisconnect() {
        webPlayer.pauseMediaAndFreeMemory()
        iptvPlayer.stopPlayback()
        googleMapsView.pauseAndFreeMemory()
    }

    private func showTransientBanner(_ text: String, duration: TimeInterval = 5.0) {
        statusBanner.text = "  \(text)  "
        statusBanner.isHidden = false
        NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(hideBanner), object: nil)
        perform(#selector(hideBanner), with: nil, afterDelay: duration)
    }

    @objc private func hideBanner() {
        statusBanner.isHidden = true
    }

    // MARK: - VoiceAssistantDelegate

    func voiceAssistant(_ assistant: VoiceAssistantManager, didUpdateListening isListening: Bool, statusText: String) {
        micButton.backgroundColor = isListening
            ? UIColor(red: 0.90, green: 0.22, blue: 0.20, alpha: 1.0)
            : UIColor(red: 0.10, green: 0.58, blue: 0.36, alpha: 1.0)
        micButton.setTitle(isListening ? "⏹ Đang nghe..." : "🎙 Hey \(LuxCarSettings.shared.assistantName)", for: .normal)

        if isListening {
            if !hasPausedMediaForVoice {
                hasPausedMediaForVoice = true
                webPlayer.pauseForVoiceAndRememberState()
                iptvPlayer.pauseForVoiceAndRememberState()
            }
            siriOverlay.showListening(status: "🎙 Mic vô-lăng · Đã tạm dừng nhạc", transcript: statusText)
        } else {
            siriOverlay.showReply(statusText)
        }
    }

    func voiceAssistant(_ assistant: VoiceAssistantManager, didUpdateAudioLevel level: CGFloat) {
        siriOverlay.updateAudioLevel(level)
    }

    func voiceAssistantDidEndSession(_ assistant: VoiceAssistantManager, shouldResumeMedia: Bool) {
        hasPausedMediaForVoice = false
        siriOverlay.dismiss()
        if shouldResumeMedia {
            if activeSource == .iptv {
                iptvPlayer.resumeAfterVoiceIfNeeded()
            } else {
                webPlayer.resumeAfterVoiceIfNeeded()
            }
        }
    }

    func voiceAssistant(_ assistant: VoiceAssistantManager, didRecognizeCommand command: VoiceCommand, rawText: String) {
        switch command {
        case .promoteModule(let module):
            arrangement.promoteToTop(module)
            persistAndRefreshArrangement(banner: "Ô trên: \(module.displayName) (\(module.topRatioDescription))")
            assistant.speak("Đã đưa \(module.displayName) lên ô trên.", resumeMediaWhenDone: true)

        case .swapBottomModules:
            arrangement.swapBottom()
            persistAndRefreshArrangement(banner: "Đã đảo 2 ô dưới: \(arrangement.bottomLeft.shortName) ⇄ \(arrangement.bottomRight.shortName)")
            assistant.speak("Đã đảo vị trí hai ô dưới.", resumeMediaWhenDone: true)

        case .rotateModules:
            arrangement.rotateClockwise()
            persistAndRefreshArrangement(banner: "Ô trên: \(arrangement.top.displayName) (\(arrangement.top.topRatioDescription))")
            assistant.speak("Đã đổi vị trí sang \(arrangement.top.displayName) ở trên.", resumeMediaWhenDone: true)

        case .openYouTube(let query):
            applyMediaSource(.youtubeWeb)
            if let q = query {
                webPlayer.searchYouTube(query: q)
                assistant.speak("Đang tìm \(q) trên YouTube.", resumeMediaWhenDone: false)
            } else {
                webPlayer.openYouTubeHome()
                assistant.speak("Đã mở YouTube.", resumeMediaWhenDone: false)
            }

        case .openMusicApp(let appName, let query):
            let q = (query ?? "").addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
            let urlStr = (appName == "spotify") ? (q.isEmpty ? "spotify://" : "spotify:search:\(q)") : "\(appName)://"
            if let url = URL(string: urlStr) {
                UIApplication.shared.open(url, options: [:], completionHandler: nil)
            }
            assistant.speak(query == nil ? "Đang mở \(appName)." : "Đang mở \(query!) trên \(appName).", resumeMediaWhenDone: false)

        case .navigateTo(let destination):
            expandedModule = nil
            googleMapsView.searchRoute(to: destination)
            navSpeedView.searchAndRoute(to: destination) { [weak self] message in
                self?.showTransientBanner(message)
                assistant.speak(message, resumeMediaWhenDone: true)
            }

        case .navigateVietMap(let destination):
            if let url = URL(string: "vietmaplive://") {
                UIApplication.shared.open(url, options: [:], completionHandler: nil)
            }
            assistant.speak("Đang mở VietMap Live dẫn đường đến \(destination).", resumeMediaWhenDone: true)

        case .openIPTVChannel(let query):
            applyMediaSource(.iptv)
            iptvPlayer.playChannelMatching(query)
            assistant.speak("Đang mở kênh \(query).", resumeMediaWhenDone: false)

        case .openWebURL(let urlString):
            applyMediaSource(.youtubeWeb)
            webPlayer.loadURLString(urlString)
            siriOverlay.dismiss()

        case .setLayout(let mode):
            switch mode {
            case .fullMedia:
                expandedModule = .youtube
            case .fullMap:
                expandedModule = .googleMaps
            case .split5050, .split6535:
                expandedModule = nil
            }
            applyComputedFrames(animated: true)
            assistant.speak("Đã đổi bố cục màn hình.", resumeMediaWhenDone: true)

        case .setSpeedLimit(let limit):
            LuxCarSettings.shared.speedLimitKmh = limit
            navSpeedView.refreshSpeedLimitBadge()
            assistant.speak("Đã đặt giới hạn tốc độ \(limit) ki lô mét trên giờ.", resumeMediaWhenDone: true)

        case .wakeGreeting(let name):
            let greet = "Dạ, \(name) nghe đây ạ! Anh cần em giúp gì nào?"
            siriOverlay.showReply(greet)
            assistant.speak(greet, resumeMediaWhenDone: false, reopenMicWhenDone: true)

        case .askAI(let question):
            assistant.answerWithAI(question: question)
        }
    }
}
