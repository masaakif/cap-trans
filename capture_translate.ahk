#Requires AutoHotkey v2.0
#SingleInstance Force
Persistent
#Include <JSON>
CoordMode "Mouse", "Screen"

; ============================================================
;  Alt 2連打 → 範囲キャプチャ → OCR翻訳 (Claude / Gemini 切替可)
;  作者注: この環境(Linuxサンドボックス)には Windows がなく、
;  実機でのテストができていません。文法は丁寧に確認していますが、
;  実行時にエラーが出たら遠慮なく教えてください。
; ============================================================

; ------------------ CONFIG: config.toml から読み込み ------------------
; 同じフォルダの config.toml に provider / APIキー / モデル名 / 翻訳先言語 を設定します。
; (テンプレートは配布ファイルの config.toml を参照してください)

global ConfigPath := A_ScriptDir "\config.toml"
global Config := LoadConfig(ConfigPath)

global Provider    := Config.Get("provider", "claude")
global TargetLang  := Config.Get("target_lang", "日本語")
global DoubleTapMs := Integer(Config.Get("double_tap_ms", 350))

global ClaudeApiKey := Config.Get("claude.api_key", "")
global ClaudeModel  := Config.Get("claude.model", "claude-sonnet-5")
global GeminiApiKey := Config.Get("gemini.api_key", "")
global GeminiModel  := Config.Get("gemini.model", "gemini-flash-latest")

; ------------------ CONFIG ここまで ------------------

global lastAltTime := 0

; ------------------ GDI+ 初期化 (スクリプト全体で1回だけ) ------------------
; 以前はキャプチャのたびに Startup/Shutdown していましたが、これが原因で
; GdiplusShutdown が不正なトークンを渡されクラッシュすることがあったため、
; スクリプト起動時に1回だけ初期化し、終了時に1回だけ後始末する方式に変更しました。
global GdipToken := 0
GdipStartupInput := Buffer(24, 0)
NumPut("UInt", 1, GdipStartupInput, 0)  ; GdiplusVersion = 1
gdipStatus := DllCall("gdiplus\GdiplusStartup", "Ptr*", &GdipToken, "Ptr", GdipStartupInput, "Ptr", 0)
if (gdipStatus != 0 || GdipToken = 0) {
    MsgBox("GDI+ の初期化に失敗しました (status=" gdipStatus ")。`nスクリプトを終了します。", "エラー", "Icon!")
    ExitApp()
}
OnExit(GdipCleanup)
GdipCleanup(*) {
    global GdipToken
    if (GdipToken != 0) {
        DllCall("gdiplus\GdiplusShutdown", "Ptr", GdipToken)
        GdipToken := 0
    }
}

; ------------------ 簡易TOMLパーサー ------------------
; フラットな key = "value" / key = 123 と [section] のみ対応した最小限の実装です。
; 複雑なTOML構文(配列・複数行文字列など)には対応していません。
LoadConfig(path) {
    if !FileExist(path) {
        MsgBox("設定ファイルが見つかりません:`n" path "`n`nconfig.toml を同じフォルダに置いてください。", "エラー", "Icon!")
        ExitApp()
    }

    cfg := Map()
    section := ""

    Loop Read, path, "UTF-8"
    {
        line := Trim(A_LoopReadLine)
        if (line = "" || SubStr(line, 1, 1) = "#")
            continue

        if RegExMatch(line, "^\[(.+)\]$", &m) {
            section := Trim(m[1])
            continue
        }

        key := "", val := ""
        if RegExMatch(line, '^([A-Za-z0-9_]+)\s*=\s*"(.*)"\s*(#.*)?$', &m) {
            key := m[1]
            val := m[2]
        } else if RegExMatch(line, '^([A-Za-z0-9_]+)\s*=\s*([^#]+)', &m) {
            key := m[1]
            val := Trim(m[2])
        } else {
            continue
        }

        fullKey := (section != "") ? section "." key : key
        cfg[fullKey] := val
    }
    return cfg
}

; provider の切替をファイルにも書き戻して次回起動時も保持する
SaveProviderToConfig(p) {
    global ConfigPath
    if !FileExist(ConfigPath)
        return
    content := FileRead(ConfigPath, "UTF-8")
    newContent := RegExReplace(content, 'm)^provider\s*=.*$', 'provider = "' p '"')
    f := FileOpen(ConfigPath, "w", "UTF-8")
    f.Write(newContent)
    f.Close()
}

