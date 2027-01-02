import UIKit
import AVFoundation

final class IPTVPlayerView: UIView {
    private var player: AVPlayer?
    private let playerLayer = AVPlayerLayer()
    private let videoContainer = UIView()
    private let channelLabel = UILabel()
    private let prevBtn = UIButton(type: .system)
    private let nextBtn = UIButton(type: .system)
    private let reloadBtn = UIButton(type: .system)

    private var channels: [IPTVChannel] = []
    private var currentIndex = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        setupUI()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupUI() {
        backgroundColor = .black

        videoContainer.backgroundColor = .black
        videoContainer.translatesAutoresizingMaskIntoConstraints = false
        playerLayer.videoGravity = .resizeAspect
        videoContainer.layer.addSublayer(playerLayer)

        channelLabel.text = "IPTV: Nhập link .m3u trong Cài đặt trên iPhone"
        channelLabel.textColor = .white
        channelLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        channelLabel.textAlignment = .center
        channelLabel.numberOfLines = 1
        channelLabel.translatesAutoresizingMaskIntoConstraints = false

        configureButton(prevBtn, title: "◀ Kênh trước", action: #selector(prevChannel))
        configureButton(nextBtn, title: "Kênh sau ▶", action: #selector(nextChannel))
        configureButton(reloadBtn, title: "↻ Nạp M3U", action: #selector(loadPlaylistFromSettings))

        let controls = UIStackView(arrangedSubviews: [prevBtn, channelLabel, nextBtn, reloadBtn])
        controls.axis = .horizontal
        controls.spacing = 6
        controls.translatesAutoresizingMaskIntoConstraints = false

        addSubview(controls)
        addSubview(videoContainer)

        NSLayoutConstraint.activate([
            controls.topAnchor.constraint(equalTo: topAnchor, constant: 4),
            controls.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            controls.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -68),
            controls.heightAnchor.constraint(equalToConstant: 26),

            prevBtn.widthAnchor.constraint(equalToConstant: 72),
            nextBtn.widthAnchor.constraint(equalToConstant: 70),
            reloadBtn.widthAnchor.constraint(equalToConstant: 64),

            videoContainer.topAnchor.constraint(equalTo: controls.bottomAnchor, constant: 4),
            videoContainer.leadingAnchor.constraint(equalTo: leadingAnchor),
            videoContainer.trailingAnchor.constraint(equalTo: trailingAnchor),
            videoContainer.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
    }

    private func configureButton(_ btn: UIButton, title: String, action: Selector) {
        btn.setTitle(title, for: .normal)
        btn.setTitleColor(.white, for: .normal)
        btn.titleLabel?.font = .systemFont(ofSize: 12, weight: .semibold)
        btn.backgroundColor = UIColor(white: 0.16, alpha: 0.95)
        btn.layer.cornerRadius = 8
        btn.addTarget(self, action: action, for: .touchUpInside)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        playerLayer.frame = videoContainer.bounds
    }

    @objc func loadPlaylistFromSettings() {
        let urlStr = LuxCarSettings.shared.iptvPlaylistURL
        guard let url = URL(string: urlStr), !urlStr.isEmpty else {
            channelLabel.text = "Chưa có link .m3u trong Cài đặt"
            return
        }
        channelLabel.text = "Đang tải danh sách kênh..."
        URLSession.shared.dataTask(with: url) { [weak self] data, _, error in
            DispatchQueue.main.async {
                guard let self = self else { return }
                guard error == nil, let data = data, let text = String(data: data, encoding: .utf8) else {
                    self.channelLabel.text = "Lỗi tải danh sách M3U"
                    return
                }
                self.channels = M3UParser.parse(text)
                if self.channels.isEmpty {
                    self.channelLabel.text = "Không tìm thấy kênh hợp lệ"
                } else {
                    self.playChannel(at: 0)
                }
            }
        }.resume()
    }

    func playChannelMatching(_ query: String) {
        if channels.isEmpty {
            loadPlaylistFromSettings()
            return
        }
        let lower = query.lowercased()
        if let idx = channels.firstIndex(where: { $0.name.lowercased().contains(lower) }) {
            playChannel(at: idx)
        } else {
            channelLabel.text = "Không thấy kênh '\(query)'"
        }
    }

    private func playChannel(at index: Int) {
        guard channels.indices.contains(index) else { return }
        currentIndex = index
        let channel = channels[index]
        channelLabel.text = "\(index + 1)/\(channels.count): \(channel.name)"

        let item = AVPlayerItem(url: channel.url)
        if player == nil {
            player = AVPlayer(playerItem: item)
            playerLayer.player = player
        } else {
            player?.replaceCurrentItem(with: item)
        }
        player?.play()
    }

    @objc private func prevChannel() {
        guard !channels.isEmpty else { return }
        let idx = (currentIndex - 1 + channels.count) % channels.count
        playChannel(at: idx)
    }

    @objc private func nextChannel() {
        guard !channels.isEmpty else { return }
        let idx = (currentIndex + 1) % channels.count
        playChannel(at: idx)
    }

    private var wasPlayingBeforeVoice = false

    func pauseForVoiceAndRememberState() {
        if let p = player, p.rate > 0 {
            wasPlayingBeforeVoice = true
            p.pause()
        } else {
            wasPlayingBeforeVoice = false
        }
    }

    func resumeAfterVoiceIfNeeded() {
        if wasPlayingBeforeVoice {
            wasPlayingBeforeVoice = false
            player?.play()
        }
    }

    func stopPlayback() {
        wasPlayingBeforeVoice = false
        player?.pause()
        player?.replaceCurrentItem(with: nil)
    }
}
