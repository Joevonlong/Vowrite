// Edit the three language columns here. Rebuild with node scripts/website/render.cjs
const {generate,meta,stable,beta,primary} = require('./pages.cjs')
const strings={
  "texts": `tr|说中文，回英文消息|Reply in English, speaking Chinese|Auf Chinesisch sprechen, auf Englisch antworten
how|在 iPhone 键盘左上角点 To English 选择译文语言。翻译时按住话筒说话，原地松手会取消。|Tap To English at the top left of the iPhone keyboard to choose a language. Hold the mic while speaking. Releasing in place cancels.|Tippe oben links auf der iPhone-Tastatur auf To English und wähle die Zielsprache. Halte das Mikrofon beim Sprechen gedrückt. Lässt du los, ohne nach oben zu wischen, wird abgebrochen.
steps|按住话筒说中文/上滑到翻译区/松手，译文写入输入框/核对后自己点发送|Hold the mic and speak Chinese/Slide up to Translate/Release to insert the translation/Check the text and tap Send|Mikrofon halten und Chinesisch sprechen/Zum Übersetzen nach oben wischen/Loslassen, um den Text einzufügen/Übersetzung prüfen und selbst senden
mac|Mac 翻译请按 ⌃ ⌥ ⇧ 空格开始，再按一次结束。|On Mac, press ⌃ ⌥ ⇧ Space to translate. Press again to finish.|Am Mac startest und beendest du die Übersetzung mit ⌃ ⌥ ⇧ Leertaste.
stats|种目标语言/个云端文字服务/个文字模型预设|target languages/cloud text services/text model presets|Zielsprachen/Cloud-Textdienste/Textmodell-Voreinstellungen
scope|语音模型先转写，文字模型再翻译。地区变体合并计算，云端预设按模型 ID 去重。能说哪些语言取决于识别模型，翻译质量因语言和模型而异。|A speech model transcribes first. Your text model translates the transcript. Regional variants count once, as do repeated cloud model IDs. Spoken languages depend on the speech model. Translation quality varies.|Das Sprachmodell transkribiert, das Textmodell übersetzt. Regionale Varianten und identische Cloud-Modell-IDs zählen jeweils einmal. Das Modell bestimmt, welche Sprachen erkannt werden. Die Übersetzungsqualität kann variieren.
list|查看全部目标语言|All target languages|Alle Zielsprachen
langs|英语、中文、日语、韩语、德语、法语、西班牙语、意大利语、葡萄牙语、俄语、阿拉伯语、印地语、泰语、越南语、荷兰语、波兰语、瑞典语、土耳其语|English, Chinese, Japanese, Korean, German, French, Spanish, Italian, Portuguese, Russian, Arabic, Hindi, Thai, Vietnamese, Dutch, Polish, Swedish, Turkish|Englisch, Chinesisch, Japanisch, Koreanisch, Deutsch, Französisch, Spanisch, Italienisch, Portugiesisch, Russisch, Arabisch, Hindi, Thai, Vietnamesisch, Niederländisch, Polnisch, Schwedisch, Türkisch
meaning|明天六点以后我在家。|I’ll be home after six tomorrow.|Morgen bin ich ab sechs zu Hause.
you|你说|You say|Du sagst
ctrl|暂停/重播/播放|Pause/Replay/Play|Pause/Wiederholen/Abspielen
picker|切换示例译文|Try another translation|Übersetzung wechseln
title|说出想法，直接写进 App。|Speak your mind. Type by voice.|Was du sagst, wird Text.
sub|Vowrite 在 Mac 和 iPhone 上把口述整理成消息、邮件和笔记。|Vowrite turns speech into messages, emails and notes on Mac and iPhone.|Mit Vowrite diktierst du auf Mac und iPhone Nachrichten, E-Mails und Notizen.
status|适用于 Mac 和 iOS|For Mac and iOS|Für Mac und iOS
nav|使用场景/翻译/模型/费用/帮助/下载 Mac 版|Examples/Translation/Models/Pricing/Help/Download for Mac|Beispiele/Übersetzen/Modelle/Kosten/Hilfe/Für Mac laden
tools|切换语言/菜单/切换明暗/浏览器推荐|Language/Menu/Switch theme/Browser suggestion|Sprache/Menü/Farbschema wechseln/Browserempfehlung
reply|约好时间，改口也能说清/点一下话筒，像平时聊天那样说，点 Finish 结束。自动整理通常能去掉口头语，保留最后确认的时间。/四档整理，As is 保留原话/发送前可以再改/七点半，老地方见。|Set a time, even if you change your mind/Tap the mic and speak naturally. Tap Finish to remove fillers and keep the corrected time./Four cleanup levels, including As is/Edit before sending/See you at our usual spot at seven thirty.|Die Uhrzeit direkt beim Diktieren korrigieren/Tippe aufs Mikrofon und sprich ganz normal. Tippe auf Finish. Das Modell kann Füllwörter entfernen und die korrigierte Uhrzeit übernehmen./Vier Bearbeitungsstufen, „As is“ behält den Wortlaut bei/Du kannst vor dem Senden nachbessern/Um halb acht am üblichen Treffpunkt.
mail|用一封邮件通知改期/在写作场景中选 Email，用快捷键开始和结束听写。口述的时间和地点会整理成分段邮件。/补上称呼和落款/发送前核对时间与收件人/周五改到下午三点，会议室不变。|Reschedule a meeting by email/Choose Email in Writing. Use the shortcut to start and stop dictation, turning a quick update into a structured draft./Greeting and sign-off included/Check the time and recipients/Friday’s meeting moves to 3 pm in the same room.|Eine Terminänderung per E-Mail/Wähle unter Writing die Option Email. Starte und beende das Diktat per Tastenkürzel, damit aus deiner kurzen Ansage ein gegliederter Entwurf wird./Mit Anrede und Grußformel/Uhrzeit und Empfänger prüfen/Der Termin am Freitag wird auf 15 Uhr verlegt, der Raum bleibt gleich.
formal|把讨论要点写进项目提案/将光标放进文档，选 Rewrite 整理零散的口述。先说明试点范围，再写验收标准。/词典可收录项目术语/核对数字后再提交/在两家门店试行四周，以等待时间评估成效。|Turn a discussion into a proposal/Place the cursor in your document. Use Rewrite to organize rough notes into a paragraph with a scope and a measure of success./Save project terms in Dictionary/Verify figures before sharing/Run a pilot in two stores for four weeks and measure waiting times.|Vom Gespräch zum Projektvorschlag/Setze den Cursor ins Dokument. Mit Rewrite wird aus einzelnen Gedanken ein Absatz mit Umfang und Erfolgskriterium./Projektbegriffe im Dictionary speichern/Zahlen vor der Freigabe prüfen/Vier Wochen in zwei Filialen testen und Wartezeiten messen.
ideas|趁灵感还在，记下拍摄清单/在键盘的铅笔旁选 Notes，点铅笔说出想法。说完点 Finish，让相关细节归到一起。/可指定分条记录/写入正在编辑的笔记/清晨去河边，拍倒影，录鸟鸣。|Capture a shot list on the go/Choose Notes beside the pencil, then tap the pencil to dictate. Tap Finish to organize your ideas./Ask for a list/Write into the open note/Visit the river at dawn, film reflections and record birdsong.|Eine Idee für den nächsten Dreh/Wähle neben dem Stift Notes und tippe zum Diktieren auf den Stift. Mit Finish ordnest du deine Ideen./Auf Wunsch als Liste/Direkt in die offene Notiz schreiben/Früh zum Fluss, Spiegelungen filmen und Vogelstimmen aufnehmen.
prompt|请 AI 规划周末行程/选择 Prompt for AI，说出预算、目的和限制。整理后的指令会写进对话框。/保留预算和备选条件/确认后自行提交/两天亲子游，预算 100 欧元，雨天也有备选。|Brief AI on a weekend trip/Choose Prompt for AI. Dictate a budget, goals and constraints to draft a prompt in the chat box./Include rainy-day alternatives/Review and submit yourself/A two-day family trip for €100, with a plan for rain.|Ein klarer Auftrag für die KI/Wähle Prompt for AI. Nenne Budget, Ziele und Bedingungen, damit im Chat ein konkreter Auftrag steht./Alternativen bei Regen einplanen/Selbst prüfen und absenden/Zwei Tage mit Kindern für 100 Euro, auch bei Regen.
note|周末计划/嗯，周六去湖边野餐。/周六去湖边野餐。|Weekend plans/Um, picnic by the lake on Saturday./Picnic by the lake on Saturday.|Wochenendpläne/Ähm, am Samstag am See picknicken./Am Samstag am See picknicken.
mini|喝什么？/嗯，一杯燕麦拿铁，谢谢。/一杯燕麦拿铁，谢谢！|What would you like?/Um, an oat latte, please./An oat latte, please!|Was darf’s sein?/Ähm, einen Haferlatte, bitte./Einen Haferlatte, bitte!
ask|周末出游/带孩子玩两天，一百欧，下雨怎么办？/规划两天亲子游，预算 100 欧元。请提供雨天备选。|Weekend trip/Two days with the kids, a hundred euros. What if it rains?/Plan a two-day family trip for €100. Include a rainy-day alternative.|Wochenendausflug/Zwei Tage mit den Kindern, hundert Euro. Und wenn es regnet?/Plane zwei Tage mit Kindern für 100 Euro. Nenne auch eine Alternative bei Regen.
model|语音识别和文字整理，分别选择/两端共 19 个内置云服务，部分兼做两步。填入自己的 API 密钥，按用量直接向服务商付费。/语音识别 · 8 个服务，14 个预设/整理与翻译 · 16 个服务，31 个预设/Mac 另可连接 Ollama 或 MLX Server 在本地整理文字。自填模型和兼容接口单列，不计入 45 个云端预设。|Choose speech and text models separately/19 cloud services across both platforms. Some handle both steps. Bring your API key and pay providers directly for usage./Speech recognition · 8 services, 14 presets/Editing and translation · 16 services, 31 presets/Mac also supports local editing with Ollama or MLX Server. Custom models and endpoints are separate from the 45 cloud presets.|Spracherkennung und Textbearbeitung getrennt wählen/19 Cloud-Dienste auf beiden Plattformen. Einige übernehmen beide Schritte. Hinterlege deinen API-Schlüssel und bezahle die Nutzung direkt beim Anbieter./Spracherkennung · 8 Dienste, 14 Voreinstellungen/Text und Übersetzung · 16 Dienste, 31 Voreinstellungen/Am Mac kannst du Texte auch lokal mit Ollama oder MLX Server bearbeiten. Eigene Modelle und Schnittstellen zählen nicht zu den 45 Cloud-Voreinstellungen.
qa|支持哪些语言？/App 界面有中文和英文。可译成 18 种语言，能听懂哪些语言取决于识别模型。/翻译用的是哪家模型？/语音服务先识别，所选文字服务的模型再翻译。场景可指定其他文字模型。|Which languages are supported?/The app interface is in English and Chinese. Choose from 18 translation languages. Speech support depends on your model./Which model translates my words?/Your chosen text model translates the transcript. A scene can override the default model.|Welche Sprachen stehen zur Wahl?/Die App ist auf Englisch und Chinesisch verfügbar. Es gibt 18 Zielsprachen. Welche Sprachen erkannt werden, hängt vom Modell ab./Welches Modell übersetzt?/Dein gewähltes Textmodell übersetzt das Transkript. Für einzelne Szenen kannst du ein anderes Modell festlegen.
foot|动画为操作示意，示例文字已预设。|Animations illustrate the controls using sample text.|Die Animationen zeigen die Bedienung anhand von Beispieltexten.`,
  "demo": {
    "reply": [
      "¿A qué hora quedamos?",
      "Pues a las siete… no, mejor a las siete y media, donde siempre.",
      "A las siete y media, donde siempre."
    ],
    "mail": [
      "Unser Termin am Freitag",
      "Hallo zusammen, wir treffen uns am Freitag erst um drei, gleicher Raum. Viele Grüße, Lea.",
      "Hallo zusammen,\n\nwir treffen uns am Freitag erst um 15 Uhr. Der Raum bleibt gleich.\n\nViele Grüße\nLea"
    ],
    "formal": [
      "Pilot proposal",
      "Two stores, four weeks. Let’s see if people wait less.",
      "We propose a four-week pilot in two stores. To assess its impact, we will compare waiting times before and after the pilot."
    ],
    "ideas": [
      "撮影メモ",
      "朝早く川に行って、水面の映り込みを撮ろう。あと、鳥の声も録っておこう。",
      "・早朝に川へ行く\n・水面の映り込みを撮る\n・鳥の声を録る"
    ]
  },
  "copy": `
































|Your first dictation|第一次听写|Dein erstes Diktat|
|Download Vowrite for Mac.|下载 Mac 版 Vowrite。|Lade Vowrite für den Mac.|
|Connect an AI provider with your API key.|填入自己的 API 密钥，接上 AI 服务。|Verbinde einen KI-Dienst mit deinem API-Schlüssel.|
|Press ⌃ ⇧ Space, speak, then press it again to finish.|按 ⌃ ⇧ 空格开始说话，再按一次结束。|Drück ⌃ ⇧ Leertaste, sprich und drück die Tasten erneut.|
|Cost and privacy|费用与隐私|Kosten und Datenschutz|
|Vowrite is free. You pay your cloud provider directly for any billable usage.|Vowrite 免费。云端用量如有费用，直接付给服务商。|Vowrite ist kostenlos. Kostenpflichtige Nutzung rechnet dein Cloud-Anbieter direkt mit dir ab.|
|Your Mac stores your dictation history. You choose which services process your audio and text.|听写历史保存在 Mac 上。录音和文字交给哪家服务处理，由你选择。|Dein Verlauf liegt auf deinem Mac. Du wählst, welche Dienste deine Aufnahmen und Texte verarbeiten.|
|Where your data goes|了解数据去向|Mehr zum Datenschutz|
|Common questions|常见问题|Häufige Fragen|
|Can I try it without paying?|能免费试用吗？|Kann ich es kostenlos ausprobieren?|
|Groq offers limited free transcription. Check your account limits before recording.|Groq 提供有限的免费识别额度，录音前请先查看账户限额。|Groq bietet ein kostenloses Kontingent für Spracherkennung. Prüfe vorher dein Limit.|
|What if the shortcut is taken?|快捷键冲突怎么办？|Was tun, wenn das Kürzel belegt ist?|
|Set a different shortcut under Settings → Recording → Keyboard Shortcuts.|在「设置 → 录音 → 快捷键」换一组组合键。|Wähle unter „Settings → Recording → Keyboard Shortcuts“ eine andere Kombination.|
|Can I get the iPhone keyboard?|iPhone 版怎么下载？|Wie bekomme ich die iPhone-Tastatur?|
||||
|Who receives my recordings and text?|录音和文字会发给谁？|Wer erhält meine Aufnahmen und Texte?|
|Your speech provider receives audio. If you use cloud editing, your writing provider also receives the transcript.|录音发给你选的语音识别服务商。使用云端整理时，写作服务商也会收到转写文字。|Der Sprachdienst erhält deine Aufnahme. Bei der Bearbeitung in der Cloud geht das Transkript an deinen Schreibdienst.|
## 下载
|English|简体中文|Deutsch|
|---|---|---|
|Vowrite for Mac|下载 Mac 版|Vowrite für Mac|
|Free & open source · macOS 14+ · Apple silicon|免费开源 · macOS 14+ · Apple 芯片|Quelloffen & gratis · macOS 14+ · Apple-Chip|
||||
|Beta|测试版|Betaversion|
|Bring your own AI provider.|需自行接入 AI 服务。|Du brauchst einen eigenen KI-Anbieter.|
|Install on your Mac|在 Mac 上安装|Installation|
|Open the downloaded DMG.|打开下载好的 DMG 文件。|Öffne die geladene DMG-Datei.|
|Drag Vowrite into Applications.|把 Vowrite 拖进「应用程序」。|Zieh Vowrite in den Ordner „Programme“.|
|Open Vowrite from Applications, then allow microphone and accessibility access.|从「应用程序」启动 Vowrite，允许使用麦克风和辅助功能。|Öffne Vowrite aus „Programme“ und erlaube den Zugriff auf Mikrofon und Bedienungshilfen.|
|Vowrite for iPhone|iPhone 版|Vowrite fürs iPhone|
|The iPhone version isn’t available for public download yet. Developers can build the app and keyboard from source in Xcode.|iPhone 版目前还不能公开下载。开发者可用 Xcode 从源码编译 App 和键盘。|Die iPhone-Version steht derzeit nicht öffentlich zum Download bereit. Mit Xcode kannst du App und Tastatur aus dem Quellcode bauen.|
|Source on GitHub|查看 GitHub 源码|Quellcode auf GitHub|
## 费用
|English|简体中文|Deutsch|
|---|---|---|
|What will I pay?|用 Vowrite 要花多少钱？|Was kostet Vowrite?|
|Vowrite is free. You pay your cloud provider directly for any billable usage.|Vowrite 免费。云端用量如有费用，直接付给服务商。|Vowrite ist kostenlos. Kostenpflichtige Nutzung rechnet dein Cloud-Anbieter direkt mit dir ab.|
|Speech recognition is usually billed by audio length. Text editing may cost extra, depending on the model and text length.|语音识别通常按录音时长计费。文字整理可能另计，取决于模型和文本长度。|Spracherkennung kostet meist pro Audiominute. Für die Textbearbeitung können je nach Modell und Textlänge weitere Kosten anfallen.|
|Start with Groq’s free allowance|先用 Groq 的免费额度|Mit Groqs Freikontingent starten|
|Create a Groq API key and choose Groq under Models and keys. Add the key and dictate a short message. Free limits depend on your model and account.|创建 Groq API 密钥，在「模型和密钥」里选 Groq，填入密钥后试说一句。免费额度取决于模型和账户。|Erstelle einen Groq-API-Schlüssel und wähle Groq unter „Models and keys“. Füge den Schlüssel hinzu und diktiere eine kurze Nachricht. Das Freikontingent hängt von Modell und Konto ab.|
|Create a Groq key|创建 Groq 密钥|Groq-Schlüssel erstellen|
|Check free limits|查看免费额度|Freikontingent prüfen|
|Official rates|官方费率|Preise der Anbieter|
## 帮助
|English|简体中文|Deutsch|
|---|---|---|
|Help|帮助|Hilfe|
|On this page|本页目录|Auf dieser Seite|
|First-time setup|首次设置|Erste Schritte|
|Open Models and keys. Choose a plan, then add the API key from your provider. The Groq plan uses one key for speech recognition and editing.|打开「模型和密钥」，选择方案，再填入服务商提供的 API 密钥。选 Groq 方案，一把密钥就能完成识别和整理。|Öffne „Models and keys“, wähle einen Tarif und füge deinen API-Schlüssel hinzu. Bei Groq reicht ein Schlüssel für Spracherkennung und Überarbeitung.|
|Mac permissions|Mac 权限|Berechtigungen am Mac|
|Check that a text field is active. In macOS System Settings → Privacy & Security, allow Microphone for recording and Accessibility for inserting text.|先点进输入框。打开 macOS「系统设置 → 隐私与安全性」，允许麦克风用于录音，允许辅助功能用于插入文字。|Klicke in ein Textfeld. Erlaube unter „Systemeinstellungen → Datenschutz & Sicherheit“ den Mikrofonzugriff zum Aufnehmen und die Bedienungshilfen zum Einfügen.|
|Mac shortcuts|Mac 快捷键|Tastenkürzel am Mac|
|Press ⌃ ⇧ Space to dictate. Press it again to stop.|按 ⌃ ⇧ 空格开始听写，再按一次结束。|Mit ⌃ ⇧ Leertaste startest und beendest du ein Diktat.|
|Change either shortcut under Settings → Recording → Keyboard Shortcuts. Turn on push-to-talk to record only while you hold the keys.|在「设置 → 录音 → 快捷键」修改听写和翻译组合键。开启「按住说话」后，按住录音，松开就结束。|Unter „Settings → Recording → Keyboard Shortcuts“ kannst du beide Kürzel ändern. Mit „Push to Talk“ nimmst du nur auf, solange du die Tasten hältst.|
|Translation|翻译|Übersetzen|
|Choose your target under Languages → Translation. On Mac, press ⌃ ⌥ ⇧ Space to start translating and the same keys to stop.|在「语言 → 翻译」里选目标语言。Mac 按 ⌃ ⌥ ⇧ 空格开始翻译，再按同一组键结束。|Wähle die Zielsprache unter „Languages → Translation“. Am Mac startest und beendest du die Übersetzung mit ⌃ ⌥ ⇧ Leertaste.|
|iPhone keyboard gestures|iPhone 键盘手势|Gesten auf dem iPhone|
||||
|Tap the mic, speak and tap Finish to dictate. To translate, hold the mic while speaking, swipe up and release. Release without swiping to cancel.|轻点话筒开始听写，说完点「完成」。翻译时按住话筒说话，上滑松手提交，原地松手取消。|Tippe zum Diktieren aufs Mikrofon und zum Beenden auf „Finish“. Zum Übersetzen halte das Mikrofon beim Sprechen gedrückt, wische nach oben und lass los. Ohne Wischen brichst du ab.|
|Writing styles|写作场景|Passend zum Anlass|
|On Mac, open Writing to choose a scene. Press Control and the scene number to switch while you work.|在 Mac 上打开「写作」选择场景。写作时也能按 Control 加场景编号切换。|Öffne am Mac „Writing“ und wähle einen Schreibstil. Mit Control und der zugehörigen Ziffer wechselst du den Stil.|
|On the iPhone keyboard, tap the scene name beside the pencil to switch styles. Tap the pencil itself to record in that style.|在 iPhone 键盘上，点铅笔旁的场景名切换写作场景。点铅笔本身就按当前场景录音。|Tippe auf der iPhone-Tastatur neben dem Stift auf den Namen, um den Schreibstil zu wechseln. Ein Tipp auf den Stift startet die Aufnahme in diesem Stil.|
|Where your data goes|了解数据去向|Mehr zum Datenschutz|
|Your speech provider receives audio. If you use cloud editing, your writing provider also receives the transcript.|录音发给你选的语音识别服务商。使用云端整理时，写作服务商也会收到转写文字。|Der Sprachdienst erhält deine Aufnahme. Bei der Bearbeitung in der Cloud geht das Transkript an deinen Schreibdienst.|
|Vowrite saves audio in a temporary file and may keep a failed recording for another try. History contains both the original transcript and edited text.|录音写入临时文件，失败时可能保留录音以便重试。历史记录里有原文和整理后的文字。|Die Aufnahme liegt in einer temporären Datei und kann nach einem Fehler für einen neuen Versuch erhalten bleiben. Der Verlauf enthält Original und Ergebnis.|
|With Groq + MLX Server, your Mac edits the text locally. Groq still receives the audio. Check the provider’s policy for retention periods.|使用 Groq + MLX Server 时，Mac 在本地整理文字，录音仍发给 Groq。云端保留期限请查服务商的政策。|Mit Groq + MLX Server überarbeitet dein Mac den Text lokal. Groq erhält weiterhin die Aufnahme. Für die Aufbewahrungsfrist gilt die Regelung des Anbieters.|
|Common questions|常见问题|Häufige Fragen|
|Why didn’t my text appear?|为什么没写进输入框？|Warum fehlt mein Text?|
|Click in an editable text field, check Accessibility access and try again. You can also copy the text from History.|点进可编辑的输入框，检查辅助功能权限后再试。也可以从历史记录里复制文字。|Klicke in ein Textfeld und prüfe die Bedienungshilfen. Du kannst den Text auch aus dem Verlauf kopieren.|
|Do I need a second API key?|需要两把 API 密钥吗？|Brauche ich zwei API-Schlüssel?|
|One key is enough for Groq. If you choose two cloud providers, add a key for each.|用 Groq 方案，一把就够。若用两家云服务，需分别填写密钥。|Bei Groq genügt ein Schlüssel. Bei zwei Cloud-Diensten brauchst du für jeden einen eigenen.|`,
  "note": "<div class=\"device mac note\" data-kind=\"note\" aria-hidden=\"true\" data-phase=\"result\"><div class=\"lid\"><div class=\"desktop\"><div class=\"bar\"><b>Notes</b> File　 Edit　 View　 Window <span><svg viewBox=\"0 0 30 12\" style=\"width:3.4cqi;height:1.55cqi\"><rect x=\"1\" y=\"1\" width=\"25\" height=\"10\" rx=\"3\" fill=\"none\" stroke=\"currentColor\"/><rect x=\"3\" y=\"3\" width=\"20\" height=\"6\" rx=\"1\" fill=\"currentColor\"/></svg></span></div><div class=\"window\"><div class=\"toolbar\"><i></i><i></i><i></i><span>Notes</span></div><div class=\"doc\"><strong>Weekend plans</strong><div class=\"written\"><span>Picnic by the lake on Saturday.</span><i></i></div></div></div><aside class=\"say\"><small>You say</small>Um, picnic by the lake on Saturday.</aside><div class=\"keys\"><kbd>⌃</kbd><kbd>⇧</kbd><kbd>Space</kbd></div><div class=\"record\"><i>×</i><span class=\"wave\"><i style=\"--h:8;--i:0\"></i><i style=\"--h:16;--i:1\"></i><i style=\"--h:24;--i:2\"></i><i style=\"--h:14;--i:3\"></i><i style=\"--h:30;--i:4\"></i><i style=\"--h:20;--i:5\"></i><i style=\"--h:34;--i:6\"></i><i style=\"--h:18;--i:7\"></i><i style=\"--h:26;--i:8\"></i><i style=\"--h:12;--i:9\"></i><i style=\"--h:20;--i:10\"></i><i style=\"--h:9;--i:11\"></i><i style=\"--h:8;--i:12\"></i><i style=\"--h:16;--i:13\"></i><i style=\"--h:24;--i:14\"></i><i style=\"--h:14;--i:15\"></i></span><b><svg class=\"\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\" aria-hidden=\"true\"><path d=\"M4 12l5 5L20 5\"/></svg></b></div><div class=\"process\"><i>×</i> ◌ Transcribing <b>Use original</b></div></div></div><div class=\"base\"></div></div>",
  "mail": "<div class=\"device mac mail\" data-kind=\"mail\" aria-hidden=\"true\" data-phase=\"result\"><div class=\"lid\"><div class=\"desktop\"><div class=\"bar\"><b>Mail</b> File　 Edit　 View　 Window <span><svg viewBox=\"0 0 30 12\" style=\"width:3.4cqi;height:1.55cqi\"><rect x=\"1\" y=\"1\" width=\"25\" height=\"10\" rx=\"3\" fill=\"none\" stroke=\"currentColor\"/><rect x=\"3\" y=\"3\" width=\"20\" height=\"6\" rx=\"1\" fill=\"currentColor\"/></svg></span></div><div class=\"window\"><div class=\"toolbar\"><i></i><i></i><i></i><span>New Message</span></div><div class=\"to\">To　 <b>Team</b></div><div class=\"doc\"><strong>Friday’s meeting</strong><div class=\"written\"><span>Hi team,\n\nFriday’s meeting is moving to 3 pm. Same room.\n\nThanks!</span><i></i></div></div></div><aside class=\"say\"><small>You say</small>Tell the team Friday’s meeting is moving to three, same room, thanks.</aside><div class=\"keys\"><kbd>⌃</kbd><kbd>⇧</kbd><kbd>Space</kbd></div><div class=\"record\"><i>×</i><span class=\"wave\"><i style=\"--h:8;--i:0\"></i><i style=\"--h:16;--i:1\"></i><i style=\"--h:24;--i:2\"></i><i style=\"--h:14;--i:3\"></i><i style=\"--h:30;--i:4\"></i><i style=\"--h:20;--i:5\"></i><i style=\"--h:34;--i:6\"></i><i style=\"--h:18;--i:7\"></i><i style=\"--h:26;--i:8\"></i><i style=\"--h:12;--i:9\"></i><i style=\"--h:20;--i:10\"></i><i style=\"--h:9;--i:11\"></i><i style=\"--h:8;--i:12\"></i><i style=\"--h:16;--i:13\"></i><i style=\"--h:24;--i:14\"></i><i style=\"--h:14;--i:15\"></i></span><b><svg class=\"\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\" aria-hidden=\"true\"><path d=\"M4 12l5 5L20 5\"/></svg></b></div><div class=\"process\"><i>×</i> ◌ Transcribing <b>Use original</b></div></div></div><div class=\"base\"></div></div>",
  "prompt": "<div class=\"device mac prompt\" data-kind=\"prompt\" aria-hidden=\"true\" data-phase=\"result\"><div class=\"lid\"><div class=\"desktop\"><div class=\"bar\"><b>Chat</b> File　 Edit　 View　 Window <span><svg viewBox=\"0 0 30 12\" style=\"width:3.4cqi;height:1.55cqi\"><rect x=\"1\" y=\"1\" width=\"25\" height=\"10\" rx=\"3\" fill=\"none\" stroke=\"currentColor\"/><rect x=\"3\" y=\"3\" width=\"20\" height=\"6\" rx=\"1\" fill=\"currentColor\"/></svg></span></div><div class=\"window\"><div class=\"toolbar\"><i></i><i></i><i></i><span>New chat</span></div><div class=\"doc\"><strong>Plan a weekend</strong><div class=\"written\"><span>Plan a two-day family trip for €100. Include a park each day and a rainy-day alternative.</span><i></i></div></div></div><aside class=\"say\"><small>You say</small>Two days with the kids, a hundred euros, a park each day. Oh, what if it rains?</aside><div class=\"keys\"><kbd>⌃</kbd><kbd>⇧</kbd><kbd>Space</kbd></div><div class=\"record\"><i>×</i><span class=\"wave\"><i style=\"--h:8;--i:0\"></i><i style=\"--h:16;--i:1\"></i><i style=\"--h:24;--i:2\"></i><i style=\"--h:14;--i:3\"></i><i style=\"--h:30;--i:4\"></i><i style=\"--h:20;--i:5\"></i><i style=\"--h:34;--i:6\"></i><i style=\"--h:18;--i:7\"></i><i style=\"--h:26;--i:8\"></i><i style=\"--h:12;--i:9\"></i><i style=\"--h:20;--i:10\"></i><i style=\"--h:9;--i:11\"></i><i style=\"--h:8;--i:12\"></i><i style=\"--h:16;--i:13\"></i><i style=\"--h:24;--i:14\"></i><i style=\"--h:14;--i:15\"></i></span><b><svg class=\"\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\" aria-hidden=\"true\"><path d=\"M4 12l5 5L20 5\"/></svg></b></div><div class=\"process\"><i>×</i> ◌ Transcribing <b>Use original</b></div></div></div><div class=\"base\"></div></div>",
  "phone": "<div aria-hidden=\"true\" class=\"device phone translate\" data-kind=\"translate\" data-phase=\"result\"><div class=\"case\"><div class=\"glass\"><div class=\"status\"><i></i><span><svg viewBox=\"0 0 64 14\" style=\"width:16cqi;height:4cqi\" fill=\"currentColor\"><path d=\"M1 9h3v4H1zm5-3h3v7H6zm5-3h3v10h-3zm5-2h3v12h-3zm6 3q9-8 18 0l-2 2q-7-6-14 0zm4 4q5-5 10 0l-2 2q-3-3-6 0zm3 3q2-2 4 0l-2 2Z\"/><rect x=\"44\" y=\"2\" width=\"17\" height=\"10\" rx=\"3\" stroke=\"currentColor\" fill=\"none\"/><rect x=\"46\" y=\"4\" width=\"12\" height=\"6\" rx=\"1\"/><path d=\"M63 5v4\" stroke=\"currentColor\"/></svg></span></div><div class=\"contact\"><svg class=\"\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\" aria-hidden=\"true\"><path d=\"m15 4-8 8 8 8\"/></svg><i class=\"avatar\">M</i><b>Mira</b><svg class=\"\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\" aria-hidden=\"true\"><rect x=\"2\" y=\"6\" width=\"14\" height=\"12\" rx=\"3\"/><path d=\"m16 10 6-4v12l-6-4\"/></svg></div><div class=\"thread\"><div class=\"incoming\">Can I stop by tomorrow?</div><div class=\"sent\">I’ll be home after six tomorrow.</div></div><aside class=\"say\"><small>You say</small>明天六点以后我在家。</aside><div class=\"compose\"><span class=\"plus\">+</span><div class=\"field\"><span class=\"empty\">Message</span><span class=\"entered\">I’ll be home after six tomorrow.</span><span class=\"send\"><svg class=\"\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\" aria-hidden=\"true\"><path d=\"M12 19V5m-6 6 6-6 6 6\" stroke-width=\"2.6\"/></svg></span></div><i class=\"finger\"></i></div><div class=\"kb\"><div class=\"idle\"><div class=\"lang\"><svg class=\"\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\" aria-hidden=\"true\"><path d=\"M4 3h16v14h-6l-4 4v-4H3V3Z M9 14l3-8 3 8m-5-3h4\"/></svg> To English ﹀</div><div class=\"aa\"><b>╎┃╎</b>Aa</div><div class=\"zone\"><small>⌃</small><span><svg class=\"\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\" aria-hidden=\"true\"><path d=\"M4 3h16v14h-6l-4 4v-4H3V3Z M9 14l3-8 3 8m-5-3h4\"/></svg> Translate</span></div><div class=\"slab\"><svg class=\"\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\" aria-hidden=\"true\"><rect x=\"8\" y=\"2\" width=\"8\" height=\"13\" rx=\"4\" fill=\"currentColor\" stroke=\"none\"/><path d=\"M5 10a7 7 0 0 0 14 0m-7 7v5m-4 0h8\"/></svg></div><div class=\"tap\">Tap to speak</div><div class=\"erase\"><svg class=\"\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\" aria-hidden=\"true\"><path d=\"M2 12 8 4h13v16H8Zm9-3 6 6m0-6-6 6\"/></svg></div><div class=\"kbrow\"><span><svg class=\"\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\" aria-hidden=\"true\"><path d=\"m4 20 1-4L18 3l3 3L8 19Zm11-14 3 3\"/></svg><i></i>Message ﹀</span><span>return</span><span>@</span></div></div><div class=\"busy\"><div class=\"sound\"><span class=\"wave\"><i style=\"--h:8;--i:0\"></i><i style=\"--h:16;--i:1\"></i><i style=\"--h:24;--i:2\"></i><i style=\"--h:14;--i:3\"></i><i style=\"--h:30;--i:4\"></i><i style=\"--h:20;--i:5\"></i><i style=\"--h:34;--i:6\"></i><i style=\"--h:18;--i:7\"></i><i style=\"--h:26;--i:8\"></i><i style=\"--h:12;--i:9\"></i><i style=\"--h:20;--i:10\"></i><i style=\"--h:9;--i:11\"></i></span> <span class=\"clock\">0:02</span></div><b>Listening</b><div class=\"slab\"><svg class=\"\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\" aria-hidden=\"true\"><path d=\"M4 12l5 5L20 5\"/></svg> Finish</div><div class=\"cancel\">✕ Cancel</div></div><div class=\"work\"><div class=\"slab\"><i></i><span>Polishing</span></div><div class=\"cancel\">✕ Cancel</div></div><div class=\"world\"><svg class=\"\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\" aria-hidden=\"true\"><circle cx=\"12\" cy=\"12\" r=\"10\"/><ellipse cx=\"12\" cy=\"12\" rx=\"4\" ry=\"10\"/><path d=\"M2 12h20M4 6.5h16M4 17.5h16\"/></svg></div><div class=\"holding\"><svg class=\"bow\" viewBox=\"0 0 370 264\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\" aria-hidden=\"true\"><defs><linearGradient id=\"dometranslate\" x1=\"0\" x2=\"0\" y1=\"0\" y2=\"1\"><stop stop-color=\"#1d4ed8\" stop-opacity=\".36\"/><stop offset=\"1\" stop-color=\"#1d4ed8\" stop-opacity=\"0\"/></linearGradient></defs><path d=\"M42 74Q185 34 328 74\" class=\"band\" stroke-width=\"44\"/><path d=\"M0 130Q185 42 370 130V264H0Z\" fill=\"url(#dometranslate)\" stroke=\"none\" class=\"dome\"/></svg><span>Slide up to translate</span><b>English</b><strong>Release for English</strong><em>Release to cancel</em><span class=\"wave\"><i style=\"--h:8;--i:0\"></i><i style=\"--h:16;--i:1\"></i><i style=\"--h:24;--i:2\"></i><i style=\"--h:14;--i:3\"></i><i style=\"--h:30;--i:4\"></i><i style=\"--h:20;--i:5\"></i><i style=\"--h:34;--i:6\"></i><i style=\"--h:18;--i:7\"></i><i style=\"--h:26;--i:8\"></i><i style=\"--h:12;--i:9\"></i><i style=\"--h:20;--i:10\"></i><i style=\"--h:9;--i:11\"></i></span></div><div class=\"path\"></div><i class=\"finger\"></i></div><i class=\"homebar\"></i></div></div></div>",
  "buttons": "<div class=\"controls\"><button class=\"toggle\" aria-label=\"Pause\"><svg class=\"\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\" aria-hidden=\"true\"><path stroke-width=\"4\" d=\"M8 5v14m8-14v14\"/></svg><svg class=\"\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\" aria-hidden=\"true\"><path d=\"M7 4v16l13-8Z\" fill=\"currentColor\"/></svg></button><button class=\"again\" aria-label=\"Replay\"><svg class=\"\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\" aria-hidden=\"true\"><path d=\"M3 4v6h6M3 10a9 9 0 1 1 1.8 8\"/></svg></button></div>",
  "index.html": "<button class=\"theme\" aria-label=\"Switch theme\"><svg class=\"\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\" aria-hidden=\"true\"><path d=\"M20.9 14A9 9 0 0 1 10 3.1 9 9 0 1 0 20.9 14Z\"/></svg><svg class=\"\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\" aria-hidden=\"true\"><circle cx=\"12\" cy=\"12\" r=\"4\"/><path d=\"M12 2v3m0 14v3M2 12h3m14 0h3M5 5l2 2m10 10 2 2M5 19l2-2M17 7l2-2\"/></svg></button><button class=\"menu\" aria-expanded=\"false\" aria-label=\"Menu\"><svg class=\"\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\" aria-hidden=\"true\"><path d=\"M3 8h18M3 16h18\"/></svg></button></div></header>"
}
const load=k=>strings[k]
const render=(L,page)=>{
const i=['zh','en','de'].indexOf(L),t=(...a)=>a[i],txt=Object.fromEntries(load('texts').split('\n').map(l=>{let [k,...a]=l.split('|');return [k,t(...a)]})),split=k=>txt[k].split('/'),btn=load('buttons').replace('Pause',split('ctrl')[0]).replace('Replay',split('ctrl')[1]),langs=['English','Deutsch','日本語','Español'],answers=['I’ll be home after six tomorrow.','Morgen bin ich ab sechs zu Hause.','明日は6時以降は家にいます。','Mañana estaré en casa a partir de las seis.'], list='<details><summary>'+txt.list+'</summary><p>'+txt.langs+'</p></details>',phone=load('phone').replace('You say',txt.you)
const picker='<div class="picker" hidden><b>Translate to</b><button class="dismiss" aria-label="Close">×</button>'+langs.map((l,j)=>'<button data-pick="'+j+'">'+['English','German','Japanese','Spanish'][j]+'</button>').join('')+'</div>'
const tr='<section class="demo story translate-scene" id="translate"><div class="inner"><div class="copy"><small>iPhone　/　中文 → <span class="target">English</span></small><h2>'+txt.tr+'</h2><p>'+txt.how+'</p><ol class="steps">'+split('steps').map((x,n)=>'<li><b>'+(n+1)+'</b>'+x+'</li>').join('')+'</ol>'+btn+'<p class="hint">'+txt.mac+'</p></div><div class="stage">'+phone.replace('aria-hidden="true"','').replace('<div class="lang">','<button class="lang">').replace('To English ﹀</div>','To English ﹀</button>').replace('<i class="homebar">',picker+'<i class="homebar">')+'</div></div><div class="switcher"><h3>'+txt.picker+'</h3><noscript>'+langs.map((l,n)=>'<p>'+l+' · '+answers[n]+'</p>').join('')+'</noscript><div class="choices" aria-label="'+txt.picker+'">'+langs.map((l,n)=>'<button data-answer="'+answers[n]+'" data-lang="'+['en','de','ja','es'][n]+'" aria-pressed="'+(!n)+'">'+l+'</button>').join('')+'</div><p lang="zh">明天六点以后我在家。</p><strong class="answer" lang="en" aria-live="polite">'+answers[0]+'</strong><p class="hint">'+(L==="zh"?"":txt.meaning)+'</p></div><div class="numbers">'+split('stats').map((x,j)=>'<div><b>'+[18,16,31][j]+'</b>'+x+'</div>').join('')+'</div><div class="scope"><p>'+txt.scope+'</p>'+list+'</div></section>'


const c=n=>load('copy').split('\n')[n].split('|')[[2,1,3][i]],nav=split('nav'),tools=split('tools'),url=(p,l=L)=>(l==='en'?'':l+'-')+p+'.html',link=(h,s)=>'<a href="'+h+'">'+s+'</a>',github='https://github.com/Joevonlong/Vowrite',cta='<a class="cta" href="'+(page==='download'?primary.url:url('download'))+'">'+nav[5]+' ↓</a>'
const [title,description] = {index:[txt.title,txt.sub],download:[c(53),c(54)],help:[c(79),[81,83,85,88,90,93].map(c).join(' · ')],pricing:[c(68),c(69)]}[page]
const head='<!doctype html><html lang="'+L+'"><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">'+meta(L,page,title,description)+'<link rel="icon" href="favicon.svg"><link rel="stylesheet" href="site.css"><script defer src="site.js"></script><body data-controls="'+txt.ctrl+'">'
const old=load('index.html'),header='<header><a class="brand" href="'+url('index')+'"><img src="favicon.svg" alt="">Vowrite</a><nav id="site-navigation">'+['reply','translate','models'].map((a,j)=>link(url('index')+'#'+a,nav[j])).join('')+link(url('pricing'),nav[3])+link(url('help'),nav[4])+'</nav><div class="tools"><details class="locale" id="language-options"><summary aria-label="'+tools[0]+'">'+langs[[1,0,1][i]].replace(/.*/,['中文','EN','DE'][i])+' ⌄</summary><div>'+['zh','en','de'].map((l,j)=>'<a data-l="'+l+'" lang="'+l+'" href="'+url(page,l)+'">'+['中文','English','Deutsch'][j]+'</a>').join('')+'<small data-suggest="'+tools[3]+'"></small></div></details>'+old.slice(old.indexOf('<button class="theme"'),old.indexOf('</header>')).replace('Switch theme',tools[2]).replace('Menu',tools[1])+'</header>',footer='<footer>'+link(github,'GitHub')+' · '+link(url('help'),nav[4])+' · '+link(url('pricing'),nav[3])+'<p>'+txt.foot+'</p></footer>'
function device(k){
const [title,said,result]=load('demo')[k]||split(k==='prompt'?'ask':k),sl=({reply:'es',ideas:'ja',mail:'de',formal:'en'})[k]||L
if(['mini','reply','ideas'].includes(k)){
let d=phone.replaceAll('translate',k).replace('Slide up to '+k,'Slide up to translate').replace('Can I stop by tomorrow?',title).replace('明天六点以后我在家。',said).replaceAll(answers[0],result).replace('class="thread"','class="thread" lang="'+sl+'"').replace('class="say"','class="say" lang="'+sl+'"')
if(k==='ideas')d=d.replace(/<div class="contact">.*?<div class="thread"/,'<div class="contact">‹　Notes</div><div class="thread"').replace(/<div class="compose">[\s\S]*?<div class="kb">/,'<div class="kb">').replace('>Message ﹀','>Notes ﹀').replace('>Listening<','>As Notes<').replace('class="sent"','class="sent entered"')
return d}
return load(k==='formal'?'note':k).replace('mac note','mac '+k).replace('data-kind="note"','data-kind="'+k+'"').replaceAll('Notes',k==='formal'?'Document':'Notes').replace(/<strong>.*?<\/strong>/,'<strong>'+title+'</strong>').replace(/<div class="written"><span>[\s\S]*?<\/span>/,'<div class="written" lang="'+sl+'"><span>'+result+'</span>').replace(/<aside class="say">[\s\S]*?<\/aside>/,'<aside class="say" lang="'+sl+'"><small>'+txt.you+'</small>'+said+'</aside>')
}
const hero='<section class="demo hero" id="top"><h1>'+txt.title+'</h1><p>'+txt.sub+'</p><div class="offer">'+cta+'<span>'+txt.status+'</span></div><div class="duo">'+device('note')+device('mini')+'</div><div class="live"><b>Mac</b><span>'+split('note')[2]+'</span></div>'+btn+'</section>'
function scene(k,j){
const [title,p,a,b,hint]=split(k),mobile=['ideas','reply'].includes(k)
return '<section class="demo story '+k+'-scene" id="'+k+'"><div class="inner"><div class="copy"><small>'+(mobile?'iPhone':'Mac')+'　/　'+['Español','Deutsch','English','日本語',['中文','English','Deutsch'][i]][j]+'</small><h2>'+title+'</h2><p>'+p+'</p><ul><li>'+a+'</li><li>'+b+'</li></ul>'+btn+'</div><div class="view"><div class="stage">'+device(k)+'</div><p class="hint">“'+hint+'”</p></div></div></section>'
}
const m=split('model'),models='<section id="models" class="reader"><h2>'+m[0]+'</h2><p>'+m[1]+'</p><h3>'+m[2]+'</h3><p>OpenAI · Groq · Deepgram · Together AI · SiliconFlow · Doubao Speech · Qwen · iFlytek</p><h3>'+m[3]+'</h3><p>OpenAI · OpenRouter · Groq · Together AI · DeepSeek · SiliconFlow · Kimi · MiniMax · Volcengine · Qwen · Google Gemini · Zhipu · Baidu Qianfan · Claude · xAI · Cerebras</p><p>'+m[4]+'</p></section>'
const qa=split('qa'),faq=[[42,43],[44,45],[48,49],[qa[0],qa[1]],[qa[2],qa[3]]].map(([q,a])=>'<details><summary>'+(+q?c(q):q)+'</summary><p>'+(+a?c(a):a)+'</p></details>').join('')
const tail='<div class="info"><section id="start"><h2>'+c(33)+'</h2><ol>'+[34,35,36].map(n=>'<li>'+c(n)+'</li>').join('')+'</ol></section><section id="cost"><h2>'+c(37)+'</h2><p>'+c(38)+' '+c(39)+'</p></section><section id="faq"><h2>'+c(41)+'</h2><div>'+faq+'</div></section><div class="offer">'+cta+'</div></div>'
const home=hero+scene('reply',0)+tr+scene('mail',1)+scene('formal',2)+scene('ideas',3)+scene('prompt',4)+models+tail
const topic=n=>({62:'iphone',71:'free',75:'rates',81:'setup',88:'translate'}[n]||'topic'+n)
const block=(n,items)=>'<section id="'+topic(n)+'"><h2>'+c(n)+'</h2>'+items.map(x=>typeof x==='number'?'<p>'+c(x)+'</p>':x).join('')+'</section>'
const betaLabel=c(56)+' · '+beta.label
const olderStable=t('较早的正式版','Earlier stable release','Ältere stabile Version')+' · '+stable.label
const notice=stable.version==='0.2.3.0'?t(
  ' 未经 Apple 公证，界面与官网演示不同。',
  ' Not notarized by Apple. The interface differs from the website demo.',
  ' Nicht von Apple notarisiert. Die Oberfläche weicht von der Website-Demo ab.'
):''
const versionLine=primary===beta?betaLabel:stable.label
const alternative=primary===beta?link(stable.url,olderStable)+notice:link(beta.url,betaLabel)
const inner=page==='download'?'<h1 id="mac">'+c(53)+'</h1><p>'+c(54)+'</p><p>'+versionLine+'</p>'+cta+'<p><small>'+alternative+'</small></p>'+'<p>'+c(57)+'</p>'+block(58,[59,60,61])+block(62,[63,link(github,c(64))]):page==='pricing'?'<h1>'+c(68)+'</h1><p>'+c(69)+'</p><p>'+c(70)+'</p>'+block(71,[72,link('https://console.groq.com/keys',c(73))+' · '+link('https://console.groq.com/docs/rate-limits',c(74))])+block(75,[link('https://console.groq.com/docs/speech-to-text','Groq')+' · '+link('https://developers.openai.com/api/docs/pricing','OpenAI')+' · '+link('https://api-docs.deepseek.com/quick_start/pricing','DeepSeek')+' · '+link('https://ai.google.dev/gemini-api/docs/pricing','Gemini')])+block(37,[97,99]):'<h1>'+c(79)+'</h1><div class="toc">'+[81,83,85,88,90,93,96,100].map(n=>link('#'+topic(n),c(n))).join('')+'</div>'+block(81,[82])+block(83,[84])+block(85,[86,87])+block(88,[89,txt.how,'<ol>'+split('steps').map(x=>'<li>'+x+'</li>').join('')+'</ol>',txt.scope,list,link(url('index')+'#translate',nav[1])])+block(90,[92])+block(93,[94,95])+block(96,[97,98,99])+block(100,['<h3>'+c(101)+'</h3>',102,'<h3>'+c(103)+'</h3>',104,'<h3>'+c(46)+'</h3>',63,faq])
return head+header+(page==='index'?'<main id="main">'+home:'<main id="main" class="reader">'+inner+(page==='download'?'':'<div class="offer">'+cta+'</div>'))+'</main>'+footer+'</body></html>'
}
generate(render)
