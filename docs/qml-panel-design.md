# fcitx5-cskk QML パネル設計 (ブランチ: qml-panel)

日付: 2026-11-17

## 目的

fcitx5-cskk のUIを Quickshell/QML で書き直し、以下を実現する。

1. 入力モード切替時に、入力カーソル近傍へモードオーバーレイを一定時間表示
2. ウィンドウ切り替え時 (フォーカス取得時) にも同オーバーレイを表示
3. LLM (zenz) 再ランキング待ち中のインジケーター表示
4. 注釈・読み・ページングを含むリッチな変換候補ダイアログ

## アーキテクチャ

```
+-------------------+  Unix socket (JSON lines)  +---------------------------+
| fcitx5-cskk addon | --------------------------> | Quickshell パネル (QML)   |
|  (C++, engine)    | <--------------------------- |  候補窓 / モード窓 / LLM窓 |
|  PanelBridge      |     select/cursor/page      |  CskkService (Socket)     |
+-------------------+                             +---------------------------+
```

- **トランスポート**: `$XDG_RUNTIME_DIR/fcitx5-cskk/panel.sock`、改行区切りJSON。
  仕様は `fcitx5-cskk/PANEL_PROTOCOL.md`。
- **Quickshell を選んだ理由**:
  - Wayland layer-shell によるカーソル近傍の自由な配置がQMLのみで可能
  - 現行 Quickshell (0.3.x) には汎用DBus APIが存在しないため、kimpanel
    プロトコル (DBus) をテキストパースで模倣するのは脆弱。Unixソケット +
    JSON なら `Quickshell.Io.Socket` で安定的に消費できる
  - 自前プロトコルなので kimpanel では運べない情報 (モード、LLM状態、
    文脈ランキング適否、注釈) もそのまま渡せる
- **後方互換**: パネル未接続時はエンジンは一切変更なしの挙動 (classicui が
  候補表示)。クライアント接続中のみエンジンは inputPanel への候補リスト
  設定を抑制し、ソケットへミラーする。設定 `UseQmlPanel` で無効化可能。

## 主な実装要素

### エンジン側 (fcitx5-cskk/src/)

- `panelbridge.{h,cpp}`: ソケットサーバ、JSONエスケープ、フラットJSON
  コマンドパーサ。fcitx EventLoop に統合 (単体テスト可能な自己完結設計)。
- `cskk.cpp`:
  - `updateUI()` で入力モード変化を検出 → `mode` イベント (reason=switch)
  - `Instance::watchEvent` で FocusIn/FocusOut/CursorRectChanged を監視
    → `mode` イベント (reason=focus)、`spot` イベント
  - `keyEvent()` で文脈ランキングが走り得るキー処理の前後 → `llm` イベント
    (ヒューリスティック。パネル側で120msデバウンス)
- `cskkconfig.h`: `ShowModeOverlay` / `ModeOverlayOnFocus` /
  `ModeOverlayDurationMs` / `UseQmlPanel` を追加。

### パネル側 (fcitx5-cskk/quickshell-panel/)

- `CskkService.qml`: ソケット接続・再接続・状態管理 (singleton)
- `CandidateWindow.qml` / `ModeOverlay.qml` / `LlmIndicator.qml`
- `Theme.qml`: ダークテーマ一括定義

## 既知の制限

- Wayland でアプリが window-relative なカーソル矩形を渡してくる場合
  (`relative:true`)、パネルはグローバル座標を復元できない。その場合は
  画面下部中央へのフォールバック配置となる (classicui は compositor の
  input-popup-surface で正確配置できるため、厳密な配置が必要ならパネルを
  終了すれば従来表示に戻る)。
- `llm` busy はキー処理の前後で括るヒューリスティックであり、実際に推論が
  走らない場合もある (prefetchで隠蔽済みの場合など)。パネルはデバウンスして
  表示する。
