import UIKit
import QuartzCore

final class SiriStyleVoiceOverlayView: UIView {
    var onDismissTapped: (() -> Void)?

    private let blurView = UIVisualEffectView(effect: UIBlurEffect(style: .systemUltraThinMaterialDark))
    private let darkScrim = UIView()
    private let statusPill = UILabel()
    private let transcriptLabel = UILabel()
    private let hintLabel = UILabel()

    private let orbContainer = UIView()
    private let orbGlowLayer = CAGradientLayer()
    private let orbCoreLayer = CAGradientLayer()
    private let orbInnerRing = CAShapeLayer()

    private var isShowing = false
    private var dismissWorkItem: DispatchWorkItem?

    override init(frame: CGRect) {
        super.init(frame: frame)
        setupUI()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupUI() {
        alpha = 0
        isHidden = true

        blurView.translatesAutoresizingMaskIntoConstraints = false
        darkScrim.backgroundColor = UIColor(red: 0.02, green: 0.04, blue: 0.09, alpha: 0.36)
        darkScrim.translatesAutoresizingMaskIntoConstraints = false

        addSubview(blurView)
        addSubview(darkScrim)

        statusPill.text = "  🎙 Mic vô-lăng · Đã tạm dừng nhạc  "
        statusPill.textColor = UIColor(red: 0.43, green: 0.91, blue: 0.72, alpha: 1.0)
        statusPill.font = .systemFont(ofSize: 12, weight: .bold)
        statusPill.textAlignment = .center
        statusPill.backgroundColor = UIColor(red: 0.04, green: 0.08, blue: 0.14, alpha: 0.85)
        statusPill.layer.cornerRadius = 14
        statusPill.layer.borderWidth = 1
        statusPill.layer.borderColor = UIColor(red: 0.20, green: 0.83, blue: 0.60, alpha: 0.55).cgColor
        statusPill.clipsToBounds = true
        statusPill.translatesAutoresizingMaskIntoConstraints = false

        transcriptLabel.text = "Đang lắng nghe lệnh tiếng Việt..."
        transcriptLabel.textColor = .white
        transcriptLabel.font = .systemFont(ofSize: 20, weight: .bold)
        transcriptLabel.textAlignment = .center
        transcriptLabel.numberOfLines = 4
        transcriptLabel.layer.shadowColor = UIColor.black.cgColor
        transcriptLabel.layer.shadowOpacity = 0.65
        transcriptLabel.layer.shadowRadius = 8
        transcriptLabel.layer.shadowOffset = CGSize(width: 0, height: 2)
        transcriptLabel.translatesAutoresizingMaskIntoConstraints = false

        hintLabel.text = "Chạm bất kỳ đâu để đóng"
        hintLabel.textColor = UIColor(white: 0.78, alpha: 0.9)
        hintLabel.font = .systemFont(ofSize: 12, weight: .medium)
        hintLabel.textAlignment = .center
        hintLabel.translatesAutoresizingMaskIntoConstraints = false

        orbContainer.translatesAutoresizingMaskIntoConstraints = false
        orbContainer.backgroundColor = .clear
        setupSiriOrbLayers()

        addSubview(statusPill)
        addSubview(transcriptLabel)
        addSubview(orbContainer)
        addSubview(hintLabel)

        NSLayoutConstraint.activate([
            blurView.topAnchor.constraint(equalTo: topAnchor),
            blurView.leadingAnchor.constraint(equalTo: leadingAnchor),
            blurView.trailingAnchor.constraint(equalTo: trailingAnchor),
            blurView.bottomAnchor.constraint(equalTo: bottomAnchor),

            darkScrim.topAnchor.constraint(equalTo: topAnchor),
            darkScrim.leadingAnchor.constraint(equalTo: leadingAnchor),
            darkScrim.trailingAnchor.constraint(equalTo: trailingAnchor),
            darkScrim.bottomAnchor.constraint(equalTo: bottomAnchor),

            hintLabel.bottomAnchor.constraint(equalTo: safeAreaLayoutGuide.bottomAnchor, constant: -14),
            hintLabel.centerXAnchor.constraint(equalTo: centerXAnchor),

            orbContainer.bottomAnchor.constraint(equalTo: hintLabel.topAnchor, constant: -12),
            orbContainer.centerXAnchor.constraint(equalTo: centerXAnchor),
            orbContainer.widthAnchor.constraint(equalToConstant: 82),
            orbContainer.heightAnchor.constraint(equalToConstant: 82),

            transcriptLabel.bottomAnchor.constraint(equalTo: orbContainer.topAnchor, constant: -20),
            transcriptLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 22),
            transcriptLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -22),

            statusPill.bottomAnchor.constraint(equalTo: transcriptLabel.topAnchor, constant: -12),
            statusPill.centerXAnchor.constraint(equalTo: centerXAnchor),
            statusPill.heightAnchor.constraint(equalToConstant: 28)
        ])

