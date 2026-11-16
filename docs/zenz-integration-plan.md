# Phase C 計画: zenz-v2.5による変換候補ランキング

ステータス: **計画 (未実装)** — 2026-11-16時点の調査に基づく

## 1. 背景・目的

現行の文字5-gram PMIランカー (Phase B) の限界:
- 文脈窓が4文字と短い (「エンジンを積んだ飛行□」レベルの長距離依存は拾えない)
- 青空文庫ドメインの統計に偏る (口語・技術文書に弱い)
- 剪定で落ちた文脈は完全に無情報になる

zenz-v2.5 (GPT-2系 条件付き言語モデル) をスコアラーとして使うことで、
広い文脈と汎用言語知識に基づく候補順序推定を狙う。
**SKKの辞書・操作体系はそのまま** (候補の順序のみを変える。生成結果の候補追加は非デフォルト)。

## 2. 事実確認 (2026-11-16調査)

| 項目 | 内容 |
|---|---|
| モデル | zenz-v2.5-xsmall (22.5M) / small (90.5M) / medium (0.3M)、いずれもGPT-2アーキテクチャ |
| ライセンス | **CC-BY-SA 4.0** (ku-nlp/gpt2-*-japanese-char 由来)。再配布可だが帰属と同一ライセンス明記が必要 |
| トークナイザ | 文字単位+バイト単位BPE、語彙6,000、コンテキスト長1,024 |
| 入力形式 | Zenzのプライベート領域制御タグ: `U+EE02 <左文脈> U+EE00 <読み(カタカナ)> U+EE01 <出力>` (AzooKeyKanaKanjiConverter実装参照) |
| 入手 | Hugging Face (Miwa-Keita)。公式GGUFあり: zenz-v2-gguf (Q5_K_M 72.3MB)、**v3.2系GGUF (2026-11公開)**、ONNX版もある |
| 推論 | llama.cpp (mainline) がGPT-2 + 本トークナイザをサポート。`llama serve -hf Miwa-Keita/zenz-v2-gguf:Q5_K_M` で動作 |
| 精度 (AJIMEE-Bench, 文単位) | xsmall Acc@1 66.5% / small 80.0% / medium 86.5% (Google日本語入力 54.0%) |
| 先行事例 | (a) **SwiftyGyaim/gyaim-lm-small-public-v1**: かな漢字変換候補を左文脈付きでスコアリングすることだけに特化したGPT-2派生モデル。プロンプト部分をマスクし出力のlogprobで損失計算 — 本計画の手法Aと同一方式の実績。(b) karukan (Rust + fcitx5 + llama.cpp + zenz系モデルによる変換エンジン) |

※ ユーザー指示は zenz-v2.5。ただし v3.2 GGUF (新規公開) と
gyaim-lm-small (スコアリング特化) をC1で比較候補に含める。

## 3. 統合方式

### 案A: 候補スコアリング (条件付きlogprob) — 推奨
```
prompt = EE02 + 左文脈 + EE00 + 読み(カタカナ) + EE01
score(候補) = Σ log P(候補トークン | prompt + 候補の先行トークン)
```
- 全SKK候補に順序が付く。`ContextRanker::rerank` に完全適合
- gyaim方式で実績あり。プロンプトマスク学習と同じ分布でスコアリングできる
- 読みの前処理: SKKのひらがな読み→カタカナ変換 (確定的変換)。送り仮名ブロックは reading には含めず、候補output (送り仮名込み) をそのままスコア

### 案B: 生成→候補マッチ
1回の貪欲生成で変換結果を作り、SKK候補と完全一致したものを先頭へ。
- 実装・レイテンシ最小。不一致時は効果なし (そのままの順序)
- C1で案Aとの精度差・速度差を実測して判断

### 案C: A+B (一致候補に強ブースト + 残りはスコアリング) — C1結果次第で検討

## 4. 推論基盤

| 選択肢 | 内容 | 判断 |
|---|---|---|
| (a) llama.cppサーバー (llama-server) + HTTP | 別プロセスで `llama-server -hf .../zenz GGUF`。libcskkからHTTPクライアント (非同期、タイムアウト付き)。llama.cppの `/completion` は `prompt_logprobs` を返せるため、候補をprompt末尾に置いて1リクエスト=1候補のlogprob取得が可能 | **C1で採用** (検証が速く、モデル差し替え・GPU活用も容易) |
| (b) in-process (llama-cpp-2 crate) | libcskkにllama.cppを静的リンク | プロセス管理が不要になるがビルド依存が重い。(a)で問題が出た場合のC3の代替 |

プロセス管理: まずは手動/systemd user service (`~/.config/systemd/user/zenz.service`)
を想定し、fcitx5-cskkがauto-spawnするのはC4で判断 (fcitx5アドオンからの子プロセス管理はライフサイクルが複雑なため分離を優先)。

## 5. レイテンシ設計 (最重要要件: 入力をブロックしない)

