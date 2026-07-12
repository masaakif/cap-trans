#Requires AutoHotkey v2.0
#Include <Config>

; ------------------ トレイアイコン・メニュー設定 ------------------
TraySetIcon("shell32.dll", 44)
A_TrayMenu.Delete()
A_TrayMenu.Add("Provider: Claude", (*) => SetProvider("claude"))
A_TrayMenu.Add("Provider: Gemini", (*) => SetProvider("gemini"))
A_TrayMenu.Add()
A_TrayMenu.Add("終了", (*) => ExitApp())
UpdateTrayCheck()
TrayTip("起動しました",
    "Alt キーを素早く2回押すと選択モードが始まります。`nドラッグ: 範囲を選んで翻訳 / P: カーソル下のウインドウを丸ごとコピー / T: カーソル下のウインドウを丸ごと翻訳 / Esc: キャンセル / Q: アプリ終了",
    1)

SetProvider(p) {
    global Provider
    Provider := p
    SaveProviderToConfig(p)
    UpdateTrayCheck()
    TrayTip("切替", "使用するAIを " p " に切り替えました。(config.toml にも保存しました)", 1)
}

UpdateTrayCheck() {
    global Provider
    A_TrayMenu.Uncheck("Provider: Claude")
    A_TrayMenu.Uncheck("Provider: Gemini")
    A_TrayMenu.Check(Provider = "claude" ? "Provider: Claude" : "Provider: Gemini")
}