        let tap = UITapGestureRecognizer(target: self, action: #selector(handleBackgroundTap))
        addGestureRecognizer(tap)
    }

    private func setupSiriOrbLayers() {
        orbGlowLayer.type = .radial
        orbGlowLayer.colors = [
            UIColor(red: 0.22, green: 0.74, blue: 0.97, alpha: 0.65).cgColor,
            UIColor(red: 0.55, green: 0.36, blue: 0.96, alpha: 0.40).cgColor,
            UIColor(red: 0.93, green: 0.29, blue: 0.60, alpha: 0.15).cgColor,
            UIColor.clear.cgColor
        ]
        orbGlowLayer.startPoint = CGPoint(x: 0.5, y: 0.5)
        orbGlowLayer.endPoint = CGPoint(x: 1.0, y: 1.0)
        orbContainer.layer.addSublayer(orbGlowLayer)

        orbCoreLayer.colors = [
            UIColor(red: 0.15, green: 0.85, blue: 0.96, alpha: 1.0).cgColor,
            UIColor(red: 0.39, green: 0.40, blue: 0.95, alpha: 1.0).cgColor,
            UIColor(red: 0.92, green: 0.28, blue: 0.60, alpha: 1.0).cgColor,
            UIColor(red: 0.16, green: 0.83, blue: 0.60, alpha: 1.0).cgColor
        ]
        orbCoreLayer.startPoint = CGPoint(x: 0, y: 0)
        orbCoreLayer.endPoint = CGPoint(x: 1, y: 1)
        orbCoreLayer.masksToBounds = true
        orbContainer.layer.addSublayer(orbCoreLayer)

        orbInnerRing.fillColor = UIColor.clear.cgColor
        orbInnerRing.strokeColor = UIColor.white.withAlphaComponent(0.75).cgColor
        orbInnerRing.lineWidth = 2.0
        orbContainer.layer.addSublayer(orbInnerRing)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let b = orbContainer.bounds
        orbGlowLayer.frame = b.insetBy(dx: -16, dy: -16)
        orbGlowLayer.cornerRadius = orbGlowLayer.bounds.width / 2.0

        let coreFrame = b.insetBy(dx: 8, dy: 8)
        orbCoreLayer.frame = coreFrame
        orbCoreLayer.cornerRadius = coreFrame.width / 2.0
        orbInnerRing.path = UIBezierPath(ovalIn: coreFrame.insetBy(dx: 4, dy: 4)).cgPath
    }

    func showListening(status: String, transcript: String) {
        dismissWorkItem?.cancel()
        statusPill.text = "  \(status)  "
        transcriptLabel.text = transcript

        if !isShowing {
            isShowing = true
            isHidden = false
            startOrbAnimations()
            UIView.animate(withDuration: 0.24, delay: 0, options: [.curveEaseOut]) {
                self.alpha = 1.0
            }
        }
    }

    func updateAudioLevel(_ normalizedLevel: CGFloat) {
        guard isShowing else { return }
        let clamped = max(0.0, min(1.0, normalizedLevel))
        let scale = 1.0 + clamped * 0.28
        UIView.animate(withDuration: 0.08, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
            self.orbContainer.transform = CGAffineTransform(scaleX: scale, y: scale)
        }
    }

    func showReply(_ text: String, autoDismissAfter seconds: TimeInterval? = nil) {
        dismissWorkItem?.cancel()
        statusPill.text = "  🤖 Trợ lý AI LuxCar  "
        transcriptLabel.text = text
        UIView.animate(withDuration: 0.15) {
            self.orbContainer.transform = .identity
        }
        if let delay = seconds {
            let item = DispatchWorkItem { [weak self] in
                self?.dismiss()
            }
            dismissWorkItem = item
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
        }
    }

    func dismiss() {
        dismissWorkItem?.cancel()
        guard isShowing else { return }
        isShowing = false
        stopOrbAnimations()
        UIView.animate(withDuration: 0.22, animations: {
            self.alpha = 0
            self.orbContainer.transform = .identity
        }, completion: { _ in
            if !self.isShowing {
                self.isHidden = true
            }
        })
    }

    private func startOrbAnimations() {
        let spin = CABasicAnimation(keyPath: "transform.rotation.z")
        spin.fromValue = 0
        spin.toValue = Double.pi * 2.0
        spin.duration = 2.6
        spin.repeatCount = .infinity
        orbCoreLayer.add(spin, forKey: "siri.spin")

        let glow = CABasicAnimation(keyPath: "opacity")
        glow.fromValue = 0.65
        glow.toValue = 1.0
        glow.duration = 0.9
        glow.autoreverses = true
        glow.repeatCount = .infinity
        orbGlowLayer.add(glow, forKey: "siri.glow")
    }

    private func stopOrbAnimations() {
        orbCoreLayer.removeAnimation(forKey: "siri.spin")
        orbGlowLayer.removeAnimation(forKey: "siri.glow")
    }

    @objc private func handleBackgroundTap() {
        onDismissTapped?()
    }
}
