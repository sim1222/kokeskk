# fcitx5-cskk 自身によるUI描画 — 調査と計画 (実装なし)

日付: 2026-11-17
対象: fcitx5 5.1.x (動作環境 5.1.23) / fcitx5-cskk-kokenized ブランチ `qml-panel`

## 質問

「Quickshellはアプリ内蔵ではない。fcitx5-cskk自身が描画することはできないのか?」

## 結論 (先に要約)

1. **描画は可能**。fcitx5のUIは「UIアドオン」(Category=UI) が担っており、
   fcitx5-cskkリポジトリにもう1個アドオンを同梱すれば、fcitx5プロセス内で
   自前のウィンドウを描画できる (classicuiがまさにその構造)。
2. **ただしQMLでは描画しない方がよい**。fcitx5プロセス内でQt/QMLを動かすのは
   Waylandでは実質不可能に近い (Qtはlayer-shell非対応・input-method接続を
   使えない・イベントループ統合が脆弱)。実装言語は **cairo + pango + 生libwayland**
   になる (classicuiと同じ)。Quickshellが「外部アプリ」なのはこの制約の回避策。
3. **推奨は「エンジン同梱レンダラ」(下記オプションD)**:
   `InputPanel::setCustomInputPanelCallback` (fcitx5 5.0.24+, 5.1.23に存在を確認)
   を使い、**cskkの入力コンテキストだけ**自前描画に差し替える。他IMEは
   classicuiのまま。Waylandでは compositorの `zwp_input_popup_surface_v2` で
   カーソル完全追従 (外部プロセスには原理的に不可能な位置精度)。
4. 既存の `qml-panel` ブランチの実装 (エンジン側イベント実装) は無駄にならない。
   モード切替検知・LLM busy検知・候補シリアライズはそのまま内蔵レンダラが流用する。

## 背景の技術事実 (fcitx5 5.1.23 ソース調査による)

### UIアドオンの仕組み
- UIは `UserInterface` (`update(component, ic)` / `available()` / `suspend()` / `resume()`)
  を実装する `Category=UI` アドオン。有効なUIは**1つだけ** (kimpanel UIPriority=50 >
  classicui 同0。`fcitx5 -u <name>` での明示指定も可)。
- classicuiは wayland モジュール / xcb モジュール / waylandim フロントエンドの
  公開コールバックから `wl_display*` / `xcb_connection_t*` を受け取り、自前で
  ウィンドウを作る。**サードパーティアドオンも同じ公開APIを使える**
  (`IWaylandModule::addConnectionCreatedCallback`, `IXCBModule::*`)。
- 制約: fcitx5内部のwayland C++ラッパ (`Fcitx5WaylandCore`) はstatic libで
  ヘッダがインストールされない → 外部アドオンは (a) 生libwaylandで書く、
  (b) classicuiと同じ `wl_display_get_user_data()` キャスト+最小ラッパのvendor、
  のどちらか。実例: clear-code/fcitx5-virtualkeyboard-ui はvendor方式。

### Waylandでの位置合わせの根本制約
- カーソル横の正確なポップアップ配置は `zwp_input_popup_surface_v2` (input-method-v2
  の子オブジェクト) でのみ可能で、**これはfcitx5プロセス内のinput-method接続を
  保持するコードしか作れない**。外部プロセス (Quickshell/QMLパネル) には原理的に
  無理 → 現行ブランチの `relative:true` フォールバック問題の原因。
- つまり「内蔵描画」はQuickshell方式より**位置精度で本質的に優る**。

### classicuiの能力 (流用可能な描画概念)
- 描画は cairo + pango、レイアウトは yoga (flexbox)。テーマはSVGナインタイル画像・
  ハイライト色・注釈 (candidate comment) 行色などをfcitx5テーマ形式で指定可能。
- **アニメーション機構は一切ない** (静止画の再描画のみ)。
- auxUp/auxDown/overlayMessage (5.1.22+) を候補0でも表示できる。

### QMLをfcitx5プロセス内で動かせない理由
- Qtは独自のwayland接続を作るため input-method接続 (popup surface) を使えず、
  Qt標準ではlayer-shellも非対応 → 自己配置ができないまま外部アプリと同じ制約。
- fcitx5のイベントループ (epoll自作) とQtイベントループの統合は非公式ハックが必要。
- 費用対効果でNG。Quickshellは「QMLで書ける外部シェル」として妥当だったが、
  「内蔵」ならcairo直描画が唯一まともな道。

## オプション比較