TraySetIcon("shell32.dll", 44)
A_TrayMenu.Delete()
A_TrayMenu.Add("Provider: Claude", (*) => SetProvider("claude"))
A_TrayMenu.Add("Provider: Gemini", (*) => SetProvider("gemini"))
A_TrayMenu.Add()
A_TrayMenu.Add("終了", (*) => ExitApp())
UpdateTrayCheck()
TrayTip("起動しました", "Alt キーを素早く2回押すと選択モードが始まります。`nドラッグ: 範囲を選んで翻訳 / P: カーソル下のウインドウを丸ごとコピー / T: カーソル下のウインドウを丸ごと翻訳 / Esc: キャンセル / Q: アプリ終了", 1)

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
        x := Min(sx, cx),  y := Min(sy, cy)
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

    finalX := Min(sx, ex),        finalY := Min(sy, ey)
    finalW := Abs(ex - sx),       finalH := Abs(ey - sy)

    if (finalW < 5 || finalH < 5) {
        ToolTip("範囲が小さすぎます")
        SetTimer(() => ToolTip(), -1000)
        return
    }

    Sleep 100 ; オーバーレイが消えるのを待ってからキャプチャ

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

    FinishTranslate(finalX, finalY, finalW, finalH, result)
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
        ToolTip("ウインドウ画像をクリップボードにコピーしました")
        SetTimer(() => ToolTip(), -1200)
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

    FinishTranslate(wx, wy, ww, wh, result)
}

; ------------------ 画面の指定範囲を HBITMAP として取得(共通ヘルパー) ------------------
; 呼び出し側が hBitmap の解放責任を持つ(クリップボードに渡す場合は解放不要)。
CaptureScreenHBITMAP(x, y, w, h) {
    hdcScreen := DllCall("GetDC", "Ptr", 0, "Ptr")
    hdcMem := DllCall("CreateCompatibleDC", "Ptr", hdcScreen, "Ptr")
    hBitmap := DllCall("CreateCompatibleBitmap", "Ptr", hdcScreen, "Int", w, "Int", h, "Ptr")
    hOld := DllCall("SelectObject", "Ptr", hdcMem, "Ptr", hBitmap, "Ptr")
    DllCall("BitBlt", "Ptr", hdcMem, "Int", 0, "Int", 0, "Int", w, "Int", h
        , "Ptr", hdcScreen, "Int", x, "Int", y, "UInt", 0x00CC0020) ; SRCCOPY
    DllCall("SelectObject", "Ptr", hdcMem, "Ptr", hOld)
    DllCall("DeleteDC", "Ptr", hdcMem)
    DllCall("ReleaseDC", "Ptr", 0, "Ptr", hdcScreen)
    return hBitmap
}

; ------------------ 指定範囲を画像としてクリップボードにコピー ------------------
; 失敗時は Error を throw します。
CaptureScreenToClipboard(x, y, w, h) {
    hBitmap := CaptureScreenHBITMAP(x, y, w, h)
    if (hBitmap = 0)
        throw Error("画面のキャプチャに失敗しました。")

    if !DllCall("OpenClipboard", "Ptr", 0) {
        DllCall("DeleteObject", "Ptr", hBitmap)
        throw Error("クリップボードを開けませんでした。")
    }
    DllCall("EmptyClipboard")
    ; CF_BITMAP = 2。SetClipboardData 成功後はクリップボード側がハンドルを
    ; 所有するため、こちら側で DeleteObject してはいけない。
    result := DllCall("SetClipboardData", "UInt", 2, "Ptr", hBitmap, "Ptr")
    DllCall("CloseClipboard")

    if (result = 0) {
        DllCall("DeleteObject", "Ptr", hBitmap)
        throw Error("クリップボードへの書き込みに失敗しました。")
    }
}

; ------------------ 画像+テキストを同時にクリップボードへコピー ------------------
; A_Clipboard への代入は毎回クリップボードの中身を1形式で上書きしてしまうため、
; ここでは Win32 API (OpenClipboard/EmptyClipboard/SetClipboardData) を直接叩き、
; 1回のクリップボード操作の中で「画像(CF_BITMAP)」と「テキスト(CF_UNICODETEXT)」の
; 両方を登録している。貼り付け先のアプリが画像・テキストどちらを受け付けるかに応じて
; 自動的に適切な形式が使われる(例: Wordなら画像、メモ帳ならテキスト)。
CopyImageAndTextToClipboard(hBitmap, text) {
    if !DllCall("OpenClipboard", "Ptr", 0)
        throw Error("クリップボードを開けませんでした。")
    DllCall("EmptyClipboard")

    bitmapOk := false
    if (hBitmap != 0) {
        r1 := DllCall("SetClipboardData", "UInt", 2, "Ptr", hBitmap, "Ptr") ; CF_BITMAP
        bitmapOk := (r1 != 0)
        if !bitmapOk
            DllCall("DeleteObject", "Ptr", hBitmap)
    }

    textOk := false
    if (text != "") {
        byteLen := (StrLen(text) + 1) * 2
        hMem := DllCall("GlobalAlloc", "UInt", 0x0042, "UPtr", byteLen, "Ptr") ; GMEM_MOVEABLE|GMEM_ZEROINIT
        if (hMem != 0) {
            pMem := DllCall("GlobalLock", "Ptr", hMem, "Ptr")
            StrPut(text, pMem, "UTF-16")
            DllCall("GlobalUnlock", "Ptr", hMem)
            r2 := DllCall("SetClipboardData", "UInt", 13, "Ptr", hMem, "Ptr") ; CF_UNICODETEXT
            textOk := (r2 != 0)
            if !textOk
                DllCall("GlobalFree", "Ptr", hMem)
        }
    }

    DllCall("CloseClipboard")

    if (!bitmapOk && !textOk)
        throw Error("画像・テキストともにクリップボードへの書き込みに失敗しました。")
}

