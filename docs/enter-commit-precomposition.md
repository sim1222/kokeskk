# ▽モードでの Enter 確定

ひらがな入力中に `Shift+K`、`a` の順に押すと `▽か` が表示される。
この状態で Enter を押すと `か` が確定し、通常入力に戻る。libcskk が
Enter を処理済みとして返すため、Fcitx はアプリに改行を送らない。
通常入力で次に押す Enter はアプリに渡る。確定できる文字がない状態では、
Enter で通常入力に戻る。

同梱の `default` と `azik` では、すべての `▽` モードで Enter
（`Return`）は `Ctrl+J` と同じように動作する。通常の読み入力と送り仮名
入力では、ひらがな・カタカナ・半角カタカナの入力モードに合わせて確定する。
略語入力では、入力した文字を ASCII で確定する。

各ルールの `rule.toml` で、これらのモードに対応する
`[pre_composition.*]`、`[pre_composition_okurigana.*]`、`[abbreviation.*]`
の各セクションに、既存の `C-j` と同じ命令列を `Return` に割り当てる。
たとえば、ひらがなの読み入力では以下の行を使う。

```toml
"Return" = ["ForceKanaConvert(Hiragana)", "ConfirmAs(Hiragana)", "ChangeCompositionMode(Direct)"]
```

辞書登録中の `▽` では、最初の Enter で読みを登録欄に確定して、登録欄の
通常入力に戻る。次の Enter は登録欄に文字があれば登録を完了し、空なら
登録を取り消して元の読み入力に戻る。たとえば登録欄に未変換の `▽k`
だけがあるときは、最初の Enter で `▽k` が消え、次の Enter で登録が
取り消される。

ユーザーのルールを使う場合は、その `rule.toml` の該当セクションにも
同様に `Return` を割り当て、Fcitx の CSKK アドオンの設定を再読み込みする。
ルールの探索では `$XDG_DATA_HOME/libcskk/rules` が優先される。
