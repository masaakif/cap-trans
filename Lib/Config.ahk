#Requires AutoHotkey v2.0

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

; save_dir に書けるプレースホルダーを実際のフォルダパスへ置換する
ResolveSaveDir(raw) {
    if (raw = "")
        return ""
    dir := raw
    
    picturesPath := ""
    try {
        ; より正確で推奨される User Shell Folders からピクチャフォルダを取得
        picturesPath := RegRead("HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders", "My Pictures")
    } catch {
        picturesPath := A_MyDocuments "\..\Pictures"
    }

    dir := StrReplace(dir, "%PICTURES%", picturesPath)
    dir := StrReplace(dir, "%DESKTOP%", A_Desktop)
    dir := StrReplace(dir, "%DOCUMENTS%", A_MyDocuments)
    try {
        dir := StrReplace(dir, "%USERPROFILE%", EnvGet("USERPROFILE"))
    }

    ; パス内の「..」(相対表記)を解消し、GDI+が正しく保存できるよう完全な絶対パスに正規化する
    buf := Buffer(260 * 2)
    DllCall("GetFullPathNameW", "Str", dir, "UInt", 260, "Ptr", buf, "Ptr", 0)
    dir := StrGet(buf, "UTF-16")

    return dir
}
