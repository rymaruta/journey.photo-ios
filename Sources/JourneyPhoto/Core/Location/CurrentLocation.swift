import Foundation
import Combine
import CoreLocation

/// 位置を要求する口。本物は `CLLocationManager`。**テストで偽物に差し替える**ためだけの約束（Linux には CoreLocation が
/// 無く、実機でも権限のダイアログはテストから押せない）
protocol LocationRequesting: AnyObject {
    var authorizationStatus: CLAuthorizationStatus { get }
    func requestWhenInUseAuthorization()
    func requestLocation()
}

extension CLLocationManager: LocationRequesting {}

/// 現在地を**1回だけ**取る。取りにいくのは次の時だけ:
/// - **尋ねる**: 地図を開いた最初の1回、現在地ボタン、経路の画面の「現在地を使う」
/// - **許可済みのときだけ**（`locateIfAllowed`・尋ねない）: 探すの撮影スポットの一覧、行きたい場所があるときのホーム（`NearbyWish`）、
///   道の駅の全国の頁と駅の札（`MichiNearby`）、経路の画面、マイページかメニューから開いた行きたい場所の地図
///
/// 経路の画面、地図のタブ、行きたい場所の地図は、10分を過ぎて戻ったときなどにもう1回取り直す（`relocateIfAllowed`、`SavedSpotsNearest.needsRefresh`）。
///
/// 🔴 **このクラスは追跡しない、保存しない、送らない。** 精度は km 級で、`docs/APP_REVIEW.md` の「精細な位置は『いいえ』」と食い違わせない。
/// （地図の青い点は MapKit が端末の中で描くもので、ここは通らない）
///
/// **黙って何も起きない状態を作らない。** 拒否と失敗は `state` に載せて画面が言葉にする。取れていないものを取れたふりで描かない
@MainActor
final class CurrentLocation: NSObject, ObservableObject {

    enum State: Equatable {
        case idle
        /// 権限を尋ねている（ダイアログが出ている）
        case asking
        /// 権限はあり、位置を待っている
        case locating
        case located(latitude: Double, longitude: Double)
        case denied
        case failed
    }

    @Published private(set) var state: State = .idle

    /// 位置の許可の様子。まだ分からない間（管理者の知らせの前）は nil。
    /// 許していない人に出す画面を、分かる前に一瞬出さないために使う（経路の画面・`SpotRouteView`）
    enum Access: Equatable { case notAsked, denied, allowed }
    @Published private(set) var access: Access?

    /// 「正確な位置情報」をオフにしている（おおよその位置しか渡らない）。知らせが来るまで false
    private(set) var isApproximate = false

    /// 自分でボタンを押して取りにいった回か。**地図を開いたときの自動の回は`false`**——その回の拒否・失敗は画面が
    /// 言葉にしない（断った人に、地図を開くたび「許可されていません」を出さない）。押した回は必ず言う
    @Published private(set) var requestedByUser = false

    private let manager: LocationRequesting

    /// **許可の状態をメインスレッドで聞きに行かない。** Mac run 1786 の `testUsageSurveyProbe` で、地図を初めて開いた
    /// 時の止まり（2,296ms）の中に、`locate` の`manager.authorizationStatus`（作ったばかりの `CLLocationManager` は、
    /// 位置の係から答えが来るまでその場で待つ）が当たっていた。iOS は管理者を作った直後に必ず
    /// `locationManagerDidChangeAuthorization` を送るので、**その知らせで状態を控え**（`knownStatus`）、知らせの前に
    /// 呼ばれた `locate` は控えて（`pending`）、知らせが来たら動く
    private var knownStatus: CLAuthorizationStatus?
    /// 知らせの前に頼まれたこと。`locate` は `locateIfAllowed` より強い（尋ねてよい）ので上書きする
    private enum Pending { case locate, ifAllowed }
    private var pending: Pending?
    /// 状態を管理者に聞かず、知らせを待つか。本物は `true`。偽物は既定で `false`（偽物の値をその場で読む）
    private let waitsForStatusNotice: Bool

