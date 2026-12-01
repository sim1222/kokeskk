#!/bin/bash
# fcitx5-cskk (文脈適応型変換フォーク) のビルド・インストールスクリプト
#
# 構成:
#   - libcskk (libcskk.so / libcskk.h / cskk.pc / rules / モデル) → /usr/local
#     (XDGデータディレクトリ既定値に /usr/local/share が含まれるため、
#      rules とモデルは fcitx5・libcskk 両方から自動的に見つかる)
#   - fcitx5-cskk アドオン (fcitx5-cskk.so / cskk.conf) → /usr
#     (fcitx5 はアドオンライブラリを /usr/lib/fcitx5 から検索する)
#
# 使い方:
#   ./install.sh                     # システムインストール (要sudo)
#   ./install.sh --user              # ユーザーインストール (~/.local、sudo不要)
#   ./install.sh --model model.bin   # N-gramモデルを指定してインストール
#   ./install.sh --skip-model        # モデルのインストールをスキップ
#   ./install.sh --no-install        # ビルドのみ (インストールしない)
#
# 必要ツール: cargo, rustc, cbindgen (cargo install cbindgen), cmake, ninja,
#             fcitx5開発パッケージ (fcitx5, Fcitx5Core pkg-config)

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Ensure submodules (cskk, fcitx5-cskk) are present for fresh clones.
if [ ! -f "$REPO_ROOT/cskk/Cargo.toml" ] || [ ! -f "$REPO_ROOT/fcitx5-cskk/CMakeLists.txt" ]; then
  git -C "$REPO_ROOT" submodule update --init --recursive
fi
LIBCSKK_PREFIX="${LIBCSKK_PREFIX:-/usr/local}"
FCITX_PREFIX="${FCITX_PREFIX:-/usr}"
MODEL_PATH="${MODEL_PATH:-/tmp/opencode/zenz/jinen-v1-xsmall-Q5_K_M.gguf}"
INSTALL=1
INSTALL_MODEL=1
USER_INSTALL=0
PREV_ARG=""

for arg in "$@"; do
  case "$arg" in
    --no-install) INSTALL=0 ;;
    --skip-model) INSTALL_MODEL=0 ;;
    --user) USER_INSTALL=1 ;;
    --model) ;; # 次の引数で処理
    *) if [ "$PREV_ARG" = "--model" ]; then MODEL_PATH="$arg"; fi ;;
  esac
  PREV_ARG="$arg"
done

if [ "$USER_INSTALL" = 1 ]; then
  # ユーザーインストール: すべて~/.local配下。sudoは不要。
  # - アドオンconf・入力メソッド・モデル・ルールはXDGデータディレクトリ
  #   (~/.local/share) から自動的に見つかる
  # - アドオンライブラリは fcitx5 起動時に FCITX_ADDON_DIRS で指定する
  #   (システムアドオンは組み込みパスから引き続き読み込まれる)
  # - libcskk.so は fcitx5-cskk.so の RUNPATH に埋め込まれるため ldconfig 不要
  LIBCSKK_PREFIX="${LIBCSKK_USER_PREFIX:-$HOME/.local}"
  FCITX_PREFIX="${FCITX_PREFIX_OVERRIDE:-$HOME/.local}"
fi

# 書き込み先に応じてsudoを使う (書けるならsudo不要)
pick_sudo() {
  local dir="$1"
  if mkdir -p "$dir" 2>/dev/null && [ -w "$dir" ]; then
    echo ""
  else
    echo "sudo"
  fi
}

echo "== [1/4] libcskk をビルド (capi feature) =="
cd "$REPO_ROOT/cskk"
cargo build --release -p cskk --features capi

echo "== [2/4] libcskk を ${LIBCSKK_PREFIX} にインストール =="
SUDO="$(pick_sudo "$LIBCSKK_PREFIX")"
if [ "$INSTALL" = 1 ]; then
  $SUDO mkdir -p "$LIBCSKK_PREFIX/lib/pkgconfig" "$LIBCSKK_PREFIX/include" \
    "$LIBCSKK_PREFIX/share/libcskk"
  $SUDO cp target/release/libcskk.so "$LIBCSKK_PREFIX/lib/"
  # ヘッダは権限のない場所に書けないため一旦テンポラリに生成してからコピーする
  HEADER_TMP="$(mktemp)"
  (cd cskk && cbindgen --config cbindgen.toml --output "$HEADER_TMP")
  $SUDO cp "$HEADER_TMP" "$LIBCSKK_PREFIX/include/libcskk.h"
  rm -f "$HEADER_TMP"
  $SUDO tee "$LIBCSKK_PREFIX/lib/pkgconfig/cskk.pc" >/dev/null <<EOF
prefix=$LIBCSKK_PREFIX
libdir=\${prefix}/lib
includedir=\${prefix}/include

