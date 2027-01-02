import XCTest
@testable import LuxCarApp

final class LuxCarAppTests: XCTestCase {

    // MARK: - SpeedFilter Tests

    func testSpeedFilterIgnoresInvalidReadings() {
        let filter = SpeedFilter(alpha: 0.5, deadzoneKmh: 2.0)
        XCTAssertEqual(filter.ingest(speedMetersPerSecond: -1.0, horizontalAccuracy: 5.0), 0)
        XCTAssertEqual(filter.ingest(speedMetersPerSecond: 15.0, horizontalAccuracy: 100.0), 0)
        XCTAssertEqual(filter.ingest(speedMetersPerSecond: 15.0, horizontalAccuracy: -1.0), 0)
    }

    func testSpeedFilterAppliesDeadzoneAndSmoothing() {
        let filter = SpeedFilter(alpha: 0.5, deadzoneKmh: 2.0)
        XCTAssertEqual(filter.ingest(speedMetersPerSecond: 0.4, horizontalAccuracy: 8.0), 0)
        XCTAssertEqual(filter.ingest(speedMetersPerSecond: 20.0, horizontalAccuracy: 8.0), 36)
        XCTAssertEqual(filter.ingest(speedMetersPerSecond: 20.0, horizontalAccuracy: 8.0), 54)
        XCTAssertFalse(filter.isOverspeed(limitKmh: 60))
        XCTAssertTrue(filter.isOverspeed(limitKmh: 50))
    }

    // MARK: - M3UParser Tests

    func testM3UParserParsesValidAndSkipsInvalidEntries() {
        let sample = """
        #EXTM3U
        #EXTINF:-1 group-title="VTV",VTV1 HD
        https://example.com/live/vtv1.m3u8
        #EXTINF:-1 group-title="VTV",VTV3 HD
        http://example.com/live/vtv3.m3u8
        #EXTINF:-1,Bad Channel
        not-a-valid-url
        """
        let channels = M3UParser.parse(sample)
        XCTAssertEqual(channels.count, 2)
        XCTAssertEqual(channels[0].name, "VTV1 HD")
        XCTAssertEqual(channels[0].group, "VTV")
        XCTAssertEqual(channels[0].url.absoluteString, "https://example.com/live/vtv1.m3u8")
        XCTAssertEqual(channels[1].name, "VTV3 HD")
    }

    // MARK: - VoiceCommandParser Tests

    func testVoiceCommandParserVietnameseIntents() {
        XCTAssertEqual(VoiceCommandParser.parse("Mở YouTube nhạc bolero"), .openYouTube(query: "nhạc bolero"))
        XCTAssertEqual(VoiceCommandParser.parse("Chỉ đường đến sân bay Nội Bài"), .navigateTo(destination: "sân bay Nội Bài"))
        XCTAssertEqual(VoiceCommandParser.parse("Mở kênh VTV1"), .openIPTVChannel(query: "VTV1"))
        XCTAssertEqual(VoiceCommandParser.parse("Đưa YouTube lên trên"), .promoteModule(.youtube))
        XCTAssertEqual(VoiceCommandParser.parse("Đưa Google Maps lên trên"), .promoteModule(.googleMaps))
        XCTAssertEqual(VoiceCommandParser.parse("Đưa VietMap lên trên"), .promoteModule(.vietmap))
        XCTAssertEqual(VoiceCommandParser.parse("Đảo hai ô dưới"), .swapBottomModules)
        XCTAssertEqual(VoiceCommandParser.parse("Đổi vị trí màn hình"), .rotateModules)
        XCTAssertEqual(VoiceCommandParser.parse("Chia đôi màn hình"), .setLayout(.split5050))
        XCTAssertEqual(VoiceCommandParser.parse("Phóng to bản đồ"), .setLayout(.fullMap))
        XCTAssertEqual(VoiceCommandParser.parse("Đặt giới hạn tốc độ 80"), .setSpeedLimit(80))
        XCTAssertEqual(VoiceCommandParser.parse("Thời tiết Hà Nội hôm nay thế nào"), .askAI(question: "Thời tiết Hà Nội hôm nay thế nào"))
        XCTAssertEqual(VoiceCommandParser.parse("Hey Mây", assistantName: "Mây"), .wakeGreeting(name: "Mây"))
        XCTAssertEqual(VoiceCommandParser.parse("Hây Mây, chỉ đường đến Hồ Hoàn Kiếm", assistantName: "Mây"), .navigateTo(destination: "Hồ Hoàn Kiếm"))
        XCTAssertEqual(VoiceCommandParser.parse("Tìm đường đến sân bay Nội Bài bằng VietMap Live"), .navigateVietMap(destination: "sân bay Nội Bài"))
        XCTAssertEqual(VoiceCommandParser.parse("Mở nhạc Sơn Tùng trên Spotify"), .openMusicApp(appName: "spotify", query: "Sơn Tùng"))
    }

