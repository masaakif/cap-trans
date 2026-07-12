#Requires AutoHotkey v2.0
#SingleInstance Force
Persistent
CoordMode "Mouse", "Screen"

; ------------------ ライブラリ読み込み ------------------
#Include <JSON>
#Include <Config>
#Include <Capture>
#Include <SaveImage>
#Include <Translation>
#Include <UI>

; ============================================================
;  Alt 2連打 → 範囲キャプチャ → OCR翻訳 (Claude / Gemini 切替可)
;  作者注: この環境(Linuxサンドボックス)には Windows がなく、
;  実機でのテストができていません。文法は丁寧に確認していますが、
;  実行時にエラーが出たら遠慮なく教えてください。
; ============================================================

; ------------------ CONFIG: config.toml から読み込み ------------------
global ConfigPath := A_ScriptDir "\config.toml"
global Config := LoadConfig(ConfigPath)

global Provider := Config.Get("provider", "claude")
global TargetLang := Config.Get("target_lang", "日本語")
global DoubleTapMs := Integer(Config.Get("double_tap_ms", 350))

global ClaudeApiKey := Config.Get("claude.api_key", "")
global ClaudeModel := Config.Get("claude.model", "claude-sonnet-5")
global GeminiApiKey := Config.Get("gemini.api_key", "")
global GeminiModel := Config.Get("gemini.model", "gemini-flash-latest")

global SaveDir := ResolveSaveDir(Config.Get("save_dir", ""))
MsgBox("SaveDir: " SaveDir)
; ------------------ CONFIG ここまで ------------------

global lastAltTime := 0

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

; ------------------ ホットキー: Alt 2連打 ------------------
*LAlt:: {
    global lastAltTime, DoubleTapMs
    now := A_TickCount
    if (now - lastAltTime <= DoubleTapMs) {
        lastAltTime := 0
        StartCapture()
    } else {
        lastAltTime := now
    }
}

; ------------------ 範囲選択 ------------------
StartCapture() {
    global ClaudeApiKey, GeminiApiKey, Provider

    if (Provider = "claude" && ClaudeApiKey = "") {
        MsgBox("config.toml の [claude] api_key が設定されていません。", "エラー", "Icon!")
        return
    }
    if (Provider = "gemini" && GeminiApiKey = "") {
        MsgBox("config.toml の [gemini] api_key が設定されていません。", "エラー", "Icon!")
        return
    }

    dim := Gui("+AlwaysOnTop -Caption +ToolWindow +E0x08000000")
    dim.BackColor := "000000"
    dim.Show("x0 y0 w" A_ScreenWidth " h" A_ScreenHeight " NoActivate")
    WinSetTransparent(90, dim)

    sel := Gui("+AlwaysOnTop -Caption +ToolWindow +E0x08000000")
    sel.BackColor := "00FF99"
    WinSetTransparent(140, sel)

    ; 画面全体を覆った dim ウインドウにマウス入力を強制キャプチャさせる。
    ; これにより、選択中のクリック/移動イベントはカーソル位置に関わらず
    ; 必ずこのウインドウに送られ、下にあるウインドウには一切届かなくなる。
    DllCall("SetCapture", "Ptr", dim.Hwnd)

    cancelled := false
    quitRequested := false
    mode := ""  ; "drag" / "window-copy" / "window-translate"

    ; 操作の種類を待つ:
    ;   マウスをドラッグ         → 範囲選択して翻訳(従来通り)
    ;   ドラッグせずに P を押す  → カーソル位置のウインドウを丸ごとクリップボードにコピー
    ;   ドラッグせずに T を押す  → カーソル位置のウインドウを丸ごと翻訳
    ;   Esc                      → キャンセル
    ;   Q                        → アプリ終了
    while true {
        if GetKeyState("q", "P") {
            quitRequested := true
            break
        }
        if GetKeyState("Escape", "P") {
            cancelled := true
            break
        }
        if GetKeyState("p", "P") {
            mode := "window-copy"
            break
        }
        if GetKeyState("t", "P") {
            mode := "window-translate"
            break
        }
        if GetKeyState("LButton", "P") {
            mode := "drag"
            break
        }
        Sleep 10
    }

    if (mode != "drag") {
        ; ドラッグ以外(P/T/キャンセル/終了)はここでオーバーレイを片付けて終わり
        DllCall("ReleaseCapture")
        dim.Destroy()
        sel.Destroy()
        Sleep 50 ; オーバーレイが完全に消えるのを待つ(カーソル下のウインドウ判定のため)

        if (quitRequested)
            ExitApp()
        if (cancelled) {
            ToolTip("キャンセルしました")
            SetTimer(() => ToolTip(), -1000)
            return
        }
        if (mode = "window-copy") {
            HandleWholeWindow("copy")
            return
        }
        if (mode = "window-translate") {
            HandleWholeWindow("translate")
            return
        }
        return
    }

    ; ---- ここから従来通りのドラッグ範囲選択 ----
    MouseGetPos(&sx, &sy)
    sel.Show("x" sx " y" sy " w1 h1 NoActivate")

    while GetKeyState("LButton", "P") {
        if GetKeyState("q", "P") {
            quitRequested := true
            break
        }
        if GetKeyState("Escape", "P") {
            cancelled := true
            break
        }
        MouseGetPos(&cx, &cy)
        x := Min(sx, cx), y := Min(sy, cy)
        w := Max(Abs(cx - sx), 1), h := Max(Abs(cy - sy), 1)
        sel.Move(x, y, w, h)
        Sleep 10
    }
    MouseGetPos(&ex, &ey)

    DllCall("ReleaseCapture")
    dim.Destroy()
    sel.Destroy()

    if (quitRequested)
        ExitApp()

    if (cancelled) {
        ToolTip("キャンセルしました")
        SetTimer(() => ToolTip(), -1000)
        return
    }

    finalX := Min(sx, ex), finalY := Min(sy, ey)
    finalW := Abs(ex - sx), finalH := Abs(ey - sy)

    if (finalW < 5 || finalH < 5) {
        ToolTip("範囲が小さすぎます")
        SetTimer(() => ToolTip(), -1000)
        return
    }

    Sleep 100 ; オーバーレイが消えるのを待ってからキャプチャ

    ; ドラッグ選択の場合、単一の「対象ウインドウ」は厳密には存在しないため、
    ; ファイル名用に選択終了時のカーソル位置にあるウインドウのタイトルを代用する。
    windowTitle := GetWindowTitleUnderCursor()

    imgPath := A_Temp "\capture_" A_TickCount ".png"
    try {
        CaptureScreenToPng(finalX, finalY, finalW, finalH, imgPath)
    } catch as err {
        ToolTip()
        MsgBox("画面キャプチャに失敗しました:`n" err.Message, "エラー", "Icon!")
        return
    }

    ToolTip("翻訳中… (" Provider ")")
    result := TranslateImage(imgPath)
    ToolTip()
    FileDelete(imgPath)

    FinishTranslate(finalX, finalY, finalW, finalH, result, windowTitle)
}