Name: cskk
Description: CSKK build with context-aware candidate ranking
Version: 4.0.0
Libs: -L\${libdir} -lcskk
Cflags: -I\${includedir}
EOF
  # libcskkのルール (libcskkの検索パス: XDGデータディレクトリの libcskk/rules)
  $SUDO cp -r assets/rules "$LIBCSKK_PREFIX/share/libcskk/rules"
  # /usr/local/lib は Arch Linux 等ではリンカキャッシュに含まれないため、
  # ld.so.conf.d に登録する (fcitx5-cskk.so が libcskk.so を解決できるように)
  if [ "$LIBCSKK_PREFIX" = "/usr/local" ] && [ -d /etc/ld.so.conf.d ]; then
    $SUDO tee /etc/ld.so.conf.d/libcskk.conf >/dev/null <<< "/usr/local/lib"
  fi
  if [ "$INSTALL_MODEL" = 1 ]; then
    if [ -f "$MODEL_PATH" ]; then
      $SUDO cp "$MODEL_PATH" "$LIBCSKK_PREFIX/share/libcskk/zenz.gguf"
      echo "   zenzモデルをインストールしました: $MODEL_PATH"
    else
      echo "   警告: モデルが見つかりません ($MODEL_PATH)。"
      echo "   HuggingFaceからzenz系GGUF (jinen-v1-xsmall等) をダウンロードして配置してください。"
      echo "   (モデルがなくても従来のSKKとして動作します)"
    fi
  fi
  if [ "$SUDO" = "sudo" ]; then
    $SUDO ldconfig
  fi
fi

echo "== [3/4] fcitx5-cskk をビルド =="
cd "$REPO_ROOT/fcitx5-cskk"
export PKG_CONFIG_PATH="$LIBCSKK_PREFIX/lib/pkgconfig"
BUILD_DIR="$REPO_ROOT/fcitx5-cskk/build"
# fcitx5はアドオンライブラリをFCITX_ADDON_DIRS (通常/usr/lib/fcitx5) から
# 検索するため、システムプレフィックスのときはfcitx5のシステムパスへ
# インストールする。カスタムプレフィックスの場合は通常インストールを行い、
# 実行時にFCITX_ADDON_DIRSで指定する (スクリプト末尾の出力を参照)。
SYS_PATHS_OPT=()
if [ "$FCITX_PREFIX" = "/usr" ] || [ "$FCITX_PREFIX" = "/usr/local" ]; then
  SYS_PATHS_OPT=(-DFCITX_INSTALL_USE_FCITX_SYS_PATHS=ON)
fi
cmake -B "$BUILD_DIR" -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_INSTALL_PREFIX="$FCITX_PREFIX" \
  "${SYS_PATHS_OPT[@]}"
cmake --build "$BUILD_DIR" -j"$(nproc)"

echo "== [4/4] fcitx5-cskk を ${FCITX_PREFIX} にインストール =="
if [ "$INSTALL" = 1 ]; then
  SUDO="$(pick_sudo "$FCITX_PREFIX")"
  $SUDO cmake --install "$BUILD_DIR"
  $SUDO ldconfig 2>/dev/null || true
fi

cat <<EOF

== インストール完了 ==
EOF

if [ "$USER_INSTALL" = 1 ]; then
  cat <<EOF

次の手順 (ユーザーインストール):
  1. fcitx5にアドオンの場所を伝えるため、fcitx5起動時に環境変数が必要:
       export FCITX_ADDON_DIRS="\$HOME/.local/lib/fcitx5"
       fcitx5 -rd
     デスクトップセッションから自動起動している場合は、以下を
     ~/.config/environment.d/cskk.conf に書いて再ログイン:
       FCITX_ADDON_DIRS=%h/.local/lib/fcitx5
  2. 入力メソッドに cskk を追加 (fcitx5-configtool → Input Method)
  3. 変換効率のための設定 (fcitx5-configtool → Addons → Cskk → 設定):
       - Context-aware candidate ranking: ON (デフォルトON)
       - ContextAwareRankingModelPath: 空 (XDG自動検索)
  4. 動作確認: 「私は今日は三」に続けて「K a i Space」と入力し、
     「回」が第1候補になれば文脈ランキングが有効です。

  注意: 以前にシステム (/usr) へインストールしている場合は、
  ユーザーインストールと競合するため削除を推奨:
       sudo rm /usr/lib/fcitx5/fcitx5-cskk.so /usr/share/fcitx5/addon/cskk.conf
  個人変換履歴は ~/.local/share/libcskk/context_ranking_history.bin に
  自動保存され、変換のたびに学習されます。
EOF
else
  cat <<EOF

次の手順:
  1. fcitx5を再起動:
       fcitx5 -rd
  2. 入力メソッドに cskk を追加 (fcitx5-configtool → Input Method)
  3. 変換効率のための設定 (fcitx5-configtool → Addons → Cskk → 設定):
       - Context-aware candidate ranking: ON (デフォルトON)
       - ContextAwareZenzModelPath: 空 (XDG自動検索 libcskk/zenz.gguf)
  4. 動作確認: 「私は今日は三」に続けて「K a i Space」と入力し、
     「回」が第1候補になれば文脈ランキングが有効です。

  個人変換履歴は ~/.local/share/libcskk/context_ranking_history.bin に
  自動保存され、変換のたびに学習されます。
EOF
fi

if [ "$INSTALL" = 1 ] && [ "${SYS_PATHS_OPT[0]:-}" = "" ] && [ ! -d "$FCITX_PREFIX/lib/fcitx5" ]; then
  cat <<EOF

  注意: カスタムプレフィックス ($FCITX_PREFIX) にインストールしました。
  fcitx5にアドオンを認識させるには、fcitx5起動時に以下が必要です:
     FCITX_ADDON_DIRS=$FCITX_PREFIX/lib/fcitx5 fcitx5 -rd
EOF
fi
