#Requires AutoHotkey v2.0

; ------------------ GDI+ 初期化 (モジュールロード時に自動実行) ------------------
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
        try {
            DllCall("gdiplus\GdiplusShutdown", "Ptr", GdipToken)
        }
        GdipToken := 0
    }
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
    DllCall("crypt32\CryptBinaryToStringW", "Ptr", buf, "UInt", size, "UInt", 0x40000001, "Ptr"
        , outBuf, "UInt*", &outLen)
    return StrGet(outBuf, outLen, "UTF-16")
}