    /// - Parameters:
    ///   - manager: 省略すると本物。テストは偽物を渡す
    ///   - waitsForStatusNotice: 本物と同じく知らせを待つか（偽物で本物の順を試すとき `true`）
    init(manager: LocationRequesting? = nil, waitsForStatusNotice: Bool = false) {
        if let manager {
            self.manager = manager
            self.waitsForStatusNotice = waitsForStatusNotice
            super.init()
        } else {
            let real = CLLocationManager()
            real.desiredAccuracy = kCLLocationAccuracyKilometer
            self.manager = real
            self.waitsForStatusNotice = true
            super.init()
            real.delegate = self
        }
    }

    /// 分かっている許可の状態。本物は知らせが来るまで nil（管理者に聞きに行かない）
    private var currentStatus: CLAuthorizationStatus? {
        if let knownStatus { return knownStatus }
        return waitsForStatusNotice ? nil : manager.authorizationStatus
    }

    /// 権限が無ければ尋ね、あれば1回だけ位置を取る。
    /// - Parameter requestedByUser: ボタンから `true`（既定）、地図を開いたときの自動は `false`
    func locate(requestedByUser: Bool = true) {
        self.requestedByUser = requestedByUser
        guard let status = currentStatus else {
            pending = .locate
            return
        }
        pending = nil
        locate(with: status)
    }

    nonisolated static func access(_ status: CLAuthorizationStatus) -> Access {
        switch status {
        case .notDetermined: return .notAsked
        case .authorizedAlways, .authorizedWhenInUse: return .allowed
        case .denied, .restricted: return .denied
        @unknown default: return .denied
        }
    }

    /// 替わったときだけ書く（同じ値で描き直さない）
    private func note(_ status: CLAuthorizationStatus) {
        let next = Self.access(status)
        if access != next { access = next }
    }

    private func locate(with status: CLAuthorizationStatus) {
        note(status)
        switch status {
        case .notDetermined:
            state = .asking
            manager.requestWhenInUseAuthorization()
        case .denied, .restricted:
            state = .denied
        case .authorizedAlways, .authorizedWhenInUse:
            state = .locating
            manager.requestLocation()
        @unknown default:
            state = .failed
        }
    }

    /// **もう許されているときだけ**1回取る。尋ねない（ダイアログを出さない）・断られている人には何もしない。探すの
    /// 撮影スポットの一覧を近い順にするため（一覧を開いただけで位置の許可を尋ねない。許していない人は名前の順のまま）
    func locateIfAllowed() {
        guard let status = currentStatus else {
            if pending == nil { pending = .ifAllowed }
            return
        }
        locateIfAllowed(with: status)
    }

    private func locateIfAllowed(with status: CLAuthorizationStatus) {
        note(status)
        switch status {
        case .authorizedAlways, .authorizedWhenInUse:
            // **まだ一度も取っていないときだけ**（取り終えた・取っている・失敗したあとは取り直さない）。一覧から詳細を
            // 開いて戻るたびに取り直すと、並びが目の前で動く（確かめ役の指摘）
            guard state == .idle else { return }
            requestedByUser = false
            state = .locating
            manager.requestLocation()
        default:
            break
        }
    }

    /// **もう許されているときだけ**取り直す。尋ねない（ダイアログを出さない）。
    /// 経路の画面を開いたまま置いて戻ったときに、古くなった時間を取り直すため（`SpotRouteView`）。
    ///
    /// ここに `locate(requestedByUser: false)` を使わない。`locate` は未決定なら尋ねる口なので、「1度だけ許可」を選んだ
    /// 人が Apple のマップから戻ると、何も押していないのに許可の窓が出ていた（離れている間に、許可が未決定へ戻る）。
    /// 尋ねるのは「現在地を使う」を押したときだけ。
    ///
    /// `locateIfAllowed` との違いは、取れたあと、失敗したあとでも取り直すこと。未決定、拒否、
    /// 許可の様子がまだ分からない間（知らせの前。控えもしない）、取っている最中と尋ねている最中は何もしない
    func relocateIfAllowed() {
        guard let status = currentStatus else { return }
        note(status)
        switch status {
        case .authorizedAlways, .authorizedWhenInUse:
            guard state != .locating, state != .asking else { return }
            requestedByUser = false
            state = .locating
            manager.requestLocation()
        default:
            break
        }
    }

