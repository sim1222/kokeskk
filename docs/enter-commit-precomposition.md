# ▽モードでの Enter 確定

ひらがな入力中に `Shift+K`、`a` の順に押すと `▽か` が表示される。
この状態で Enter を押すと `か` が確定し、通常入力に戻る。libcskk が
Enter を処理済みとして返すため、Fcitx はアプリに改行を送らない。
通常入力で次に押す Enter はアプリに渡る。確定できるかながない状態では、
Enter で通常入力に戻る。

この動作は libcskk の `rule.toml` の `[pre_composition.hiragana]` で
定義する。同梱の `default` と `azik` では、Enter（`Return`）に
`Ctrl+J` と同じ命令列を割り当てる。

```toml
"Return" = ["ForceKanaConvert(Hiragana)", "ConfirmAs(Hiragana)", "ChangeCompositionMode(Direct)"]
```

辞書登録中の `▽` では、最初の Enter で登録欄に読みを確定し、通常入力に
戻った登録欄で次の Enter を押すと登録が完了する。

ユーザーのルールを使う場合は、その `rule.toml` の
`[pre_composition.hiragana]` に同じ行を入れ、Fcitx の CSKK アドオンの
設定を再読み込みする。ルールの探索では `$XDG_DATA_HOME/libcskk/rules`
が優先される。
