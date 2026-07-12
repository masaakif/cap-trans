#Requires AutoHotkey v2.0

; ------------------ キャプチャ画像をファイルとして保存 ------------------
; 保存先は config.toml の save_dir で指定する。空なら何もしない。
; 成功時は保存先フルパス、失敗/未設定時は "" を返す(呼び出し側は任意にツールチップ表示)。
SaveCaptureFile(x, y, w, h, windowTitle) {
    global SaveDir
    MsgBox("SaveDir: " SaveDir)
    if (SaveDir = "")
        return ""

    try {
        if !DirExist(SaveDir)
            DirCreate(SaveDir)

        title := SanitizeFilename(windowTitle)
        timestamp := A_YYYY "_" A_MM "_" A_DD "_" A_Hour "_" A_Min "_" A_Sec
        filename := title "_" timestamp ".png"
        fullPath := SaveDir "\" filename

        CaptureScreenToPng(x, y, w, h, fullPath)
        return fullPath
    } catch as err {
        ToolTip("画像の保存に失敗しました: " err.Message)
        SetTimer(() => ToolTip(), -1500)
        return ""
    }
}

; ファイル名として使えない文字を置き換え、長さも制限する
SanitizeFilename(name) {
    if (name = "")
        name := "capture"
    name := RegExReplace(name, '[\\/:*?"<>|]', "_")
    name := RegExReplace(name, "[\r\n\t]", " ")
    name := Trim(name)
    if (name = "")
        name := "capture"
    if (StrLen(name) > 80)
        name := SubStr(name, 1, 80)
    return name
}

; 現在のマウスカーソル位置にあるウインドウのタイトルを取得する(取得できなければ空文字)
GetWindowTitleUnderCursor() {
    MouseGetPos(&mx, &my, &rawHwnd)
    if (rawHwnd = 0)
        return ""
    root := DllCall("GetAncestor", "Ptr", rawHwnd, "UInt", 2, "Ptr") ; GA_ROOT = 2
    if (root = 0)
        root := rawHwnd
    try
        return WinGetTitle("ahk_id " root)
    catch
        return ""
}
