import Testing
@testable import ShakeDetection

@Suite("ワープ先の解決")
struct WarpTargetTests {
    // 左上原点の CG 座標系。メインの右隣に副ディスプレイを置いた構成。
    let main = DisplayRect(x: 0, y: 0, width: 1920, height: 1080)
    let secondary = DisplayRect(x: 1920, y: 0, width: 2560, height: 1440)

    @Test("既定はメインディスプレイ中央")
    func defaultTargetIsMain() {
        #expect(WarpTarget.default == .mainDisplayCenter)
    }

    @Test("矩形の中心を返す")
    func centerIsMidpoint() {
        #expect(main.center == Vector2(x: 960, y: 540))
        #expect(secondary.center == Vector2(x: 3200, y: 720))
    }

    @Test("contains は左上を含み右下を含まない")
    func containsIsHalfOpen() {
        #expect(main.contains(Vector2(x: 0, y: 0)))
        #expect(main.contains(Vector2(x: 1919, y: 1079)))
        #expect(!main.contains(Vector2(x: 1920, y: 540)))
        #expect(secondary.contains(Vector2(x: 1920, y: 540)))
    }

    @Test("メイン固定モードはカーソル位置を無視する")
    func mainModeIgnoresCursor() {
        let point = resolveWarpPoint(
            target: .mainDisplayCenter,
            cursor: Vector2(x: 3000, y: 900),
            mainDisplay: main,
            displays: [main, secondary])
        #expect(point == main.center)
    }

    @Test("カレントモードはカーソルのいるディスプレイの中央")
    func currentModePicksContainingDisplay() {
        let point = resolveWarpPoint(
            target: .currentDisplayCenter,
            cursor: Vector2(x: 3000, y: 900),
            mainDisplay: main,
            displays: [main, secondary])
        #expect(point == secondary.center)
    }

    @Test("どのディスプレイにも属さないカーソルはメインへフォールバック")
    func currentModeFallsBackToMain() {
        let point = resolveWarpPoint(
            target: .currentDisplayCenter,
            cursor: Vector2(x: -500, y: -500),
            mainDisplay: main,
            displays: [main, secondary])
        #expect(point == main.center)
    }

    @Test("ディスプレイ一覧が空でもメインへフォールバック")
    func emptyDisplayListFallsBackToMain() {
        let point = resolveWarpPoint(
            target: .currentDisplayCenter,
            cursor: Vector2(x: 100, y: 100),
            mainDisplay: main,
            displays: [])
        #expect(point == main.center)
    }

    @Test("rawValue で往復できる")
    func roundTripsThroughRawValue() {
        for target in WarpTarget.allCases {
            #expect(WarpTarget(rawValue: target.rawValue) == target)
        }
    }
}