; ------------------ 翻訳完了後の後処理 ------------------
; 画像(キャプチャした範囲そのもの)と翻訳結果テキストの両方をクリップボードにコピーしてから
; 結果ウインドウを表示する。クリップボードへのコピーに失敗しても、結果表示は継続する。
FinishTranslate(x, y, w, h, result) {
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
    ShowResult(result)
}

; ------------------ スクリーンショット → PNG (GDI+) ------------------
; 失敗時は Error を throw します。呼び出し側 (StartCapture) で try/catch してください。
CaptureScreenToPng(x, y, w, h, filePath) {
    hBitmap := CaptureScreenHBITMAP(x, y, w, h)

    pBitmap := 0
    DllCall("gdiplus\GdipCreateBitmapFromHBITMAP", "Ptr", hBitmap, "Ptr", 0, "Ptr*", &pBitmap)

    if (pBitmap = 0) {
        DllCall("DeleteObject", "Ptr", hBitmap)
        throw Error("GDI+: ビットマップの作成に失敗しました。")
    }

    clsid := Buffer(16, 0)
    DllCall("ole32\CLSIDFromString", "WStr", "{557CF406-1A04-11D3-9A73-0000F81EF32E}", "Ptr", clsid) ; PNG encoder

    saveStatus := DllCall("gdiplus\GdipSaveImageToFile", "Ptr", pBitmap, "WStr", filePath, "Ptr", clsid, "Ptr", 0)

    DllCall("gdiplus\GdipDisposeImage", "Ptr", pBitmap)
    DllCall("DeleteObject", "Ptr", hBitmap)

    if (saveStatus != 0)
        throw Error("GDI+: PNG保存に失敗しました。(status=" saveStatus ")")
}

; ------------------ Base64エンコード ------------------
Base64EncodeFile(filePath) {
    f := FileOpen(filePath, "r")
    size := f.Length
    buf := Buffer(size)
    f.RawRead(buf, size)
    f.Close()

    outLen := 0
    DllCall("crypt32\CryptBinaryToStringW", "Ptr", buf, "UInt", size, "UInt", 0x40000001, "Ptr", 0, "UInt*", &outLen)
    outBuf := Buffer(outLen * 2)
    DllCall("crypt32\CryptBinaryToStringW", "Ptr", buf, "UInt", size, "UInt", 0x40000001, "Ptr", outBuf, "UInt*", &outLen)
    return StrGet(outBuf, outLen, "UTF-16")
}

; ------------------ AI呼び出し(プロバイダ振り分け) ------------------
TranslateImage(imgPath) {
    global Provider
    b64 := Base64EncodeFile(imgPath)
    promptText := BuildPrompt()

    if (Provider = "claude")
        return CallClaude(b64, promptText)
    else
        return CallGemini(b64, promptText)
}

BuildPrompt() {
    global TargetLang
    p := "この画像に写っている文章を読み取ってください。`n"
    p .= "出力は次の形式で、読み取った原文と翻訳の両方を必ず含めてください。前置きや余計な説明は不要です。`n`n"
    p .= "----- 原文 -----`n"
    p .= "(ここに画像から読み取った原文をそのまま記載)`n`n"
    p .= "----- 翻訳(" TargetLang ") -----`n"
    p .= "(ここに" TargetLang "への翻訳を記載)`n`n"
    p .= "画像内に文章が見つからない場合は「文字が検出できませんでした」とだけ返してください。"
    return p
}

