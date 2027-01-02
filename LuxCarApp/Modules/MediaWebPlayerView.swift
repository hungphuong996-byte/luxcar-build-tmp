import UIKit
import WebKit

final class MediaWebPlayerView: UIView, WKNavigationDelegate {
    private let webView: WKWebView
    private let toolbar = UIStackView()

    override init(frame: CGRect) {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.allowsPictureInPictureMediaPlayback = true
        config.websiteDataStore = .default()

        self.webView = WKWebView(frame: .zero, configuration: config)
        super.init(frame: frame)
        setupUI()
        installLightweightAdFilter()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupUI() {
        backgroundColor = .black

        toolbar.axis = .horizontal
        toolbar.spacing = 6
        toolbar.distribution = .fillEqually
        toolbar.translatesAutoresizingMaskIntoConstraints = false

        let backBtn = makeBarButton("◀ Lùi", action: #selector(goBack))
        let ytBtn = makeBarButton("YouTube", action: #selector(openYouTubeHome))
        let reloadBtn = makeBarButton("↻ Tải lại", action: #selector(reloadPage))
        let webBtn = makeBarButton("Web", action: #selector(openCustomWeb))

        [backBtn, ytBtn, reloadBtn, webBtn].forEach { toolbar.addArrangedSubview($0) }

        webView.navigationDelegate = self
        webView.isOpaque = false
        webView.backgroundColor = .black
        webView.scrollView.backgroundColor = .black
        webView.translatesAutoresizingMaskIntoConstraints = false

        addSubview(toolbar)
        addSubview(webView)

        NSLayoutConstraint.activate([
            toolbar.topAnchor.constraint(equalTo: topAnchor, constant: 4),
            toolbar.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            toolbar.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -68),
            toolbar.heightAnchor.constraint(equalToConstant: 26),

            webView.topAnchor.constraint(equalTo: toolbar.bottomAnchor, constant: 4),
            webView.leadingAnchor.constraint(equalTo: leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: trailingAnchor),
            webView.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])

        openYouTubeHome()
    }

    private func makeBarButton(_ title: String, action: Selector) -> UIButton {
        let btn = UIButton(type: .system)
        btn.setTitle(title, for: .normal)
        btn.setTitleColor(.white, for: .normal)
        btn.titleLabel?.font = .systemFont(ofSize: 13, weight: .semibold)
        btn.backgroundColor = UIColor(white: 0.16, alpha: 0.95)
        btn.layer.cornerRadius = 8
        btn.addTarget(self, action: action, for: .touchUpInside)
        return btn
    }

    private func installLightweightAdFilter() {
        let rules = """
        [
          {
            "trigger": { "url-filter": ".*(doubleclick\\.net|googlesyndication\\.com|googleadservices\\.com|youtube\\.com/pagead/|youtube\\.com/api/stats/ads).*" },
            "action": { "type": "block" }
          }
        ]
        """
        WKContentRuleListStore.default().compileContentRuleList(
            forIdentifier: "LuxCarLightAdFilter",
            encodedContentRuleList: rules
        ) { [weak self] ruleList, _ in
            guard let self = self, let ruleList = ruleList else { return }
            DispatchQueue.main.async {
                self.webView.configuration.userContentController.add(ruleList)
            }
        }
    }

    @objc func openYouTubeHome() {
        loadURLString("https://m.youtube.com")
    }

    func searchYouTube(query: String) {
        let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? query
        loadURLString("https://m.youtube.com/results?search_query=\(encoded)")
    }

    @objc private func openCustomWeb() {
        loadURLString(LuxCarSettings.shared.defaultWebURL)
    }

    func loadURLString(_ raw: String) {
        let normalized = raw.hasPrefix("http") ? raw : "https://\(raw)"
        guard let url = URL(string: normalized) else { return }
        webView.load(URLRequest(url: url))
    }

    @objc private func goBack() {
        if webView.canGoBack { webView.goBack() }
    }

    @objc private func reloadPage() {
        webView.reload()
    }

    func pauseForVoiceAndRememberState() {
        let js = """
        (function(){
            if (window.__luxcarVoicePauseActive) { return; }
            window.__luxcarVoicePauseActive = true;
            var els = document.querySelectorAll('video,audio');
            window.__luxcarWasPlaying = false;
            els.forEach(function(e){
                if (!e.paused && !e.ended) {
                    window.__luxcarWasPlaying = true;
                    e.pause();
                }
            });
        })();
        """
        webView.evaluateJavaScript(js, completionHandler: nil)
    }

    func resumeAfterVoiceIfNeeded() {
        let js = """
        (function(){
            window.__luxcarVoicePauseActive = false;
            if (window.__luxcarWasPlaying) {
                window.__luxcarWasPlaying = false;
                var v = document.querySelector('video,audio');
                if (v) { v.play().catch(function(){}); }
            }
        })();
        """
        webView.evaluateJavaScript(js, completionHandler: nil)
    }

    func pauseMediaAndFreeMemory() {
        webView.evaluateJavaScript("window.__luxcarWasPlaying=false;document.querySelectorAll('video,audio').forEach(e=>e.pause());", completionHandler: nil)
        URLCache.shared.removeAllCachedResponses()
    }
}