; ------------------ カーソル位置のウインドウを取得 ------------------
; オーバーレイを破棄した後に呼ぶこと(自分自身のウインドウを拾わないため)。
GetWholeWindowRect(&x, &y, &w, &h, &hwndOut) {
    MouseGetPos(&mx, &my, &rawHwnd)
    if (rawHwnd = 0)
        throw Error("カーソル位置にウインドウが見つかりませんでした。")

    root := DllCall("GetAncestor", "Ptr", rawHwnd, "UInt", 2, "Ptr") ; GA_ROOT = 2
    if (root = 0)
        root := rawHwnd

    WinGetPos(&wx, &wy, &ww, &wh, "ahk_id " root)
    x := wx, y := wy, w := ww, h := wh
    hwndOut := root
}

; ------------------ カーソル位置のウインドウを丸ごとコピー/翻訳 ------------------
HandleWholeWindow(action) {
    global Provider

    try {
        GetWholeWindowRect(&wx, &wy, &ww, &wh, &hwnd)
    } catch as err {
        MsgBox("対象ウインドウを特定できませんでした:`n" err.Message, "エラー", "Icon!")
        return
    }

    if (ww < 5 || wh < 5) {
        MsgBox("対象ウインドウのサイズを取得できませんでした。", "エラー", "Icon!")
        return
    }

    windowTitle := ""
    try
        windowTitle := WinGetTitle("ahk_id " hwnd)

    ; 対象ウインドウを前面に出し、確実に描画された状態でキャプチャする
    try WinActivate("ahk_id " hwnd)
    Sleep 200

    if (action = "copy") {
        try {
            CaptureScreenToClipboard(wx, wy, ww, wh)
        } catch as err {
            MsgBox("画像のコピーに失敗しました:`n" err.Message, "エラー", "Icon!")
            return
        }
        try {
            savedPath := SaveCaptureFile(wx, wy, ww, wh, windowTitle)
        } catch as err {
            MsgBox("画像の保存に失敗しました:`n" err.Message, "エラー", "Icon!")
            return
        }
        msg := "ウインドウ画像をクリップボードにコピーしました"
        if (savedPath != "")
            msg .= "`n保存先: " savedPath
        ToolTip(msg)
        SetTimer(() => ToolTip(), -1500)
        return
    }

    ; action = "translate"
    imgPath := A_Temp "\capture_" A_TickCount ".png"
    try {
        CaptureScreenToPng(wx, wy, ww, wh, imgPath)
    } catch as err {
        MsgBox("画面キャプチャに失敗しました:`n" err.Message, "エラー", "Icon!")
        return
    }

    ToolTip("翻訳中… (" Provider ")")
    result := TranslateImage(imgPath)
    ToolTip()
    FileDelete(imgPath)

    FinishTranslate(wx, wy, ww, wh, result, windowTitle)
}

; ------------------ 翻訳完了後の後処理 ------------------
; 画像(キャプチャした範囲そのもの)と翻訳結果テキストの両方をクリップボードにコピーしてから
; 結果ウインドウを表示する。クリップボードへのコピーに失敗しても、結果表示は継続する。
FinishTranslate(x, y, w, h, result, windowTitle := "") {
    hBitmap := 0
    try {
        hBitmap := CaptureScreenHBITMAP(x, y, w, h)
        CopyImageAndTextToClipboard(hBitmap, result)
    } catch as err {
        if (hBitmap != 0)
            DllCall("DeleteObject", "Ptr", hBitmap)
        ToolTip("クリップボードへのコピーに失敗しました: " err.Message)
        SetTimer(() => ToolTip(), -1500)
    }
    savedPath := SaveCaptureFile(x, y, w, h, windowTitle)
    if (savedPath != "") {
        ToolTip("画像を保存しました:`n" savedPath)
        SetTimer(() => ToolTip(), -1500)
    }
    ShowResult(result, savedPath)
}