CallClaude(b64, promptText) {
    global ClaudeApiKey, ClaudeModel

    payloadMap := Map(
        "model", ClaudeModel,
        "max_tokens", 1024,
        "messages", [
            Map(
                "role", "user",
                "content", [
                    Map("type", "image", "source", Map("type", "base64", "media_type", "image/png", "data", b64)),
                    Map("type", "text", "text", promptText)
                ]
            )
        ]
    )
    payload := JSON.stringify(payloadMap)

    reqFile := A_Temp "\req_" A_TickCount ".json"
    respFile := A_Temp "\resp_" A_TickCount ".json"
    WriteUtf8(reqFile, payload)

    cmd := 'curl.exe -s -X POST "https://api.anthropic.com/v1/messages"'
        . ' -H "x-api-key: ' ClaudeApiKey '"'
        . ' -H "anthropic-version: 2023-06-01"'
        . ' -H "content-type: application/json"'
        . ' --data-binary "@' reqFile '"'
        . ' -o "' respFile '"'

    RunWait(cmd, , "Hide")
    respText := FileRead(respFile, "UTF-8")
    FileDelete(reqFile)
    FileDelete(respFile)

    try {
        parsed := JSON.parse(respText)
        if parsed.Has("content") && parsed["content"].Length > 0 {
            firstContent := parsed["content"][1]
            if firstContent.Has("text")
                return firstContent["text"]
        }
    } catch as err {
        return "エラー: 応答のJSON解析に失敗しました。`n`n生の応答:`n" SubStr(respText, 1, 500)
    }

    return "エラー: 応答を解析できませんでした。`n`n生の応答:`n" SubStr(respText, 1, 500)
}

CallGemini(b64, promptText) {
    global GeminiApiKey, GeminiModel

    payloadMap := Map(
        "contents", [
            Map(
                "parts", [
                    Map("inline_data", Map("mime_type", "image/png", "data", b64)),
                    Map("text", promptText)
                ]
            )
        ]
    )
    payload := JSON.stringify(payloadMap)

    reqFile := A_Temp "\req_" A_TickCount ".json"
    respFile := A_Temp "\resp_" A_TickCount ".json"
    WriteUtf8(reqFile, payload)

    url := "https://generativelanguage.googleapis.com/v1beta/models/" GeminiModel ":generateContent?key=" GeminiApiKey

    cmd := 'curl.exe -s -X POST "' url '"'
        . ' -H "content-type: application/json"'
        . ' --data-binary "@' reqFile '"'
        . ' -o "' respFile '"'

    RunWait(cmd, , "Hide")
    respText := FileRead(respFile, "UTF-8")
    FileDelete(reqFile)
    FileDelete(respFile)

    try {
        parsed := JSON.parse(respText)
        if parsed.Has("candidates") && parsed["candidates"].Length > 0 {
            firstCandidate := parsed["candidates"][1]
            if firstCandidate.Has("content") && firstCandidate["content"].Has("parts") && firstCandidate["content"]["parts"].Length > 0 {
                firstPart := firstCandidate["content"]["parts"][1]
                if firstPart.Has("text")
                    return firstPart["text"]
            }
        }
    } catch as err {
        return "エラー: 応答のJSON解析に失敗しました。`n`n生の応答:`n" SubStr(respText, 1, 500)
    }

    return "エラー: 応答を解析できませんでした。`n`n生の応答:`n" SubStr(respText, 1, 500)
}

WriteUtf8(path, text) {
    f := FileOpen(path, "w", "UTF-8")
    f.Write(text)
    f.Close()
}

; ------------------ 結果表示 ------------------
ShowResult(text) {
    MouseGetPos(&mx, &my)

    resGui := Gui("+AlwaysOnTop +ToolWindow +Resize", "翻訳結果 (画像+原文+訳文をクリップボードにコピー済み)")
    resGui.SetFont("s11", "Yu Gothic UI")
    edit := resGui.Add("Edit", "x10 y10 w440 h220 ReadOnly Wrap VScroll", text)
    hint := resGui.Add("Text", "x10 y240 w440 cGray", "Esc で閉じます / ウインドウの端をドラッグしてサイズ変更できます")

    resGui.OnEvent("Escape", (*) => resGui.Destroy())
    resGui.OnEvent("Close", (*) => resGui.Destroy())
    resGui.OnEvent("Size", ResizeResultGui)

    ; ウインドウサイズ変更に合わせてEditボックスと下部テキストを追従させる
    ResizeResultGui(GuiObj, MinMax, Width, Height) {
        if (MinMax = -1) ; 最小化時は何もしない
            return
        margin := 10
        editH := Height - 60
        if (editH < 40)
            editH := 40
        edit.Move(margin, margin, Width - margin * 2, editH)
        hint.Move(margin, margin + editH + 10, Width - margin * 2)
    }

    px := mx - 230
    py := my - 140
    resGui.Show("x" px " y" py " w460 h270")
}
