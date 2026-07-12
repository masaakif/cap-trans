#Requires AutoHotkey v2.0
#Include <JSON>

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