    // MARK: - 3-Slot Arrangement & Aspect Ratio Engine Tests

    func testDashboardArrangementSwapAndPromoteMaintainsAllThreeModules() {
        var arr = DashboardArrangement.defaultLuxA
        XCTAssertEqual(arr.top, .vietmap)
        XCTAssertEqual(arr.bottomLeft, .youtube)
        XCTAssertEqual(arr.bottomRight, .googleMaps)

        arr.promoteToTop(.youtube)
        XCTAssertEqual(arr.top, .youtube)
        XCTAssertEqual(arr.bottomLeft, .vietmap)
        XCTAssertEqual(arr.bottomRight, .googleMaps)

        arr.swapBottom()
        XCTAssertEqual(arr.bottomLeft, .googleMaps)
        XCTAssertEqual(arr.bottomRight, .vietmap)

        arr.rotateClockwise()
        let set = Set([arr.top, arr.bottomLeft, arr.bottomRight])
        XCTAssertEqual(set.count, 3)
    }

    func testLayoutEnginePortraitRatioForYouTubeTopIs16By9Friendly() {
        let luxABounds = CGRect(x: 0, y: 0, width: 390, height: 540)
        var arr = DashboardArrangement.defaultLuxA
        arr.promoteToTop(.youtube)
        let layout = DashboardLayoutEngine.computeFrames(in: luxABounds, arrangement: arr, spacing: 6)

        XCTAssertTrue(layout.isPortrait)
        XCTAssertGreaterThanOrEqual(layout.topHeightRatio, 0.38)
        XCTAssertLessThanOrEqual(layout.topHeightRatio, 0.50)
        // Bottom row: VietMap on left (42%) and Google Maps on right (58%)
        XCTAssertEqual(layout.bottomLeftWidthRatio, 0.42, accuracy: 0.001)
    }

    func testLayoutEnginePortraitRatioForGoogleMapsTopFavorsTop() {
        let luxABounds = CGRect(x: 0, y: 0, width: 390, height: 540)
        var arr = DashboardArrangement.defaultLuxA
        arr.promoteToTop(.googleMaps)
        let layout = DashboardLayoutEngine.computeFrames(in: luxABounds, arrangement: arr, spacing: 6)

        XCTAssertTrue(layout.isPortrait)
        XCTAssertEqual(layout.topHeightRatio, 0.58, accuracy: 0.01)
        // Bottom row: YouTube on left (58%) and VietMap on right (42%)
        XCTAssertEqual(layout.bottomLeftWidthRatio, 0.58, accuracy: 0.001)
    }

    func testLayoutEnginePortraitRatioForVietMapTopMatchesStockSplit() {
        let luxABounds = CGRect(x: 0, y: 0, width: 390, height: 540)
        let arr = DashboardArrangement.defaultLuxA
        let layout = DashboardLayoutEngine.computeFrames(in: luxABounds, arrangement: arr, spacing: 6)

        XCTAssertTrue(layout.isPortrait)
        XCTAssertEqual(layout.topHeightRatio, 0.52, accuracy: 0.01)
        // Bottom row: YouTube and Google Maps share 50/50
        XCTAssertEqual(layout.bottomLeftWidthRatio, 0.50, accuracy: 0.001)
    }
}
