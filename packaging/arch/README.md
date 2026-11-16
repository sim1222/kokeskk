# Arch Linux パッケージ

文脈適応型変換フォークのPKGBUILD群。ローカルのgitリポジトリ
(../../.. にある cskk / fcitx5-cskk) からビルドする。

## パッケージ構成

| パッケージ | 内容 |
|---|---|
| `libcskk-koke` | libcskk.so、libcskk.h、cskk.pc、変換ルール |
| `libcskk-koke-zenz-model` | スコアリングモデル (jinen-v1-xsmall 26M) → /usr/share/libcskk/zenz.gguf |
| `llama-cpp-azookey` | azooKey/llama.cppフォーク (zenz公式GGUF対応) → /usr/lib/llama-azookey/ (システムのllama.cppと共存) |
| `fcitx5-cskk-koke` | fcitx5アドオン |

## ビルド・インストール手順

```bash
cd packaging/arch

# 1. libcskk-koke
cd libcskk-koke && makepkg -si

# 2. スコアリングモデル (zenz-v3.2-small。llama-cpp-azookeyが必要)
cd ../libcskk-koke-zenz-model && makepkg -si

# 3. (任意) zenz公式GGUFを使う場合のみ: azooKeyフォークのllama.cpp
#    (zenz-v3.2等。jinenモデルだけなら不要)
cd ../llama-cpp-azookey && makepkg -si

# 4. fcitx5-cskk-koke (1の後に)
cd ../fcitx5-cskk-koke && makepkg -si

# 5. fcitx5を再起動して設定
fcitx5 -rd
#    fcitx5-configtool → Input Method → cskk を追加
#    fcitx5-configtool → Addons → Cskk → 設定:
#      Context-aware candidate ranking = ON
#      ContextAwareZenzModelPath = 空 (/usr/share/libcskk/zenz.gguf 自動検索)
```

## 動作確認

テキストエディタで「私は今日は三」に続けて `K a i Space` →
「回」が第1候補 (無効時/モデルなし時は「会」)。
「エンジンを積んだ飛行」+ `K i Space` → 「機」が第1候補。

## モデルの選択

- **zenz-v3.2-small** (デフォルト、95M/71MB): Zenzai公式モデル。
  希少な文脈の同音異義語に強い。`llama-cpp-azookey` が必要
- **zenz-v3.2-xsmall** (26M/20MB): 軽量版。同様にフォークが必要。
  PKGBUILDのURLを差し替えで同梱可能
- **jinen-v1-xsmall** (26M/30MB): zenz-v2.5データセット学習の互換モデル。
  mainlineのllama.cppで動作 (フォーク不要)。軽量版の代替
- **zenz-v2 / v2.5**: 公式GGUFはv2のみ (90M)。同様にフォークが必要。
  プロンプト形式はv2 (GGUFのgeneral.nameから自動判別)
- 個人変換履歴は ~/.local/share/libcskk/context_ranking_history.bin

## 備考

- モデル・llama.cppがなくてもビルド・動作する (従来SKKとして動作し、
  後からモデルを置けば有効化される)
- ソースは `${startdir}/../../../` のローカルリポジトリを指すため、
  リポジトリの場所を動かす場合はPKGBUILDのsourceを修正すること
- 本家AURの libcskk / fcitx5-cskk と競合する (provides/conflicts設定済み)