| | A. 外部Quickshellパネル (現ブランチ) | B. classicui + エンジンaux演出 | C. 同梱UIアドオン (全体置換) | D. エンジン同梱レンダラ (cskkのICのみ差し替え) ★推奨 |
|---|---|---|---|---|
| 外部依存 | quickshell必須 | なし | なし | なし |
| Wayland位置精度 | 不完全 (relativeはフォールバク) | ◎ (classicui同等) | ◎ | ◎ |
| モードオーバーレイ | ◎ (QMLアニメ) | △ (aux表示のみ・アニメなし) | ◎ | ◎ (タイマー再描画でフェードも可) |
| LLM待ち表示 | ◎ | ✗ (keyEvent中のブロックで描画が間に合わない) | ◎ | ◎ |
| 他IMEへの影響 | なし | なし | **全体置換** (tray等も再実装) | なし (cskkのみ) |
| リッチさ | ◎ (QML自由) | △ (テーマの範囲) | ◎ | ○〜◎ (cairo自描画) |
| 実装量 | 済み | 極小 (+0.5日) | 大 (classicui再実装級 6k行+) | 中 (2〜3.5k行) |

注: BのLLM待ちが不可能な理由 — zenz再ランキングは `keyEvent` 内で同期ブロックする
ため、classicuiの描画 (イベントループ復帰後) ではbusy表示が必ず遅れる。Dは自分で
ウィンドウを持つので「busy描画→wl_display_flush→ブロック推論→結果描画」が可能。
(別解: ランキングをスレッド化すればBでも成立するが、libcskk側の大改修を伴う)

## 推奨計画: オプションD (エンジン同梱レンダラ)

### アーキテクチャ

```
fcitx5プロセス
├─ cskkエンジンアドオン (既存)
│   ├─ モード/LLM/候補の状態管理 (qml-panelブランチの実装を流用)
│   └─ ic->inputPanel().setCustomInputPanelCallback(...)  ← ここで描画を差し替え
└─ cskkui (新規アドオン or エンジン内モジュール)
    ├─ Wayland: wl_shmバッファ + cairo描画
    │   ├─ 候補窓: zwp_input_popup_surface_v2 (waylandim経由) …カーソル追従
    │   └─ モードオーバーレイ/LLM表示: 同一サーフェス内の行 or layer surface
    ├─ X11: override-redirectウィンドウ + cairo_xcb_surface
    └─ 描画: cairo + pango (簡易レイアウト、yola不要の自前縦積み)
```

- `setCustomInputPanelCallback` を設定すると `updateUserInterface(InputPanel)` が
  UIアドオンではなくコールバックに来る (ヘッダコメント確認済み)。
  classicuiは他IME・ステータスエリア・preedit窓でそのまま動く。
- waylandim の公開関数 `getInputMethodV2(InputContext*)` の宣言ヘッダは
  インストールされていないが、fcitx5のアドオン呼出は名前+シグネチャの動的呼出
  なので、宣言をvendorすれば呼べる見込み (Phase 0で検証)。

### フェーズ構成

**Phase 0 — スパイク (Go/No-Go, 0.5〜1日)**
1. `setCustomInputPanelCallback` の実挙動検証 (cskkのICでのみ呼ばれるか、
   classicui抑制の確認、preedit窓との共存)。
2. vendorした `waylandim_public.h` 宣言で `getInputMethodV2` が呼べるか。
3. 生libwaylandで `wl_shm` サーフェス + `zwp_input_popup_surface_v2` を
   kokewm (実環境コンポジター) 上に表示できるか。
   → 3項目すべてOKでGo。

**Phase 1 — Wayland MVP (3〜5日)**
- 候補窓: ラベル・候補テキスト・カーソル強調・注釈行・読みヘッダ・ページ表示。
- モードオーバーレイ: モード切替/FocusInで表示、`EventSourceTime` で自動消滅
  (フェードもタイマー再描画で実装可)。
- LLM busy: busy描画→flush→推論→結果描画の順序保証。
- ポインタ入力 (hover/select)、`wp_fractional_scale_v1`/`wl_output` スケール対応。
- 設定: `PanelBackend = Internal | Quickshell | Classic` (既存UseQmlPanelの発展的置換)。

**Phase 2 — X11対応 (2〜3日)**
- `IXCBModule` コールバックからoverride-redirect窓、画面フリップ配置、
  Per-monitor DPI。XWaylandアプリのフォールバク (classicuiと同ロジック)。

**Phase 3 — 完成度 (2〜3日)**
- アニメーション (フェード/スライド)、テーマ (fcitx5テーマ形式の部分読み込み
  or 独自簡易ini)、`wayland` v1フロントエンド (`zwp_input_panel_surface_v1`) 対応、
  パッケージング、ドキュメント。
- Quickshellパネルはオプションとして併存 (socket bridgeは残す)。

### 主なリスク
- `wl_display_get_user_data()` キャスト+最小vendorラッパのfcitx5バージョン間
  安定性 (5.1.x内では実績あり、major更新時に要確認)。
- kokewmのinput popup surface対応 (classicuiが現状動いているなら概ね安心)。
- `setCustomInputPanelCallback` とclient-side input panel の相互干渉の詳細
  (Phase 0で確認)。
- 描画品質はcairo自描画の腕次第 (QMLより見た目の自由度は下がる)。

### 既存資産との関係
- エンジン側の状態検知 (モード切替・FocusIn・LLM busy・候補シリアライズ) は
  そのまま内蔵レンダラの入力になる。socket bridge/Quickshellパネルは
  「外部パネルが好きな人向け」オプションとして維持可能。
