#Requires AutoHotkey v2.0

; ------------------ 結果表示 ------------------
ShowResult(text, savedPath := "") {
    MouseGetPos(&mx, &my)

    resGui := Gui("+AlwaysOnTop +ToolWindow +Resize", "翻訳結果 (画像+原文+訳文をクリップボードにコピー済み)")
    resGui.SetFont("s11", "Yu Gothic UI")
    edit := resGui.Add("Edit", "x10 y10 w440 h220 ReadOnly Wrap VScroll", text)

    hintText := "Esc で閉じます / ウインドウの端をドラッグしてサイズ変更できます"
    if (savedPath != "")
        hintText .= "`n画像を保存しました: " savedPath
    hint := resGui.Add("Text", "x10 y240 w440 cGray", hintText)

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
