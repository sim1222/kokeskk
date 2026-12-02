# kokeskk — 文脈適応型SKK変換 総合開発リポジトリ

[cskk](https://github.com/sim1222/cskk-kokenized) (libcskk) と
[fcitx5-cskk](https://github.com/sim1222/fcitx5-cskk-kokenized) —
それぞれ別リポジトリの fork ですが実質的にセットなので、submodule
としてリンクした総合開発リポジトリです。

この fork のコア機能は **zenzai (zenz) モデルによる文脈適応型変換候補再ランキング**
です。Space 変換時にカーソル前の文脈をローカル推論 (llama.cpp) にかけ、
最も続きやすい候補を先頭に自動で並べ替えます。既存のSKKの辞書・学習・
操作体系はそのまま維持されます。

- 例: 「私は今日は三」に続けて `K a i Space` → 「**回**」が第1候補
- 読み入力中の prefetch による遅延隠蔽、変換時は最大150msだけ待機
- 推論が利用できない場合は従来のSKK変換へフォールバック (入力はブロックされない)
- 設計詳細: [docs/context-ranking-design.md](docs/context-ranking-design.md)

## リポジトリ構成

| パス | 内容 |
|---|---|
| `cskk/` | libcskk fork (submodule) — 変換ライブラリ本体、zenzスコアリングを含む |
| `fcitx5-cskk/` | fcitx5-cskk fork (submodule) — fcitx5 アドオン |
| `packaging/arch/` | Arch Linux 用 PKGBUILD 群 (本READMEのインストール手順で使用) |
| `docs/` | 設計ドキュメント |

## 動作環境

- **Arch Linux (x86_64)** のみを対象としています
- fcitx5 デスクトップ環境 (Wayland/X11)

## インストール手順 (Arch Linux)

### 1. 前提パッケージ

```bash
sudo pacman -S --needed base-devel git rust cmake ninja \
                        extra-cmake-modules cbindgen \
                        fcitx5 fcitx5-configtool \
                        vulkan-headers glslang patchelf vulkan-icd-loader
```

### 2. クローン

submodule にビルド対象が入っているため、`--recurse-submodules` が必須です。

```bash
git clone --recurse-submodules https://github.com/sim1222/kokeskk.git
cd kokeskk
```

### 3. パッケージのビルド・インストール

zenz による文脈変換はこの fork のコア機能のため、モデルと推論ランタイムを
含む4パッケージをすべてインストールします。依存順に `makepkg -si`
してください。

```bash
cd packaging/arch

# 1. 変換ライブラリ (ローカル submodule の cskk/ からビルド)
cd libcskk-koke           && makepkg -si && cd ..

# 2. zenz推論ランタイム (azooKeyフォークのllama.cpp)
#    システムのllama.cppと競合しないよう /usr/lib/llama-azookey/ に隔離配置
cd llama-cpp-azookey      && makepkg -si && cd ..

# 3. zenzスコアリングモデル (zenz-v3.2-small) → /usr/share/libcskk/zenz.gguf
cd libcskk-koke-zenz-model && makepkg -si && cd ..

# 4. fcitx5アドオン
cd fcitx5-cskk-koke       && makepkg -si && cd ..
```

| パッケージ | 内容 |
|---|---|
| `libcskk-koke` | libcskk.so、libcskk.h、cskk.pc、変換ルール |
| `llama-cpp-azookey` | azooKey/llama.cpp フォーク。zenz公式GGUF (gpt2-small-japanese-char トークナイザ) を読める推論ランタイム |
| `libcskk-koke-zenz-model` | zenz-v3.2-small GGUF (95M/71MB) スコアリングモデル |
| `fcitx5-cskk-koke` | fcitx5 アドオン (入力メソッド) |

### 4. fcitx5 の設定

```bash
fcitx5 -rd    # fcitx5を再起動
```

1. `fcitx5-configtool` → **Input Method** → `cskk` を追加
2. `fcitx5-configtool` → **Addons** → `Cskk` → 設定:
   - **Context-aware candidate ranking**: ON
   - **ContextAwareZenzModelPath**: 空 (自動検索 `/usr/share/libcskk/zenz.gguf`)

[辞書登録と既存の辞書設定の移行](docs/dictionary-registration.md)

### 5. 動作確認

テキストエディタで:

- 「私は今日は三」に続けて `K a i Space` → 「回」が第1候補になれば文脈ランキング有効
- 「エンジンを積んだ飛行」に続けて `K i Space` → 「機」が第1候補

個人変換履歴は `~/.local/share/libcskk/context_ranking_history.bin` に
自動保存され、変換のたびに学習されます。

## 補足

- **`llama-cpp-azookey` は `-march=native` でビルドされます** (generic カーネルだと
  推論が5〜6倍遅くなるため)。つまりビルドしたマシン専用のパッケージです。
  別マシンへ持ち出す場合はそのマシンでビルドし直してください。
- zenz モデルのライセンスは **CC-BY-SA 4.0** (帰属表示・同一ライセンス継承) です。
  詳細は `libcskk-koke-zenz-model` パッケージ内の
  `/usr/share/licenses/libcskk-koke-zenz-model/COPYING` を参照してください。
- 本家AURの `libcskk` / `fcitx5-cskk` と競合します (provides/conflicts 設定済み)。
  切り替える場合は先に `pacman -R libcskk fcitx5-cskk` してください。
- 軽量モデル (jinen-v1-xsmall, 26M/30MB) に差し替える場合は
  [packaging/arch/README.md](packaging/arch/README.md) の「モデルの選択」を
  参照してください (mainline のllama.cppで動作する代替モデルです)。

## 開発について

- submodule の運用: 子リポジトリでコミット → このリポジトリで
  `git add cskk fcitx5-cskk && git commit` でポインタを更新、の2段階コミットです。
  `git submodule update --remote` で各 fork の `master` を追跡できます。
- 本 fork の開発には Coding Agent を利用しています。
