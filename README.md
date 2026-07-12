# Alt2連打 範囲キャプチャ翻訳ツール

Alt キーを素早く2回押すと画面の範囲選択が始まり、選択した範囲の画像を
Claude または Gemini API に送って「文字起こし＋翻訳」を一度に行います。

> **お断り**: このコードは Windows 実機のない環境で書いたため、実行テストは
> できていません。動かしてみて挙動がおかしい箇所があれば教えてください。

---

## 必要なもの

- Windows 10 (1803以降) または Windows 11 ※`curl.exe` が標準搭載されているバージョン
- [AutoHotkey v2](https://www.autohotkey.com/) ※**ビルドするマシンだけ**インストールすればOK。
  完成した .exe を実行する側のPCにはインストール不要です（Ahk2Exeがランタイムを同梱するため）。
- Claude を使う場合: [console.anthropic.com](https://console.anthropic.com/) のAPIキー
- Gemini を使う場合: [Google AI Studio](https://aistudio.google.com/apikey) のAPIキー

---

## セットアップ手順

### 1. config.toml を編集する

`capture_translate.ahk`（ビルド後は `.exe`）と**同じフォルダ**に `config.toml` を置きます。
テンプレートはそのまま同梱しているので、`api_key` の部分だけ書き換えればOKです。

```toml
provider = "claude"       # "claude" または "gemini"
target_lang = "日本語"     # 翻訳先言語
double_tap_ms = 350       # Alt 2連打の判定間隔(ミリ秒)

[claude]
api_key = "sk-ant-ここに貼り付け"
model = "claude-sonnet-5"

[gemini]
api_key = "AIzaSy-ここに貼り付け"
model = "gemini-flash-latest"
```

- Claude のキーは [console.anthropic.com](https://console.anthropic.com/) から発行
- Gemini のキーは [Google AI Studio](https://aistudio.google.com/apikey) から発行
- 使わない方のプロバイダは `api_key` を空文字 `""` のままでも起動できます(そちらを選んだ時だけエラーになります)

起動後もタスクトレイアイコンを右クリックすれば Claude ⇔ Gemini をいつでも切替できます(切替結果は `config.toml` の `provider` にも自動で保存されるので、次回起動時も引き継がれます)。

> ⚠️ `config.toml` にはAPIキーが平文で入ります。他人と共有したりGitなどにコミットしたりしないよう注意してください。

### 3. .exe にビルドする

1. AutoHotkey v2 をインストールすると、一緒に「Ahk2Exe」が入ります。
2. `capture_translate.ahk` を右クリック → **「Compile Script」**（または Ahk2Exe を起動して
   スクリプトをドラッグ＆ドロップし「Convert」をクリック）。
3. 同じフォルダに `capture_translate.exe` が生成されます。これが配布可能な単体exeです。

コマンドラインでビルドする場合:
```
"C:\Program Files\AutoHotkey\Compiler\Ahk2Exe.exe" /in capture_translate.ahk /out capture_translate.exe
```

### 4. 実行する

`capture_translate.exe` をダブルクリックすると、タスクトレイに常駐します。

1. **Alt キーを素早く2回**押す
2. 画面が少し暗くなるので、翻訳したい範囲をドラッグして選択
3. 選択範囲でマウスを離すと自動でキャプチャ→AIに送信
4. 数秒後、翻訳結果がポップアップで表示（同時にクリップボードにもコピー済み）
5. Esc または適当な場所をクリックでポップアップを閉じる

キャンセルしたい場合は、ドラッグ中に Esc を押してください。

---

## 既知の注意点・カスタマイズしたい点

- **Alt単体の挙動**: `*LAlt::` でAltキーを完全にフックしているため、単押しでの
  メニューフォーカス移動（従来のWindowsの挙動）は無効になります。副作用が気になる場合は
  ホットキーを `RAlt` に変更するか、別のキー（例: `CapsLock`）に変更してください。
- **JSON解析は簡易実装**: 正規表現でレスポンスの `text` フィールドを抜き出しているため、
  非常に特殊な文字列（ネストした引用符など）が返ってきた場合に稀に解析ミスする可能性があります。
  安定運用したい場合は JSON.ahk 等のライブラリ導入を検討してください。
- **料金**: 画像＋テキストのAPIリクエストのため、呼び出しごとに数円程度のAPI利用料がかかります。
- **プライバシー**: 選択した範囲の画像はそのままAIプロバイダのサーバーに送信されます。
  機密情報が写るスクリーンショットの取り扱いにはご注意ください。
- **モデル名**: `ClaudeModel` / `GeminiModel` は将来的にモデルが変わる可能性があるため、
  エラーが出た場合は最新のモデル名に書き換えてください。

---

## ファイル構成

- `capture_translate.ahk` — 本体スクリプト（これをビルドしてexe化）
- `config.toml` — 設定ファイル（APIキー・使用AI・翻訳先言語など。**exeと同じフォルダに置く**）
- `README.md` — この説明書
