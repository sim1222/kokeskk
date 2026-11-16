# Arch Linux パッケージ (libcskk-koke / fcitx5-cskk-koke)

文脈適応型変換フォークのPKGBUILD群。ローカルのgitリポジトリ
(../../.. にある cskk / fcitx5-cskk) からビルドする。

## ビルド・インストール手順

```bash
cd packaging/arch

# 1. (推奨) N-gramモデルを同梱する場合: モデルを配置
#    生成方法は cskk/tools/README.md (fetch_corpus.sh → build_ngram_model)
cp /path/to/context_ngram_model.bin libcskk-koke/

# 2. libcskk-koke をビルド・インストール
cd libcskk-koke
makepkg -si

# 3. fcitx5-cskk-koke をビルド・インストール
cd ../fcitx5-cskk-koke
makepkg -si

# 4. fcitx5を再起動して設定
fcitx5 -rd
#    fcitx5-configtool → Input Method → cskk を追加
#    fcitx5-configtool → Addons → Cskk → 設定:
#      Context-aware candidate ranking = ON
#      ContextAwareRankingModelPath = 空 (/usr/share/libcskk/ から自動検索)
```

## パッケージ内容

| パッケージ | ファイル |
|---|---|
| libcskk-koke | /usr/lib/libcskk.so, /usr/include/libcskk.h, /usr/lib/pkgconfig/cskk.pc, /usr/share/libcskk/rules/, (モデル同梱時) /usr/share/libcskk/context_ngram_model.bin |
| fcitx5-cskk-koke | /usr/lib/fcitx5/fcitx5-cskk.so, /usr/lib/fcitx5/qt6/libfcitx5-cskk-config.so, /usr/share/fcitx5/... |

## 備考

- モデルを同梱しなくてもビルド・インストールは成功する
  (文脈ランキングが無効の従来SKKとして動作。後から
  /usr/share/libcskk/context_ngram_model.bin を置けば有効化される)
- 個人変換履歴は ~/.local/share/libcskk/context_ranking_history.bin
- ソースは `${startdir}/../../../` のローカルリポジトリを指すため、
  リポジトリの場所を動かす場合はPKGBUILDのsourceを修正すること
- 本家AURの libcskk / fcitx5-cskk と競合する (provides/conflicts設定済み)