推定コスト: CPUでsmall (90M) 1 forward あたり数ms〜数十ms、上位K=10候補で
50〜300ms → 同期は不可。以下の**遅延隠蔽**で対応する:

1. **prefetch**: SKKの読み入力中 (▽モードでpreeditが伸びる間 = 数百ms〜数秒)
   に、確定済み文脈+現在の読みで上位候補のスコアリングを開始する。
   - `ContextRanker` に `fn prefetch(&self, before: &str, reading: &str)` を追加
     (デフォルトno-op)。libcskkは preedit 変更時に呼ぶ
   - キャッシュキー: (before末尾N文字, 読み)。無効化: 読み・文脈変更時
2. **Space時点**: `rerank` はキャッシュを参照し、スコア未完了なら
   最大数十msだけ待機 (join + timeout)。間に合わなければ**即座にPMI/辞書順でフォールバック**
   (次の変換ではキャッシュが効いている)
3. サーバー死活: ヘルスチェック失敗時はランカーを無効化し警告ログのみ
   (従来SKK動作)。設定で`zenz`バックエンド無効化も可能

## 6. ライセンス・配布

- モデルはCC-BY-SA 4.0 → 同梱パッケージ
  (`libcskk-koke-zenz-model` 等) に帰属とライセンス全文を同梱。
  zenzモデル単体はモデルのままで配布 (派生モデルを作らない限りSA発動なし)
- xsmall (GGUF Q8 ~25MB相当) をデフォルト候補、small (Q5_K_M 72MB) を高精度オプション
- Arch: `llama.cpp` パッケージ (extra) に依存

## 7. タスク分解

| ID | 内容 | 成果物 / 受入基準 |
|---|---|---|
| C0 | 仕様確定: AzooKeyKanaKanjiConverter・karukan のソースから (1) 正確なプロンプト形式 (制御タグ・読み表記・文脈長上限) (2) mainline llama.cppでの gpt2-japanese-char トークナイザ扱い (3) prompt_logprobs APIの形式 を確定 | 技術メモ (`docs/zenz-prompt-spec.md`)。1ページ。llama-serverでの再現コマンド |
| C1 | スタンドアロン精度・レイテンシ検証 (libcskkに触れない): llama-server + 小さな評価スクリプトで、SKK-JISYO + 自作用テストセット (~100変換) に対して 案A/案B × (xsmall/small, v2.5/v3.2/gyaim-lm) のtop-1命中率と所要時間を計測 | 実測レポート。**Go判定**: PMI比 top-1 +10pt以上 かつ prefetchで実用 (CPUで間に合う) |
| C2 | libcskk統合設計: `prefetch`付きtrait、ZenzRanker (HTTP async client + キャッシュ + timeout)、設定 (backend=ngram/zenz/auto, サーバーURL)、履歴との合成スコア | 設計セクション更新 (本ファイル) + レビュー |
| C3 | 実装: ZenzRanker、prefetchフック、フォールバック、単体テスト (モックHTTPサーバー) | 全テスト緑。モックで (a) 遅延時にフォールバック (b) キャッシュヒットで順序反映 (c) サーバー落ちで従来動作 |
| C4 | fcitx5-cskk設定 (バックエンド選択、サーバーURL、prefetchトリガー) とArchパッケージング (zenzモデルパッケージ、llama.cpp依存、systemd user unitサンプル) | パッケージビルド + 手順書 |
| C5 | Phase Dベンチ: top-1命中率 / 確定までの打鍵数 / p50,p99レイテンシ / フォールバック率 (ngram vs zenz vs 辞書順) | ベンチレポート |

依存: C0 → C1 → (Go判定) → C2 → C3 → C4 → C5。C1でNo-Goなら
zenz統合は中止し、PMI改善 (コーパス追加・backoff強化) に振り替える。

## 8. リスクと対処

| リスク | 対処 |
|---|---|
| mainline llama.cppでトークナイザ/スコアリングが期待どおり動かない | C0で最初に検証。azooKey/llama.cppフォークの使用も候補 |
| CPUレイテンシが隠蔽しきれない (連続変換・速いタイピスト) | timeoutで即フォールバック (仕様上の必須要件)。small→xsmall、候補数K削減、GPUオプション |
| CC-BY-SA取り扱いミス | モデルは改変せず配布、帰属明記。C4でパッケージにLICENSE同梱 |
| 読みの表記・送り仮名の扱いでスコア分布が崩れる | C1でreading表記 (ひらがな/カタカナ) を比較して固定。送りありはoutput全体をスコア |
| zenzの学習分布 (Web/LLMコーパス) と個人の文書のズレ | 履歴スコアとの線形合成で個人適応を維持 (現行と同じ枠組み) |
| fcitx5アドオンプロセスからサーバー起動の複雑さ | サーバーはユーザー責任 (systemd user) に分離。auto-spawnは後回し |