    /// 許されているときだけ取る。**まだ取っていなければ最初の1回、取り終えていれば取り直し**（尋ねない）。
    /// `relocateIfAllowed` だけだと、画面を開いた直後（許可の知らせの前）に頼んだ分が消える
    func refreshIfAllowed() {
        if state == .idle { locateIfAllowed() } else { relocateIfAllowed() }
    }

    /// 画面に出す現在地の様子
    enum Note: Equatable {
        /// 探している（許可を尋ねている間も）
        case searching
        /// 位置情報がオフ（設定を開くまで直らない）
        case off
        /// 許可はあるが取れなかった（もう一度で取れることがある）
        case failed
    }

    /// 様子を言葉にするか。**拒否・失敗は自分でボタンを押した回だけ**（断った人に、地図を開くたびに出さない）
    nonisolated static func note(state: State, requestedByUser: Bool) -> Note? {
        switch state {
        case .idle, .located: return nil
        case .asking, .locating: return .searching
        case .denied: return requestedByUser ? .off : nil
        case .failed: return requestedByUser ? .failed : nil
        }
    }

    // MARK: - 委譲から届くもの（テストは直接呼ぶ）

    /// 権限が変わった。**尋ねている最中と、断られていたのを設定で直した回にだけ動く**——iOS は管理者を作った
    /// 直後にも同じ知らせを送るので、そこで位置を要求すると押していないのに
    /// 取りにいく。取り終えたあとに再び届いても再要求しない（1回だけ）
    func handle(status: CLAuthorizationStatus, approximate: Bool = false) {
        knownStatus = status
        isApproximate = approximate
        note(status)
        // 知らせの前に頼まれていたら、いま分かった状態で動く
        if let next = pending {
            pending = nil
            switch next {
            case .locate: locate(with: status)
            case .ifAllowed: locateIfAllowed(with: status)
            }
            return
        }
        // 断られていると言ったあとで、設定でオンにして戻ってきた（帯の「設定を開く」）。自分で押した回の続きなので、
        // もう一度押させずに取る。自動の回（地図を開いただけ）の続きでは取らない
        let backFromSettings = state == .denied && requestedByUser
        guard state == .asking || backFromSettings else { return }
        switch status {
        case .notDetermined:
            break
        case .denied, .restricted:
            state = .denied
        case .authorizedAlways, .authorizedWhenInUse:
            state = .locating
            manager.requestLocation()
        @unknown default:
            break
        }
    }

    func handle(latitude: Double, longitude: Double) {
        guard state == .locating else { return }
        state = .located(latitude: latitude, longitude: longitude)
    }

    func handle(error: Error) {
        guard state == .locating else { return }
        state = .failed
    }
}

/// 委譲はメインアクタの外から呼ばれ得るので、値だけ取り出してから戻る（`CLLocation` そのものは Sendable ではない）
extension CurrentLocation: CLLocationManagerDelegate {

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        let approximate = manager.accuracyAuthorization == .reducedAccuracy
        Task { @MainActor in self.handle(status: status, approximate: approximate) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        let latitude = location.coordinate.latitude
        let longitude = location.coordinate.longitude
        Task { @MainActor in self.handle(latitude: latitude, longitude: longitude) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        let message = error.localizedDescription
        Task { @MainActor in self.handle(error: LocationError(message: message)) }
    }

    private struct LocationError: Error { let message: String }
}
