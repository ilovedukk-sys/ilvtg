// ilvtg — settings. Settings → "ilvtg" (own row in the main list) and Settings → Privacy and
// Security → first row open the main page: the app header and a list of categories, each of
// which opens its own page.
// Copied into submodules/SettingsUI/Sources/Ilv/ by ci/prepare.py.

import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import ItemListUI
import PresentationDataUtils
import AccountContext
import OverlayStatusController
import UndoUI
import TelegramUIPreferences

public struct IlvStrings {
    public let ru: Bool

    public init() {
        self.ru = (Locale.preferredLanguages.first ?? "").hasPrefix("ru")
    }

    public func t(_ ru: String, _ en: String) -> String {
        return self.ru ? ru : en
    }

    var title: String { return "ilvtg" }
    var ghostHeader: String { return t("РЕЖИМ ПРИЗРАКА", "GHOST MODE") }
    var ghostMaster: String { return t("Режим призрака", "Ghost mode") }
    var ghostFooter: String {
        return t(
            "Кнопка с призраком в шапке чата включает и выключает режим отдельно для этого чата: «прочитано», «печатает…» и просмотры историй этого собеседника. Если вы отправите сообщение, сервер всё равно отметит чат прочитанным. Telegram считает такие функции нарушением правил API — используйте на свой риск.",
            "The ghost button in the chat header turns ghost mode on or off for that chat only: read receipts, typing and story views for that peer. Sending a message still marks the chat as read on Telegram's side. Telegram considers these features a violation of its API terms — use at your own risk."
        )
    }
    func resetChats(_ count: Int) -> String {
        return t("Сбросить настройки чатов (\(count))", "Reset per-chat settings (\(count))")
    }
    var messagesHeader: String { return t("СООБЩЕНИЯ", "MESSAGES") }
    var messagesFooter: String {
        return t(
            "Удалённые собеседником сообщения остаются в чате с пометкой «удалено». Самоуничтожающиеся сообщения не исчезают по таймеру, а одноразовые фото, видео, голосовые и кружки можно открывать сколько угодно раз: отправитель не узнает, что вы их открыли. Работает для сообщений, полученных, пока опция включена.",
            "Messages deleted by the other side stay in the chat marked \"deleted\". Self-destructing messages are not removed by their timer, and view-once photos, videos, voice and video messages can be opened any number of times without the sender being notified. Applies to messages received while the option is on."
        )
    }
    func clearDeletedMarks(_ count: Int) -> String {
        return t("Снять отметки «удалено» (\(count))", "Clear \"deleted\" marks (\(count))")
    }
    var mediaHeader: String { return t("ГОЛОСОВЫЕ И КРУЖКИ", "VOICE AND VIDEO MESSAGES") }
    var voiceHeader: String { return t("ИЗМЕНЕНИЕ ГОЛОСА", "VOICE CHANGER") }
    var mediaFooter: String {
        return t(
            "Голос меняется при записи голосовых сообщений и кружков. Лица в кружках замазываются перед отправкой, обработка занимает несколько секунд; пока включено изменение голоса, замазывание лиц или эффекты кружков, кружок загружается только после окончания записи. «Кружки с задней камеры»: запись начинается с основной камеры, переключиться на фронтальную можно как обычно.",
            "The voice is changed while recording voice and video messages. Faces in video messages are pixelated before sending, which takes a few seconds; while the voice changer, face blur or video message effects are on, a video message is uploaded only after recording ends. \"Video messages from the rear camera\": recording starts with the main camera; switch to the front one as usual."
        )
    }
    var toolsHeader: String { return t("ИНСТРУМЕНТЫ", "TOOLS") }
    var exportChat: String { return t("Экспорт чата…", "Export chat…") }
    var exportFooter: String {
        return t(
            "Вся история выбранного чата сохраняется в текстовый файл (без вложений), его можно сохранить в «Файлы» или отправить.",
            "The whole history of the chosen chat is saved to a text file (without attachments) that you can save to Files or share."
        )
    }
    var exportTitle: String { return t("Экспорт чата", "Export chat") }
    var exportFailed: String { return t("Не удалось выгрузить историю чата.", "Couldn't download the chat history.") }
    var networkHeader: String { return t("СЕТЬ", "NETWORK") }
    var networkFooter: String {
        return t(
            "Журналы событий приложения и отладочные логи звонков не отправляются в Telegram никогда. Синхронизация контактов, CallKit и подсказки Siri/Spotlight по умолчанию выключены.",
            "App event logs and call debug logs are never sent to Telegram. Contact sync, CallKit and Siri/Spotlight suggestions are off by default."
        )
    }

    var ghostSendingFooter: String {
        return t(
            "«Отправлять, не выходя в сеть» работает вместе с «Не показывать «в сети»»: сообщение уходит как отложенное на 12 секунд, и сервер публикует его сам, не отмечая вас в сети. До публикации оно лежит в «Отложенных сообщениях» чата.",
            "\"Send without going online\" works together with \"Don't show online\": a message is sent as scheduled 12 seconds ahead and the server publishes it itself without marking you online. Until then it is in the chat's scheduled messages."
        )
    }
    var contentHeader: String { return t("ЗАЩИЩЁННЫЙ КОНТЕНТ", "PROTECTED CONTENT") }
    var contentFooter: String {
        return t(
            "В чатах и каналах с запретом копирования можно копировать текст, сохранять медиа и делать скриншоты. Пересылка оттуда тоже работает: сообщения отправляются от вас как новые, фото, видео, голосовые и файлы скачиваются и загружаются заново. «Разрешить скриншоты» снимает блокировку снимков экрана (в том числе у одноразовых фото и видео и в секретных чатах), и собеседник не получает уведомление о скриншоте. Одноразовые фото и видео можно сохранить: долгое нажатие → «Сохранить в галерею».\n\n«Открывать скрытое для iOS»: каналы, боты и сообщения, которые Telegram скрывает только в приложении для iPhone из-за правил App Store («couldn't be displayed on your device»), открываются как в Telegram Desktop и веб-версии.\n\n«Открывать заблокированное»: каналы и боты с заглушкой «нарушает правила Telegram», «нарушает местные законы (страна)» или из-за авторских прав открываются, если сервер всё ещё отдаёт их сообщения. Если сервер их не отдаёт, чат будет пустым — это блокировка на стороне Telegram, и приложение её не обойдёт.\n\n«Показывать 18+ без размытия»: медиа с пометкой 18+ видно сразу, без размытия и без проверки возраста.",
            "In chats and channels that restrict saving content you can copy text, save media and take screenshots. Forwarding works too: messages are sent from you as new ones, and photos, videos, voice messages and files are downloaded and uploaded again. \"Allow screenshots\" lifts the screenshot block (view-once photos and videos and secret chats included) and the other side is not notified. View-once photos and videos can be saved: long-press → \"Save to Gallery\".\n\n\"Open content hidden on iOS\": channels, bots and messages that Telegram hides only in its iPhone app because of App Store rules (\"couldn't be displayed on your device\") open as in Telegram Desktop and on the web.\n\n\"Open blocked content\": channels and bots stubbed for breaking Telegram's terms, the local laws of a country or copyright open as long as the server still sends their messages. If it doesn't, the chat stays empty: that block is on Telegram's side and no app can lift it.\n\n\"Show 18+ without blur\": media marked 18+ shows right away, with no blur and no age check."
        )
    }
    var editHistoryFooter: String {
        return t(
            "Если собеседник изменит сообщение, прежний текст сохранится: долгое нажатие на сообщение → «История изменений». В режиме призрака там же есть «Отметить чат прочитанным».",
            "When someone edits a message, the earlier text is kept: long-press the message → \"Edit history\". In ghost mode the same menu has \"Mark chat as read\"."
        )
    }
    func clearEditHistory(_ count: Int) -> String {
        return t("Очистить историю изменений (\(count))", "Clear edit history (\(count))")
    }
    var categoriesHeader: String { return t("КАТЕГОРИИ", "CATEGORIES") }
    var linksHeader: String { return t("ССЫЛКИ", "LINKS") }
    var sourceCode: String { return t("Исходный код", "Source code") }
    var on: String { return t("Вкл.", "On") }
    var off: String { return t("Выкл.", "Off") }
    var batteryHeader: String { return t("ЭКОНОМИЯ БАТАРЕИ", "BATTERY SAVING") }
    var batteryApply: String { return t("Применить экономные настройки", "Apply battery-saving settings") }
    var batteryApplied: String { return t("Экономные настройки применены", "Battery-saving settings applied") }
    var batteryOpen: String { return t("Энергосбережение Telegram…", "Telegram power saving…") }
    var batteryFooter: String {
        return t(
            "В ilvtg по умолчанию: видео в чатах не запускаются сами, стикеры и эмодзи проигрываются один раз, приложение не работает в фоне дольше нужного и ничего не скачивает в фоне, по Wi-Fi автозагрузка «средняя» (без предзагрузки больших видео), по сотовой сети — «низкая», режим энергосбережения включается сам при заряде 30 %. Если приложение уже было установлено, нажмите «Применить экономные настройки», чтобы перенести это в свои настройки. Остальное можно тонко настроить в «Энергосбережении Telegram».",
            "ilvtg defaults: videos in chats don't autoplay, stickers and emoji play once, the app doesn't keep working in the background longer than needed and downloads nothing in the background, auto-download is \"medium\" on Wi-Fi (no large video preloading) and \"low\" on cellular, and power saving turns on by itself at 30% battery. If the app was already installed, tap \"Apply battery-saving settings\" to bring your settings in line. Fine-tune the rest in Telegram's power saving."
        )
    }
    var storiesHeader: String { return t("ИСТОРИИ", "STORIES") }
    var storiesFooter: String {
        return t(
            "«Скрыть истории» убирает полосу историй над чатами и не даёт приложению заранее загружать их — это ещё и экономит батарею и трафик. «Скачивание историй» добавляет «Сохранить в галерею» в меню любой истории, без Premium.",
            "\"Hide stories\" removes the stories bar above the chats and stops the app from preloading them, which also saves battery and data. \"Download stories\" adds \"Save to Gallery\" to the menu of any story, without Premium."
        )
    }
    var lockedChatsHeader: String { return t("ЗАБЛОКИРОВАННЫЕ ЧАТЫ", "LOCKED CHATS") }
    var lockChat: String { return t("Заблокировать чат…", "Lock a chat…") }
    var unlockLabel: String { return t("Снять", "Remove") }
    var lockedChatsFooter: String {
        return t(
            "Заблокированный чат открывается только после Face ID, Touch ID или код-пароля телефона, а предпросмотр по долгому нажатию остаётся пустым. После разблокировки чат открывается без проверки 5 минут. Нажмите на чат в списке, чтобы снять блокировку.",
            "A locked chat opens only after Face ID, Touch ID or the device passcode, and its long-press preview stays empty. Once unlocked, it opens without a check for 5 minutes. Tap a chat in the list to remove the lock."
        )
    }
    var callsFooter: String {
        return t(
            "Перед каждым исходящим звонком приложение спросит подтверждение — случайное нажатие на трубку никого не разбудит.\n\nЗвонки через сервер: голос и видео идут через серверы Telegram, а не напрямую, поэтому собеседник не узнает ваш IP-адрес и примерное местоположение. Качество почти не меняется.",
            "The app asks before every outgoing call, so an accidental tap on the call button doesn't ring anyone.\n\nCalls via server: voice and video go through Telegram's servers instead of directly, so the other side never learns your IP address or rough location. Quality barely changes."
        )
    }
    var callRecordingFooter: String {
        return t(
            "Запись звонков: каждый звонок, личный или групповой, записывается в аудиофайл на этом телефоне — ваш голос и голоса собеседников. Записи никуда не отправляются, лежат во внутренней папке приложения (не видны через Finder и не попадают в резервные копии), зашифрованы, пока телефон заблокирован, и стираются фейк-паролем. Они в «Записях звонков»: оттуда их можно сохранить, отправить или удалить. В некоторых странах записывать разговор без согласия собеседника запрещено; звук-предупреждение (два коротких сигнала в начале) сообщает ему о записи.",
            "Call recording: every call, private or group, is recorded into an audio file on this phone, your voice and everyone else's. Recordings are sent nowhere, stay in the app's own folder (not visible in Finder, kept out of backups), are encrypted while the phone is locked and are erased by the fake passcode. They are listed under Call recordings, where you can save, send or delete them. Some countries forbid recording a conversation without the other side's consent; the warning beep (two short tones at the start) tells them about it."
        )
    }
    var appearanceHeader: String { return t("ОФОРМЛЕНИЕ", "APPEARANCE") }
    var appearanceFooter: String {
        return t(
            "Классический дизайн (по умолчанию выключен): внизу — прежняя сплошная панель вкладок на всю ширину, а кнопки и шапки становятся обычными непрозрачными, без стекла, как в старом Telegram. Включается и выключается после перезапуска приложения. Прозрачность применяется к пузырям сообщений после повторного открытия чата.",
            "Classic design (off by default): the old full-width tab bar at the bottom, and plain opaque buttons and headers without glass, as in the old Telegram. Takes effect after restarting the app. Transparency applies to message bubbles after reopening a chat."
        )
    }
    var bubbleAlphaHeader: String { return t("ПРОЗРАЧНОСТЬ СООБЩЕНИЙ", "MESSAGE TRANSPARENCY") }
    var chatEffectsHeader: String { return t("ЭФФЕКТ В ЧАТАХ", "CHAT EFFECT") }
    var chatEffectsFooter: String {
        return t(
            "Обычно частицы летят поверх фона чата, позади сообщений. «Поверх всего приложения» показывает их везде: в списке чатов, в настройках и поверх сообщений. Нажатиям они не мешают. Эффект видите только вы. В режиме энергосбережения и при включённом «Уменьшении движения» (Универсальный доступ → Движение) эффект не показывается.",
            "Normally the particles float over the chat background, behind the messages. \"Over the whole app\" shows them everywhere: in the chat list, in settings and over the messages. They never get in the way of taps. Only you see the effect. It is off in Low Power Mode and with Reduce Motion (Accessibility → Motion)."
        )
    }
    var snowLookHeader: String { return t("ВИД СНЕГА", "SNOW LOOK") }
    var effectAmountHeader: String { return t("КОЛИЧЕСТВО", "AMOUNT") }
    var effectSpeedHeader: String { return t("СКОРОСТЬ", "SPEED") }
    var effectPlaceHeader: String { return t("ГДЕ ПОКАЗЫВАТЬ", "WHERE") }
    var effectsEverywhere: String { return t("Поверх всего приложения", "Over the whole app") }
    func label(_ look: IlvChatEffect.SnowLook) -> String {
        switch look {
        case .flakes:
            return t("Мягкие хлопья", "Soft flakes")
        case .crystals:
            return t("Снежинки", "Snowflakes")
        }
    }
    func label(_ amount: IlvChatEffect.Amount) -> String {
        switch amount {
        case .few:
            return t("Мало", "Few")
        case .normal:
            return t("Обычно", "Normal")
        case .many:
            return t("Много", "Many")
        }
    }
    func label(_ speed: IlvChatEffect.Speed) -> String {
        switch speed {
        case .slow:
            return t("Медленно", "Slow")
        case .normal:
            return t("Обычно", "Normal")
        case .fast:
            return t("Быстро", "Fast")
        }
    }
    var callVoiceHeader: String { return t("ГОЛОС В ЗВОНКАХ", "VOICE IN CALLS") }
    var callVoiceFooter: String {
        return t(
            "Голос меняется прямо во время разговора: в личных, групповых и видеозвонках. Собеседник слышит только изменённый голос. Выбор можно поменять и во время звонка — он применится сразу.",
            "The voice changes live during the call: in private, group and video calls. The other side hears only the changed voice. You can change the choice during a call too; it applies at once."
        )
    }
    var videoBackgroundHeader: String { return t("ФОН В КРУЖКАХ", "VIDEO MESSAGE BACKGROUND") }
    var videoFilterHeader: String { return t("ФИЛЬТР КРУЖКОВ", "VIDEO MESSAGE FILTER") }
    var videoBeautyHeader: String { return t("КРАСОТА", "BEAUTY") }
    var videoBeauty: String { return t("Сглаживание кожи", "Smooth skin") }
    var videoEffectsFooter: String {
        return t(
            "Фон, фильтр и сглаживание накладываются на кружок после записи, на самом телефоне, — во время записи камера показывает обычную картинку, а в превью перед отправкой и у получателя виден результат. Человек отделяется от фона средствами iOS. Если фон не удалось распознать, заменяется весь кадр, чтобы комната не попала в кружок. Обработка занимает несколько секунд.",
            "The background, filter and smoothing are applied to a video message after recording, on the phone itself: the camera shows the usual picture while recording, and the preview before sending and the recipient show the result. iOS separates the person from the background. If it cannot, the whole frame is replaced so the room never shows. Processing takes a few seconds."
        )
    }
    var appFontHeader: String { return t("ШРИФТ ПРИЛОЖЕНИЯ", "APP FONT") }
    var appFontFooter: String {
        return t(
            "Шрифт меняется во всём приложении: чаты, сообщения, списки, настройки. Код в сообщениях остаётся моноширинным. Все шрифты встроены в iOS и поддерживают кириллицу. Новый шрифт применяется после перезапуска приложения.",
            "The font changes across the app: chats, messages, lists, settings. Code in messages stays monospaced. All fonts are built into iOS and support Cyrillic. A new font applies after restarting the app."
        )
    }
    var appFontRestart: String { return t("Шрифт сменится после перезапуска приложения", "The font changes after restarting the app") }
    var streaksHeader: String { return t("СТРИКИ", "STREAKS") }
    var streaksFooter: String {
        return t(
            "Огонёк и число рядом с именем — в списке чатов, в шапке чата и в профиле: сколько дней подряд вы с человеком оба писали друг другу. Видно от 3 дней. Цветной огонёк — сегодня вы уже переписывались, серый — ещё нет, и стрик сгорит в полночь; в 20:00 придёт одно напоминание без имён, скрытые и заблокированные чаты в нём не учитываются. Считается по переписке на этом телефоне, никуда не отправляется и виден только вам.",
            "A flame and a number next to the name in the chat list, the chat's title and the profile: how many days in a row you and the person both wrote to each other. Shown from 3 days. A colored flame means you already wrote to each other today; a gray one means not yet, and the streak ends at midnight; one reminder without names comes at 20:00, leaving out hidden and locked chats. It is counted from the messages on this phone, sent nowhere and seen only by you."
        )
    }
    var newYearHeader: String { return t("НОВОГОДНИЙ РЕЖИМ", "NEW YEAR MODE") }
    var newYearToggle: String { return t("Новогодний режим", "New Year mode") }
    var newYearFooter: String {
        return t(
            "Снег идёт по всему приложению, на нижней панели горит гирлянда, а иконка становится новогодней (iOS покажет об этом уведомление). Выключите режим, и всё вернётся как было, включая прежнюю иконку. Снег и мерцание гирлянды отключаются в режиме энергосбережения и при «Уменьшении движения». Вид и количество снежинок — в «Эффектах в чатах».",
            "Snow falls across the app, a garland lights up the tab bar and the app icon turns festive (iOS shows a notice about it). Turn the mode off and everything goes back, the earlier icon included. The snow and the twinkling stop in Low Power Mode and with Reduce Motion. The look and amount of snow are in Chat Effects."
        )
    }
    func label(_ background: IlvVideoBackground) -> String {
        switch background {
        case .off:
            return t("Без изменений", "Off")
        case .blur:
            return t("Размыть", "Blur")
        case .strongBlur:
            return t("Сильно размыть", "Strong blur")
        case .black:
            return t("Чёрный фон", "Black")
        case .white:
            return t("Белый фон", "White")
        case .gradient:
            return t("Вишнёвый градиент", "Cherry gradient")
        }
    }
    func label(_ filter: IlvVideoFilter) -> String {
        switch filter {
        case .off:
            return t("Без фильтра", "None")
        case .noir:
            return t("Чёрно-белый", "Black & white")
        case .film:
            return t("Плёнка", "Film")
        case .sepia:
            return t("Сепия", "Sepia")
        case .vivid:
            return t("Неон", "Neon")
        case .cold:
            return t("Холодный", "Cool")
        case .warm:
            return t("Тёплый", "Warm")
        case .comic:
            return t("Комикс", "Comic")
        }
    }
    func label(_ font: IlvAppFont) -> String {
        switch font {
        case .system:
            return t("Системный (SF Pro)", "System (SF Pro)")
        case .rounded:
            return t("Округлый (SF Rounded)", "Rounded (SF Rounded)")
        case .serif:
            return t("С засечками (New York)", "Serif (New York)")
        case .mono:
            return t("Моноширинный (SF Mono)", "Monospaced (SF Mono)")
        case .helveticaNeue:
            return "Helvetica Neue"
        case .georgia:
            return "Georgia"
        case .timesNewRoman:
            return "Times New Roman"
        case .courierNew:
            return "Courier New"
        case .verdana:
            return "Verdana"
        case .trebuchet:
            return "Trebuchet MS"
        }
    }
    func label(_ effect: IlvChatEffect) -> String {
        switch effect {
        case .off:
            return t("Без эффекта", "None")
        case .snow:
            return t("Снег ❄️", "Snow ❄️")
        case .rain:
            return t("Дождь 🌧", "Rain 🌧")
        case .petals:
            return t("Лепестки сакуры 🌸", "Cherry petals 🌸")
        case .leaves:
            return t("Листопад 🍂", "Falling leaves 🍂")
        case .hearts:
            return t("Сердечки ❤️", "Hearts ❤️")
        case .stars:
            return t("Звёзды ✨", "Stars ✨")
        case .confetti:
            return t("Конфетти 🎉", "Confetti 🎉")
        case .fireflies:
            return t("Светлячки 🌙", "Fireflies 🌙")
        }
    }
    var deletedAlphaHeader: String { return t("ПРОЗРАЧНОСТЬ УДАЛЁННЫХ СООБЩЕНИЙ", "DELETED MESSAGE TRANSPARENCY") }
    var deletedAlphaFooter: String {
        return t(
            "Сохранённые удалённые сообщения становятся полупрозрачными, чтобы их было видно среди остальных. Применяется сразу в открытых чатах при следующем обновлении сообщения или после повторного открытия чата.",
            "Kept deleted messages are drawn translucent so they stand out from the rest of the chat. Applies when the message next updates or after reopening the chat."
        )
    }
    func bubbleAlpha(_ value: Double) -> String {
        if value >= 0.999 {
            return t("Без прозрачности", "Opaque")
        }
        return t("Непрозрачность \(Int((value * 100.0).rounded()))%", "Opacity \(Int((value * 100.0).rounded()))%")
    }
    var streamerFooter: String {
        return t(
            "Режим стримера скрывает номера телефонов, юзернеймы и ID в профилях — нажмите на скрытое значение, чтобы показать его. Номер и юзернейм в шапке настроек скрыты, пока режим включён. «Стример при записи экрана» включает режим сам, пока идёт запись экрана, трансляция или повтор экрана (AirPlay, кабель); уже открытый профиль скроется после повторного открытия. Обычный скриншот так не скрыть: iOS сообщает о нём только после снимка.",
            "Streamer mode hides phone numbers, usernames and IDs in profiles — tap a hidden value to reveal it. The number and username at the top of Settings stay hidden while the mode is on. \"Streamer mode while recording\" turns it on by itself during screen recording, broadcasting or mirroring (AirPlay, cable); a profile that is already open hides after reopening it. A plain screenshot can't be covered: iOS reports it only after it is taken."
        )
    }
    var tabsHeader: String { return t("ПАНЕЛЬ ВКЛАДОК", "TAB BAR") }
    var showCallsTab: String { return t("Вкладка «Звонки»", "Calls tab") }
    var showTabTitles: String { return t("Подписи вкладок", "Tab titles") }
    var locationHeader: String { return t("ЭМУЛЯЦИЯ ГЕОПОЗИЦИИ", "LOCATION EMULATION") }
    func locationOn(_ latitude: Double, _ longitude: Double) -> String {
        return t("Включена: ", "On: ") + String(format: "%.5f, %.5f", latitude, longitude)
    }
    var locationOff: String { return t("Выключена", "Off") }
    var locationDisable: String { return t("Выключить эмуляцию", "Turn off emulation") }
    var locationFooter: String {
        return t(
            "Чтобы включить: откройте в любом чате вложения → «Геопозиция», передвиньте карту так, чтобы метка стояла в нужном месте, и нажмите «Эмулировать геопозицию здесь». Приложение будет сообщать эту точку вместо настоящей — при отправке текущей и трансляции геопозиции.",
            "To turn on: in any chat open attachments → Location, move the map so the pin is where you want and tap \"Emulate location here\". The app then reports that point instead of your real location — when sending your current or live location."
        )
    }
    var duressHeader: String { return t("ФЕЙК-ПАРОЛЬ", "FAKE PASSCODE") }
    var duressSet: String { return t("Задать фейк-пароль…", "Set fake passcode…") }
    var duressChange: String { return t("Изменить фейк-пароль…", "Change fake passcode…") }
    var duressClear: String { return t("Удалить фейк-пароль", "Remove fake passcode") }
    var duressLogout: String { return t("Выйти из аккаунтов и стереть данные", "Log out and erase data") }
    var duressDelete: String { return t("Удалить аккаунты навсегда", "Delete accounts permanently") }
    var duressFooter: String {
        return t(
            "Работает, если включён код-пароль приложения (Конфиденциальность → Код-пароль). Если на экране блокировки ввести фейк-пароль вместо настоящего, приложение откроется уже без аккаунтов: все аккаунты будут завершены на сервере, а данные на устройстве стёрты, включая стрики и записи звонков. В режиме «Удалить навсегда» аккаунты Telegram удаляются безвозвратно вместе со всеми чатами и контактами — восстановить их будет невозможно (для аккаунтов с облачным паролем Telegram может отложить удаление). Фейк-пароль должен отличаться от настоящего.",
            "Works when the app passcode is on (Privacy → Passcode). Entering the fake passcode on the lock screen instead of the real one opens the app with no accounts: every account is logged out on the server and local data is erased, streaks and call recordings included. With \"Delete permanently\" the Telegram accounts are deleted for good with all chats and contacts — they cannot be restored (Telegram may delay deletion for accounts with a cloud password). The fake passcode must differ from the real one."
        )
    }
    var duressPromptTitle: String { return t("Фейк-пароль", "Fake passcode") }
    var duressPromptText: String { return t("Введите фейк-пароль дважды. Он должен отличаться от настоящего код-пароля.", "Enter the fake passcode twice. It must differ from your real passcode.") }
    var duressMismatch: String { return t("Пароли не совпадают.", "The passcodes don't match.") }
    var duressSaved: String { return t("Фейк-пароль сохранён.", "Fake passcode saved.") }
    var save: String { return t("Сохранить", "Save") }
    var cancel: String { return t("Отмена", "Cancel") }

    public func label(_ option: IlvPrivacyOption) -> String {
        switch option {
        case .hideReadReceipts:
            return t("Не отправлять «прочитано»", "Don't send read receipts")
        case .hideStoryViews:
            return t("Смотреть истории незаметно", "View stories anonymously")
        case .hideOnlineStatus:
            return t("Не показывать «в сети»", "Don't show \"online\"")
        case .hideTyping:
            return t("Не показывать «печатает…»", "Don't send \"typing…\"")
        case .showChatGhostButton:
            return t("Кнопка призрака в чатах", "Ghost button in chats")
        case .blockSponsored:
            return t("Блокировать рекламу в каналах", "Block sponsored messages")
        case .keepDeletedMessages:
            return t("Сохранять удалённые сообщения", "Keep deleted messages")
        case .keepSelfDestructing:
            return t("Сохранять самоуничтожающиеся", "Keep self-destructing messages")
        case .replayViewOnce:
            return t("Одноразовые — без ограничений", "Unlimited view-once replays")
        case .blurFacesInVideoMessages:
            return t("Замазывать лица в кружках", "Blur faces in video messages")
        case .streamerMode:
            return t("Режим стримера", "Streamer mode")
        case .showPeerId:
            return t("Показывать ID в профиле", "Show ID in profiles")
        case .cherryAccent:
            return t("Вишнёвый цвет интерфейса", "Cherry accent color")
        case .ghostSending:
            return t("Отправлять, не выходя в сеть", "Send without going online")
        case .ignoreCopyProtection:
            return t("Обходить запрет копирования", "Ignore copy restrictions")
        case .ignoreIosRestrictions:
            return t("Открывать скрытое для iOS", "Open content hidden on iOS")
        case .ignoreAllRestrictions:
            return t("Открывать заблокированное", "Open blocked content")
        case .showSensitiveContent:
            return t("Показывать 18+ без размытия", "Show 18+ without blur")
        case .showStreaks:
            return t("Показывать стрики", "Show streaks")
        case .recordCalls:
            return t("Записывать звонки", "Record calls")
        case .recordCallsBeep:
            return t("Звук-предупреждение собеседнику", "Warning beep for the other side")
        case .streakReminders:
            return t("Напоминать, что стрик сгорит", "Remind before a streak ends")
        case .hideScreenshots:
            return t("Разрешить скриншоты", "Allow screenshots")
        case .keepEditHistory:
            return t("Сохранять историю изменений", "Keep edit history")
        case .confirmCalls:
            return t("Подтверждать звонки", "Confirm calls")
        case .hidePremiumPromos:
            return t("Скрыть Premium и звёзды", "Hide Premium and Stars")
        case .hideStories:
            return t("Скрыть истории", "Hide stories")
        case .downloadStories:
            return t("Скачивание историй", "Download stories")
        case .cleanLinks:
            return t("Очищать ссылки от слежки", "Remove tracking from links")
        case .stripMetadata:
            return t("Удалять метаданные из файлов", "Remove metadata from files")
        case .panicShake:
            return t("Тревожный жест (встряхнуть)", "Panic gesture (shake)")
        case .clearCacheOnLaunch:
            return t("Очищать кэш при каждом запуске", "Clear cache at every launch")
        case .showRegistrationDate:
            return t("Дата регистрации в профиле", "Registration date in profiles")
        case .secondsInTimestamps:
            return t("Время сообщений с секундами", "Message times with seconds")
        case .exactLastSeen:
            return t("Точное время «был в сети»", "Exact \"last seen\" time")
        case .confirmMediaSend:
            return t("Подтверждать голосовые, стикеры и GIF", "Confirm voice, stickers and GIFs")
        case .autoArchiveStrangers:
            return t("Архивировать чаты от незнакомых", "Archive chats from strangers")
        case .translateOnDevice:
            return t("Перевод на устройстве", "On-device translation")
        case .appSwitcherShield:
            return t("Скрывать чат в переключателе приложений", "Hide chats in the app switcher")
        case .localTranscription:
            return t("Расшифровка голосовых на устройстве", "On-device voice transcription")
        case .notifyTrackedOnline:
            return t("Уведомлять, когда отслеживаемые в сети", "Alert when tracked people are online")
        case .streamerWhileRecording:
            return t("Стример при записи экрана", "Streamer mode while recording")
        case .classicDesign:
            return t("Классический дизайн (без стекла)", "Classic design (no glass)")
        case .developerStats:
            return t("Статистика для разработчиков", "Developer statistics")
        case .ghostInPrivateChats:
            return t("Личные чаты", "Private chats")
        case .ghostInGroups:
            return t("Группы и каналы", "Groups and channels")
        case .ghostReadAfterSend:
            return t("Прочитано после своего сообщения", "Read after I send a message")
        case .ghostReadAfterReaction:
            return t("Прочитано после реакции", "Read after I react")
        case .ghostSilentSend:
            return t("Отправлять без звука", "Send silently")
        case .ghostStoryWarning:
            return t("Спрашивать перед историей", "Ask before opening a story")
        case .callsViaServer:
            return t("Звонки через сервер (скрыть IP)", "Calls via server (hide IP)")
        case .localDrafts:
            return t("Черновики только на телефоне", "Keep drafts on this phone")
        case .hideReactions:
            return t("Скрыть реакции под сообщениями", "Hide reactions under messages")
        case .rearCameraVideoMessages:
            return t("Кружки с задней камеры", "Video messages from the rear camera")
        case .attachCameraOnTap:
            return t("Камера в «скрепке» по нажатию", "Attach-menu camera on tap only")
        case .noLinkPreviews:
            return t("Без превью ссылок", "No link previews")
        case .localNotifications:
            return t("Уведомления о сообщениях", "Message notifications")
        case .localNotificationPreviews:
            return t("Показывать текст", "Show text")
        case .highQualityMedia:
            return t("Фото и видео в лучшем качестве", "Photos and videos in best quality")
        case .checkUpdates:
            return t("Проверять обновления", "Check for updates")
        }
    }

    func label(_ kind: IlvActivityKind) -> String {
        switch kind {
        case .typing:
            return t("Печатает", "Typing")
        case .recordingVoice:
            return t("Записывает голосовое", "Recording a voice message")
        case .recordingVideoMessage:
            return t("Записывает кружок", "Recording a video message")
        case .uploadingPhoto:
            return t("Отправляет фото", "Sending a photo")
        case .uploadingVideo:
            return t("Отправляет видео", "Sending a video")
        case .uploadingFile:
            return t("Отправляет файл", "Sending a file")
        case .uploadingVideoMessage:
            return t("Отправляет кружок", "Sending a video message")
        case .choosingSticker:
            return t("Выбирает стикер", "Choosing a sticker")
        case .emoji:
            return t("Смотрит анимацию эмодзи", "Watching an emoji animation")
        case .playingGame:
            return t("Играет", "Playing a game")
        case .speakingInCall:
            return t("Говорит в звонке", "Speaking in a call")
        }
    }

    func label(_ element: IlvPaletteElement) -> String {
        switch element {
        case .accent:
            return t("Акцент: кнопки и ссылки", "Accent: buttons and links")
        case .outgoingBubble:
            return t("Мои сообщения", "My messages")
        case .outgoingText:
            return t("Текст моих сообщений", "Text of my messages")
        case .incomingBubble:
            return t("Сообщения собеседника", "Their messages")
        case .incomingText:
            return t("Текст собеседника", "Text of their messages")
        case .chatBackground:
            return t("Фон чата", "Chat background")
        case .chatBackgroundGradient:
            return t("Фон чата: второй цвет", "Chat background: second color")
        case .listBackground:
            return t("Фон настроек и списков", "Settings and list background")
        case .chatTitles:
            return t("Названия чатов", "Chat names")
        }
    }
    var palettePresetsHeader: String { return t("ГОТОВЫЕ ПАЛИТРЫ", "READY-MADE PALETTES") }
    var paletteOwnHeader: String { return t("СВОИ ЦВЕТА", "YOUR COLORS") }
    var paletteAsTheme: String { return t("как в теме", "theme") }
    var paletteUseTheme: String { return t("Как в теме", "Use the theme's color") }
    var palettePerAccount: String { return t("Свои цвета у каждого аккаунта", "Separate colors per account") }
    var paletteReset: String { return t("Вернуть цвета темы", "Back to theme colors") }
    var palettePick: String { return t("Выбрать цвет…", "Pick a color…") }
    var paletteHex: String { return t("Ввести HEX…", "Enter HEX…") }
    var paletteHexWrong: String { return t("Это не цвет. Нужно, например, #E0446A.", "That's not a color. Use something like #E0446A.") }
    var paletteFooter: String {
        return t(
            "Цвета ложатся поверх любой темы Telegram и меняются сразу. Палитра заменяет все цвета, а строка в «Своих цветах» — один: нажмите на неё, чтобы выбрать цвет пипеткой, палитрой или ввести HEX, или вернуть цвет темы. Второй цвет фона делает градиент. Тёмные палитры лучше смотрятся с ночной темой. Если «Свои цвета у каждого аккаунта» включено, у каждого аккаунта своя палитра. Всё хранится только на этом телефоне.",
            "The colors go over any Telegram theme and apply at once. A palette replaces all colors, a row under \"Your colors\" changes one: tap it to pick a color with the eyedropper or the color picker, enter HEX, or go back to the theme's color. A second background color makes a gradient. Dark palettes look best with the night theme. With \"Separate colors per account\" every account has its own palette. Everything stays on this phone."
        )
    }

    var ghostScopeHeader: String { return t("ГДЕ РАБОТАЕТ", "WHERE IT WORKS") }
    var ghostScopeFooter: String {
        return t(
            "Призрак работает только в отмеченных типах чатов и не работает в чатах из папок-исключений (список чатов папки обновляется, когда меняются папки, и раз в 10 минут). Кнопка призрака в шапке чата важнее этих настроек. «В сети» скрывается сразу для всего аккаунта. Настройки призрака у каждого аккаунта свои — переключите аккаунт, чтобы настроить другой.",
            "Ghost mode works only in the checked types of chats and not in the chats of excepted folders (a folder's chats are worked out again when the folders change and every 10 minutes). The ghost button in the chat header wins over these settings. \"Online\" is hidden for the whole account at once. Every account has its own ghost settings — switch accounts to set up another one."
        )
    }
    var addGhostFolder: String { return t("Исключить папку…", "Except a folder…") }
    var ghostActivityHeader: String { return t("КАКИЕ СТАТУСЫ СКРЫВАТЬ", "WHICH STATUSES TO HIDE") }
    var ghostActivityFooter: String {
        return t(
            "Отмеченные статусы не отправляются, пока включено «Не показывать «печатает…»» или призрак включён кнопкой в чате. Снимите отметку, чтобы собеседник видел, например, что вы записываете голосовое.",
            "Checked statuses are not sent while \"Don't send typing…\" is on or the chat's ghost button is on. Uncheck one to let the other side see it, for example that you are recording a voice message."
        )
    }
    var ghostExtrasHeader: String { return t("ДОПОЛНИТЕЛЬНО", "MORE") }
    var readAllLocally: String { return t("Прочитать всё у себя", "Read everything here") }
    func readAllLocallyDone(_ count: Int) -> String {
        return t("Прочитано у себя: \(count)", "Read here: \(count)")
    }
    var ghostExtrasFooter: String {
        return t(
            "Действуют в чатах, где призрак скрывает «прочитано». «Прочитано после своего сообщения»: когда вы отвечаете в чат, он отмечается прочитанным, и собеседник это видит. Отметка уходит, только когда сервер принял ваше сообщение, и только для этого чата. Остальные чаты по-прежнему не отмечаются, статус «в сети» не появляется. То же после реакции. «Без звука»: ваши сообщения приходят без звука уведомления. «Спрашивать перед историей»: если автор увидит просмотр, перед открытием истории из полосы над чатами появится вопрос. «Прочитать всё у себя» убирает счётчики непрочитанного только на этом телефоне: никому ничего не отправляется, на других устройствах чаты остаются непрочитанными.",
            "These work in chats where ghost mode hides reading. \"Read after I send\": when you write in a chat Telegram's server marks it read anyway — ilvtg does so here too, so the chat doesn't stay unread. The same after a reaction. \"Send silently\": your messages arrive without a notification sound. \"Ask before a story\": if the author would see the view, opening a story from the bar above the chats asks first. \"Read everything here\" clears the unread counters on this phone only: nothing is sent to anyone, other devices still show the chats unread."
        )
    }

    var chatsFilterHeader: String { return t("СКРЫВАТЬ СООБЩЕНИЯ СО СЛОВАМИ", "HIDE MESSAGES CONTAINING") }
    var addFilterWord: String { return t("Добавить слово…", "Add a word…") }
    var filterUsersHeader: String { return t("СКРЫТЫЕ ЛЮДИ", "HIDDEN PEOPLE") }
    var filterFooter: String {
        return t(
            "В группах и каналах сообщения с этими словами (без учёта регистра) и сообщения скрытых людей не показываются на этом устройстве — без блокировки, никто об этом не узнает. Чтобы скрыть человека, нажмите и удерживайте его сообщение → «Скрывать сообщения автора». Нажмите на слово или человека в списке, чтобы убрать из фильтра. Изменения видны после повторного открытия чата.",
            "In groups and channels, messages containing these words (case-insensitive) and messages from hidden people are not shown on this device — nobody is blocked or notified. To hide a person, long-press their message → \"Hide messages from this person\". Tap a word or person in the list to remove them. Changes show after reopening the chat."
        )
    }
    var filterWordTitle: String { return t("Слово или фраза", "Word or phrase") }
    var removeLabel: String { return t("Убрать", "Remove") }
    var chatToolsHeader: String { return t("ЧАТЫ", "CHATS") }
    var chatToolsFooter: String {
        return t(
            "Подтверждение спрашивает перед отправкой голосового (если отпустить кнопку записи), стикера или GIF. Архивирование отправляет в архив без звука новые личные чаты от тех, кого нет в контактах, — кроме ботов и служебных уведомлений Telegram; чаты, появившиеся до включения, не трогаются. «Перевести на устройстве» в меню сообщения использует переводчик iOS (iOS 17.4+): текст не уходит на серверы Telegram, языки один раз скачиваются в настройках iOS. Шаблоны: напишите /имя и отправьте — уйдёт сохранённый текст. Свой текст перед отправкой можно перевести системным меню: выделите текст → «Перевести» → «Заменить переводом». «Скрыть реакции» убирает реакции под сообщениями только с экрана (после повторного открытия чата); ставить реакции можно как обычно. «Лучшее качество»: фото в галерее сразу отмечены HD (2560 пикселей вместо 1280), видео сжимается в максимальном качестве (1080p); для отдельной отправки можно переключить вручную. Без сжатия совсем — «Отправить как файл».",
            "The confirmation asks before a voice message (when you release the record button), a sticker or a GIF is sent. Archiving moves new private chats from people not in your contacts to the archive, muted — except bots and Telegram's service notifications; chats from before you turned it on stay. \"Translate on device\" in the message menu uses the iOS translator (iOS 17.4+): the text does not go to Telegram's servers; languages are downloaded once in the iOS settings. Templates: type /name and send it — the saved text goes instead. To translate your own text before sending, select it → Translate → Replace with Translation. \"Hide reactions\" removes reactions under messages from the screen only (after reopening the chat); you can still react as usual. \"Best quality\": photos in the gallery start as HD (2560 pixels instead of 1280) and videos are compressed in the best quality (1080p); you can switch it for a single send. For no compression at all, use \"Send as File\"."
        )
    }
    var privacyToolsHeader: String { return t("ПРИВАТНОСТЬ", "PRIVACY") }
    var privacyToolsFooter: String {
        return t(
            "Ссылки: из отправляемых и открываемых ссылок убираются метки слежки — utm_*, fbclid, gclid, si= у YouTube и Spotify и подобные. Метаданные: у фото и видео, отправленных файлом (из галереи «как файл» или из «Файлов»), удаляются геопозиция, модель телефона и дата съёмки; сжатые фото Telegram и так отправляет без них. Тревожный жест: встряхните телефон — открытый чат закроется, а приложение заблокируется код-паролем (если он задан). Очистка кэша удаляет загруженные фото, видео, файлы и голосовые через несколько секунд после запуска; медиа сохранённых удалённых сообщений остаются. В переключателе приложений вместо переписки виден логотип. Скрытые чаты пропадают из списка чатов и открываются только отсюда после Face ID. Черновики только на телефоне: недописанный текст не отправляется на серверы Telegram и не появится на других устройствах; черновики, уже сохранённые в облаке раньше, удаляются в Конфиденциальность → Управление данными → «Удалить облачные черновики». Камера в «скрепке» включается только после нажатия на неё, а не при открытии меню вложений; до этого в ячейке камеры заставка. Без превью ссылок: ссылка, которую вы пишете, не уходит в Telegram за превью ещё до отправки, а сообщения со ссылками отправляются без превью.",
            "Links: tracking parameters — utm_*, fbclid, gclid, YouTube and Spotify si= and the like — are removed from links you send and open. Metadata: photos and videos sent as files (from the gallery \"as file\" or from Files) lose their location, phone model and capture date; Telegram already sends compressed photos without them. Panic gesture: shake the phone to close the open chat and lock the app with the passcode (if one is set). Cache cleanup removes downloaded photos, videos, files and voice messages a few seconds after launch; the media of kept deleted messages stays. The app switcher shows the logo instead of your chats. Hidden chats disappear from the chat list and open only from here after Face ID. Drafts on this phone: unfinished text is not sent to Telegram's servers and does not appear on your other devices; drafts already in the cloud are removed in Privacy and Security → Data Settings → Delete All Cloud Drafts. The attach-menu camera starts only when you tap it, not when the attachment menu opens; until then its cell shows a placeholder. No link previews: a link you are typing is not sent to Telegram for a preview before you send it, and messages with links go out without a preview."
        )
    }
    var spyExtrasHeader: String { return t("ДОПОЛНИТЕЛЬНО", "EXTRAS") }
    var spyExtrasFooter: String {
        return t(
            "Дата регистрации считается на устройстве по ID аккаунта и показывает примерный месяц. Точное время «был в сети» работает, когда собеседник его не скрывает.",
            "The registration date is estimated on the device from the account ID and shows an approximate month. The exact \"last seen\" time works when the other person doesn't hide it."
        )
    }
    var openJournal: String { return t("Журнал удалённых сообщений", "Deleted messages journal") }

    public func label(_ preset: IlvVoicePreset) -> String {
        switch preset {
        case .off:
            return t("Без изменений", "Off")
        case .lower:
            return t("Ниже", "Lower")
        case .muchLower:
            return t("Намного ниже", "Much lower")
        case .higher:
            return t("Выше", "Higher")
        case .muchHigher:
            return t("Намного выше", "Much higher")
        }
    }

    public func chatGhost(_ enabled: Bool) -> String {
        return enabled ? t("Режим призрака включён для этого чата", "Ghost mode is on for this chat") : t("Режим призрака выключен для этого чата", "Ghost mode is off for this chat")
    }
}

/// Ghost glyph used for the tab and the chat header button.
public func ilvGhostImage(color: UIColor, size: CGFloat, crossed: Bool) -> UIImage {
    let canvas = CGSize(width: size, height: size)
    return UIGraphicsImageRenderer(size: canvas).image { rendererContext in
        let context = rendererContext.cgContext
        let width = size * 0.66
        let left = (size - width) / 2.0
        let right = left + width
        let top = size * 0.1
        let radius = width / 2.0
        let bottom = size * 0.84
        let wave = size * 0.07

        let path = UIBezierPath()
        path.move(to: CGPoint(x: left, y: top + radius))
        path.addArc(withCenter: CGPoint(x: left + radius, y: top + radius), radius: radius, startAngle: .pi, endAngle: 0.0, clockwise: true)
        path.addLine(to: CGPoint(x: right, y: bottom))
        let scallops = 3
        let step = width / CGFloat(scallops)
        for index in 0 ..< scallops {
            let fromX = right - step * CGFloat(index)
            let toX = fromX - step
            path.addQuadCurve(to: CGPoint(x: toX, y: bottom), controlPoint: CGPoint(x: (fromX + toX) / 2.0, y: bottom + (index % 2 == 0 ? wave : -wave)))
        }
        path.close()
        color.setFill()
        path.fill()

        context.setBlendMode(.clear)
        let eyeWidth = size * 0.1
        let eyeHeight = size * 0.15
        let eyeY = top + radius * 0.75
        UIBezierPath(ovalIn: CGRect(x: left + width * 0.3 - eyeWidth / 2.0, y: eyeY, width: eyeWidth, height: eyeHeight)).fill()
        UIBezierPath(ovalIn: CGRect(x: left + width * 0.7 - eyeWidth / 2.0, y: eyeY, width: eyeWidth, height: eyeHeight)).fill()

        if crossed {
            let start = CGPoint(x: size * 0.12, y: size * 0.1)
            let end = CGPoint(x: size * 0.88, y: size * 0.9)
            context.setLineCap(.round)
            context.setLineWidth(size * 0.16)
            context.move(to: start)
            context.addLine(to: end)
            context.strokePath()

            context.setBlendMode(.normal)
            context.setStrokeColor(color.cgColor)
            context.setLineWidth(size * 0.07)
            context.move(to: start)
            context.addLine(to: end)
            context.strokePath()
        }
    }
}

/// Icon of the "ilvtg" row in the main Settings list.
public let ilvSettingsIcon: UIImage = {
    let size = CGSize(width: 30.0, height: 30.0)
    return UIGraphicsImageRenderer(size: size).image { _ in
        let rect = CGRect(origin: .zero, size: size)
        UIColor(red: 0.69, green: 0.07, blue: 0.23, alpha: 1.0).setFill()
        UIBezierPath(roundedRect: rect, cornerRadius: 8.0).fill()
        let ghost = ilvGhostImage(color: .white, size: 22.0, crossed: false)
        ghost.draw(in: CGRect(x: 4.0, y: 4.0, width: 22.0, height: 22.0))
    }
}()

private extension IlvStrings {
    func title(_ category: IlvCategory) -> String {
        switch category {
        case .privacy:
            return t("Приватность", "Privacy")
        case .messages:
            return t("Сообщения", "Messages")
        case .security:
            return t("Безопасность", "Security")
        case .appearance:
            return t("Оформление", "Customization")
        case .other:
            return t("Другое", "Other")
        }
    }

    func title(_ subpage: IlvSubpage) -> String {
        switch subpage {
        case .ghost:
            return t("Режим призрака", "Ghost Mode")
        case .activity:
            return t("Активность и следы", "Activity & Traces")
        case .privacyTools:
            return t("Приватность и мелочи", "Privacy Extras")
        case .network:
            return t("Реклама и сеть", "Ads & Network")
        case .deleted:
            return t("Удалённые и изменённые", "Deleted & Edited")
        case .bypass:
            return t("Обход ограничений", "Bypass Restrictions")
        case .sending:
            return t("Отправка и чаты", "Sending & Chats")
        case .filters:
            return t("Фильтры", "Filters")
        case .stories:
            return t("Истории", "Stories")
        case .voice:
            return t("Голосовые и кружки", "Voice & Video Messages")
        case .passcode:
            return t("Фейк-пароль", "Fake Passcode")
        case .lockedChats:
            return t("Заблокированные чаты", "Locked Chats")
        case .calls:
            return t("Звонки", "Calls")
        case .colors:
            return t("Свои цвета", "Own Colors")
        case .interface:
            return t("Интерфейс", "Interface")
        case .newYear:
            return t("Новогодний режим", "New Year Mode")
        case .streaks:
            return t("Стрики", "Streaks")
        case .font:
            return t("Шрифт", "Font")
        case .bubbles:
            return t("Прозрачность сообщений", "Message Transparency")
        case .effects:
            return t("Эффекты в чатах", "Chat Effects")
        case .tabs:
            return t("Панель вкладок", "Tab Bar")
        case .location:
            return t("Геопозиция", "Location")
        case .battery:
            return t("Батарея", "Battery")
        case .export:
            return t("Экспорт чата", "Chat Export")
        case .developer:
            return t("Для разработчиков", "For Developers")
        case .notifications:
            return t("Уведомления", "Notifications")
        case .updates:
            return t("Обновления ilvtg", "ilvtg Updates")
        }
    }

    /// The grey text after the title of a subpage row: what is inside.
    func summary(_ subpage: IlvSubpage) -> String {
        switch subpage {
        case .ghost:
            return t("Прочтения, онлайн, набор", "Read receipts, online, typing")
        case .activity:
            return t("Статус, регистрация, слежка", "Last seen, sign-up date, tracking")
        case .privacyTools:
            return t("Метаданные, ссылки, тревога", "Metadata, links, panic")
        case .network:
            return t("Спонсорские сообщения", "Sponsored messages")
        case .deleted:
            return t("Сохранение, история правок", "Keeping, edit history")
        case .bypass:
            return t("Копирование, скриншоты", "Copying, screenshots")
        case .sending:
            return t("Подтверждение, перевод, шаблоны", "Confirmation, translation, templates")
        case .filters:
            return t("Скрывать по словам и людям", "Hide by words and people")
        case .stories:
            return t("Скрыть, скачивать", "Hide, download")
        case .voice:
            return t("Голос, звонки, фон и фильтры", "Voice, calls, background, filters")
        case .passcode:
            return t("Пароль, который стирает всё", "A passcode that erases everything")
        case .lockedChats:
            return t("Face ID на отдельные чаты", "Face ID for single chats")
        case .calls:
            return t("Подтверждение, голос в звонках", "Confirmation, voice in calls")
        case .colors:
            return t("Палитры, сообщения, фон", "Palettes, messages, background")
        case .interface:
            return t("Старый дизайн, стример, ID", "Classic design, streamer, IDs")
        case .newYear:
            return t("Снег, гирлянда, иконка", "Snow, garland, icon")
        case .streaks:
            return t("Огонёк за дни переписки подряд", "A flame for days of chatting in a row")
        case .font:
            return t("Шрифт всего приложения", "The font of the whole app")
        case .bubbles:
            return t("Непрозрачность пузырей", "Bubble opacity")
        case .effects:
            return t("Снег, листопад, конфетти, светлячки", "Snow, leaves, confetti, fireflies")
        case .tabs:
            return t("Порядок, подписи, звонки", "Order, titles, calls")
        case .location:
            return t("Эмуляция геопозиции", "Location emulation")
        case .battery:
            return t("Экономные настройки", "Battery-saving settings")
        case .export:
            return t("В текстовый файл", "To a text file")
        case .developer:
            return t("ОЗУ, ЦП, FPS", "RAM, CPU, FPS")
        case .notifications:
            return t("Без push, от самого приложения", "Without push, from the app itself")
        case .updates:
            return t("Проверка новой версии", "Check for a new version")
        }
    }

    func title(_ page: IlvPage) -> String {
        switch page {
        case .root:
            return ""
        case let .category(category):
            return self.title(category)
        case let .subpage(subpage):
            return self.title(subpage)
        }
    }
}

private final class IlvPrivacyControllerArguments {
    let toggle: (IlvPrivacyOption, Bool) -> Void
    let setGhostMode: (Bool) -> Void
    let setFlag: (IlvFlag, Bool) -> Void
    let choose: (IlvChoice) -> Void
    let perform: (IlvPrivacyAction) -> Void
    let openPage: (IlvPage) -> Void
    let openURL: (String) -> Void
    let unlockChat: (Int64) -> Void
    let remove: (IlvRemovable) -> Void
    let context: AccountContext
    let slide: (IlvSlider, Double) -> Void
    let pickAccent: (String) -> Void
    var paint: (IlvPaint) -> Void = { _ in }

    init(toggle: @escaping (IlvPrivacyOption, Bool) -> Void, setGhostMode: @escaping (Bool) -> Void, setFlag: @escaping (IlvFlag, Bool) -> Void, choose: @escaping (IlvChoice) -> Void, perform: @escaping (IlvPrivacyAction) -> Void, openPage: @escaping (IlvPage) -> Void, openURL: @escaping (String) -> Void, unlockChat: @escaping (Int64) -> Void, remove: @escaping (IlvRemovable) -> Void, context: AccountContext, slide: @escaping (IlvSlider, Double) -> Void, pickAccent: @escaping (String) -> Void) {
        self.remove = remove
        self.context = context
        self.slide = slide
        self.pickAccent = pickAccent
        self.toggle = toggle
        self.setGhostMode = setGhostMode
        self.setFlag = setFlag
        self.choose = choose
        self.perform = perform
        self.openPage = openPage
        self.openURL = openURL
        self.unlockChat = unlockChat
    }
}

/// The categories on the main page. Each opens a page with a chat preview of what it does and
/// a list of its subpages.
private enum IlvCategory: Int, CaseIterable {
    case privacy
    case messages
    case security
    case appearance
    case other
}

/// A row on a category page: opens the switches of one or more sections.
private enum IlvSubpage: Int, CaseIterable {
    case ghost
    case activity
    case privacyTools
    case network
    case deleted
    case bypass
    case sending
    case filters
    case stories
    case voice
    case passcode
    case lockedChats
    case calls
    case newYear
    case streaks
    case colors
    case interface
    case font
    case bubbles
    case effects
    case tabs
    case location
    case battery
    case export
    case developer
    case notifications
    case updates

    var category: IlvCategory {
        switch self {
        case .ghost, .activity, .privacyTools, .network:
            return .privacy
        case .deleted, .bypass, .sending, .filters, .stories, .voice, .notifications:
            return .messages
        case .passcode, .lockedChats, .calls:
            return .security
        case .newYear, .streaks, .colors, .interface, .font, .bubbles, .effects, .tabs:
            return .appearance
        case .location, .battery, .export, .developer, .updates:
            return .other
        }
    }

    var sections: [IlvPrivacySection] {
        switch self {
        case .ghost:
            return [.ghost, .ghostScope, .ghostActivity, .ghostExtras]
        case .activity:
            return [.spyExtras]
        case .privacyTools:
            return [.privacyTools]
        case .network:
            return [.network]
        case .deleted:
            return [.messages, .deletedAlpha]
        case .bypass:
            return [.content]
        case .sending:
            return [.chatTools]
        case .filters:
            return [.filterWords, .filterUsers]
        case .stories:
            return [.stories]
        case .voice:
            return [.voice, .callVoice, .media, .videoBackground, .videoFilter, .videoBeauty]
        case .passcode:
            return [.duress]
        case .lockedChats:
            return [.lockedChats]
        case .calls:
            return [.calls, .callVoice]
        case .colors:
            return [.palettePresets, .paletteOwn, .paletteMore]
        case .interface:
            return [.appearance]
        case .newYear:
            return [.newYear]
        case .streaks:
            return [.streaks]
        case .font:
            return [.appFont]
        case .bubbles:
            return [.bubbleAlpha]
        case .effects:
            return [.chatEffects, .effectLook, .effectAmount, .effectSpeed, .effectPlace]
        case .tabs:
            return [.tabs]
        case .location:
            return [.location]
        case .battery:
            return [.battery]
        case .export:
            return [.tools]
        case .developer:
            return [.developer]
        case .notifications:
            return [.notifications]
        case .updates:
            return [.updates]
        }
    }

    var icon: IlvIcon {
        switch self {
        case .ghost:
            return IlvIcon(symbol: nil, color: 0x8D5CF6)
        case .activity:
            return IlvIcon(symbol: "figure.walk", color: 0x34C759)
        case .privacyTools:
            return IlvIcon(symbol: "hand.raised.fill", color: 0x30B158)
        case .network:
            return IlvIcon(symbol: "antenna.radiowaves.left.and.right", color: 0x007AFF)
        case .deleted:
            return IlvIcon(symbol: "trash.fill", color: 0xFF9500)
        case .bypass:
            return IlvIcon(symbol: "doc.on.doc.fill", color: 0x5856D6)
        case .sending:
            return IlvIcon(symbol: "paperplane.fill", color: 0x007AFF)
        case .filters:
            return IlvIcon(symbol: "line.3.horizontal.decrease", color: 0xFF3B30)
        case .stories:
            return IlvIcon(symbol: "play.circle.fill", color: 0xFF2D55)
        case .voice:
            return IlvIcon(symbol: "waveform", color: 0x30B0C7)
        case .passcode:
            return IlvIcon(symbol: "key.fill", color: 0xFF3B30)
        case .lockedChats:
            return IlvIcon(symbol: "lock.fill", color: 0x007AFF)
        case .calls:
            return IlvIcon(symbol: "phone.fill", color: 0x34C759)
        case .colors:
            return IlvIcon(symbol: "paintpalette.fill", color: 0xFF2D55)
        case .interface:
            return IlvIcon(symbol: "square.grid.2x2.fill", color: 0xAF52DE)
        case .newYear:
            return IlvIcon(symbol: "gift.fill", color: 0xFF3B30)
        case .streaks:
            return IlvIcon(symbol: "flame.fill", color: 0xFF9500)
        case .font:
            return IlvIcon(symbol: "textformat", color: 0x5856D6)
        case .bubbles:
            return IlvIcon(symbol: "bubble.left.fill", color: 0x007AFF)
        case .effects:
            return IlvIcon(symbol: "snowflake", color: 0x5AC8FA)
        case .tabs:
            return IlvIcon(symbol: "rectangle.split.3x1.fill", color: 0xFF9500)
        case .location:
            return IlvIcon(symbol: "location.fill", color: 0x007AFF)
        case .battery:
            return IlvIcon(symbol: "bolt.fill", color: 0x34C759)
        case .export:
            return IlvIcon(symbol: "square.and.arrow.up.fill", color: 0x5856D6)
        case .developer:
            return IlvIcon(symbol: "hammer.fill", color: 0x8E8E93)
        case .notifications:
            return IlvIcon(symbol: "bell.badge.fill", color: 0xFF3B30)
        case .updates:
            return IlvIcon(symbol: "arrow.down.circle.fill", color: 0x007AFF)
        }
    }
}

extension IlvCategory {
    var icon: IlvIcon {
        switch self {
        case .privacy:
            return IlvIcon(symbol: nil, color: 0x8D5CF6)
        case .messages:
            return IlvIcon(symbol: "bubble.left.and.bubble.right.fill", color: 0x007AFF)
        case .security:
            return IlvIcon(symbol: "lock.shield.fill", color: 0x34C759)
        case .appearance:
            return IlvIcon(symbol: "paintbrush.fill", color: 0xFF2D55)
        case .other:
            return IlvIcon(symbol: "ellipsis", color: 0x8E8E93)
        }
    }

    var subpages: [IlvSubpage] {
        return IlvSubpage.allCases.filter { $0.category == self }
    }
}

/// The pages of the ilvtg settings: the main page, a category, or the switches of a subpage.
private enum IlvPage: Equatable {
    case root
    case category(IlvCategory)
    case subpage(IlvSubpage)
}

/// The colored square of a settings row: a white SF Symbol, or the ghost when `symbol` is nil.
private struct IlvIcon: Equatable {
    let symbol: String?
    let color: UInt32
}

private let ilvSourceCodeURL = "https://github.com/ilovedukk-sys/ilvtg"

/// The battery-saving values ilvtg uses as defaults, applied to existing settings.
private func ilvBatterySavingSettings(_ current: MediaAutoDownloadSettings) -> MediaAutoDownloadSettings {
    var settings = current
    settings.energyUsageSettings.autoplayVideo = false
    settings.energyUsageSettings.loopStickers = false
    settings.energyUsageSettings.loopEmoji = false
    settings.energyUsageSettings.extendBackgroundWork = false
    settings.energyUsageSettings.autodownloadInBackground = false
    settings.energyUsageSettings.activationThreshold = max(settings.energyUsageSettings.activationThreshold, 30)
    settings.downloadInBackground = false
    settings.cellular = MediaAutoDownloadConnection(enabled: true, preset: .low, custom: nil)
    if settings.wifi.preset == .high {
        settings.wifi.preset = .medium
    }
    return settings
}

private func ilvTileImage(_ icon: IlvIcon) -> UIImage {
    let size = CGSize(width: 30.0, height: 30.0)
    return UIGraphicsImageRenderer(size: size).image { _ in
        UIColor(rgb: icon.color).setFill()
        UIBezierPath(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 8.0).fill()
        guard let symbol = icon.symbol else {
            let ghost = ilvGhostImage(color: .white, size: 22.0, crossed: false)
            ghost.draw(in: CGRect(x: 4.0, y: 4.0, width: 22.0, height: 22.0))
            return
        }
        let configuration = UIImage.SymbolConfiguration(pointSize: 15.0, weight: .semibold)
        guard let glyph = UIImage(systemName: symbol, withConfiguration: configuration)?.withTintColor(.white, renderingMode: .alwaysOriginal) else {
            return
        }
        let scale = min(1.0, min(20.0 / max(1.0, glyph.size.width), 20.0 / max(1.0, glyph.size.height)))
        let glyphSize = CGSize(width: glyph.size.width * scale, height: glyph.size.height * scale)
        glyph.draw(in: CGRect(x: (size.width - glyphSize.width) / 2.0, y: (size.height - glyphSize.height) / 2.0, width: glyphSize.width, height: glyphSize.height))
    }
}

private func ilvLinkIcon(color: UIColor) -> UIImage {
    let size = CGSize(width: 30.0, height: 30.0)
    return UIGraphicsImageRenderer(size: size).image { _ in
        let configuration = UIImage.SymbolConfiguration(pointSize: 18.0, weight: .regular)
        guard let glyph = UIImage(systemName: "chevron.left.forwardslash.chevron.right", withConfiguration: configuration)?.withTintColor(color, renderingMode: .alwaysOriginal) else {
            return
        }
        let scale = min(1.0, 26.0 / max(1.0, glyph.size.width))
        let glyphSize = CGSize(width: glyph.size.width * scale, height: glyph.size.height * scale)
        glyph.draw(in: CGRect(x: (size.width - glyphSize.width) / 2.0, y: (size.height - glyphSize.height) / 2.0, width: glyphSize.width, height: glyphSize.height))
    }
}

private enum IlvPrivacySection: Int32 {
    case hero
    case categories
    case links
    case ghost
    case messages
    case voice
    case media
    case content
    case appearance
    case bubbleAlpha
    case tabs
    case location
    case duress
    case tools
    case network
    case battery
    case calls
    case stories
    case lockedChats
    case deletedAlpha
    case privacyTools
    case spyExtras
    case filterWords
    case filterUsers
    case chatTools
    case preview
    case accent
    case developer
    case subpages
    case ghostScope
    case ghostActivity
    case ghostExtras
    case palettePresets
    case paletteOwn
    case paletteMore
    case chatEffects
    case effectLook
    case effectAmount
    case effectSpeed
    case effectPlace
    case notifications
    case updates
    case callVoice
    case videoBackground
    case videoFilter
    case videoBeauty
    case appFont
    case newYear
    case streaks
}

/// A row of the "Own colors" page: a ready-made palette or one color.
private enum IlvPaint: Equatable {
    case preset(String)
    case element(IlvPaletteElement)
}

private enum IlvPrivacyAction: Equatable {
    case resetChats
    case clearDeletedMarks
    case exportChat
    case disableLocation
    case setDuress
    case clearDuress
    case clearEditHistory
    case applyBatterySaving
    case openEnergySettings
    case lockChat
    case openJournal
    case addFilterWord
    case openAppIcons
    case openHiddenChats
    case openTracking
    case openTemplates
    case openTextSize
    case renameTabs
    case addGhostFolder
    case readAllLocally
    case resetPalette
    case checkUpdatesNow
    case openCallRecordings
    case barkAddress
    case barkTest

    var isDestructive: Bool {
        switch self {
        case .resetChats, .clearDeletedMarks, .clearDuress, .clearEditHistory, .resetPalette:
            return true
        case .exportChat, .disableLocation, .setDuress, .applyBatterySaving, .openEnergySettings, .lockChat, .openJournal, .addFilterWord, .openAppIcons, .openHiddenChats, .openTracking, .openTemplates, .openTextSize, .renameTabs, .addGhostFolder, .readAllLocally, .checkUpdatesNow, .openCallRecordings, .barkAddress, .barkTest:
            return false
        }
    }
}

/// Switches that are not IlvPrivacyOption values.
private enum IlvFlag: Equatable {
    case showCallsTab
    case showTabTitles
    case palettePerAccount
    case effectsEverywhere
    case videoBeauty
    case newYear
    case bark
}

/// One-of-many rows.
private enum IlvChoice: Equatable {
    case voice(IlvVoicePreset)
    case bubbleAlpha(Double)
    case deletedAlpha(Double)
    case duressAction(IlvDuress.Action)
    case tabOrder(String)
    case activity(IlvActivityKind)
    case chatEffect(IlvChatEffect)
    case snowLook(IlvChatEffect.SnowLook)
    case effectAmount(IlvChatEffect.Amount)
    case effectSpeed(IlvChatEffect.Speed)
    case callVoice(IlvVoicePreset)
    case videoBackground(IlvVideoBackground)
    case videoFilter(IlvVideoFilter)
    case appFont(IlvAppFont)
}

private enum IlvSlider: Equatable {
    case bubbleAlpha
    case deletedAlpha
}

private enum IlvRemovable: Equatable {
    case filterWord(String)
    case filterUser(Int64)
    case ghostFolder(Int32)
}

private enum IlvPrivacyEntry: ItemListNodeEntry {
    case hero(Int32, String, String)
    case row(Int32, IlvPrivacySection, IlvPage, IlvIcon, String, String)
    case link(Int32, String, String, String)
    case lockedChat(Int32, Int64, String)
    case removable(Int32, IlvPrivacySection, IlvRemovable, String)
    case preview(Int32, IlvCategory, Double, String)
    case slider(Int32, IlvPrivacySection, IlvSlider, String, Double)
    case colors(Int32, String)
    case header(Int32, IlvPrivacySection, String)
    case ghostMaster(Int32, String, Bool)
    case toggle(Int32, IlvPrivacySection, IlvPrivacyOption, String, Bool)
    case flag(Int32, IlvPrivacySection, IlvFlag, String, Bool)
    case choice(Int32, IlvPrivacySection, IlvChoice, String, Bool)
    case info(Int32, IlvPrivacySection, String)
    case action(Int32, IlvPrivacySection, IlvPrivacyAction, String)
    case footer(Int32, IlvPrivacySection, String)
    case paint(Int32, IlvPrivacySection, IlvPaint, [UInt32], String, String)

    var section: ItemListSectionId {
        switch self {
        case let .paint(_, section, _, _, _, _):
            return section.rawValue
        case .hero:
            return IlvPrivacySection.hero.rawValue
        case let .row(_, section, _, _, _, _):
            return section.rawValue
        case .link:
            return IlvPrivacySection.links.rawValue
        case .lockedChat:
            return IlvPrivacySection.lockedChats.rawValue
        case let .removable(_, section, _, _):
            return section.rawValue
        case .preview:
            return IlvPrivacySection.preview.rawValue
        case let .slider(_, section, _, _, _):
            return section.rawValue
        case .colors:
            return IlvPrivacySection.accent.rawValue
        case let .header(_, section, _):
            return section.rawValue
        case .ghostMaster:
            return IlvPrivacySection.ghost.rawValue
        case let .toggle(_, section, _, _, _):
            return section.rawValue
        case let .flag(_, section, _, _, _):
            return section.rawValue
        case let .choice(_, section, _, _, _):
            return section.rawValue
        case let .info(_, section, _):
            return section.rawValue
        case let .action(_, section, _, _):
            return section.rawValue
        case let .footer(_, section, _):
            return section.rawValue
        }
    }

    var stableId: Int32 {
        switch self {
        case let .paint(id, _, _, _, _, _):
            return id
        case let .hero(id, _, _):
            return id
        case let .row(id, _, _, _, _, _):
            return id
        case let .link(id, _, _, _):
            return id
        case let .lockedChat(id, _, _):
            return id
        case let .removable(id, _, _, _):
            return id
        case let .preview(id, _, _, _):
            return id
        case let .slider(id, _, _, _, _):
            return id
        case let .colors(id, _):
            return id
        case let .header(id, _, _):
            return id
        case let .ghostMaster(id, _, _):
            return id
        case let .toggle(id, _, _, _, _):
            return id
        case let .flag(id, _, _, _, _):
            return id
        case let .choice(id, _, _, _, _):
            return id
        case let .info(id, _, _):
            return id
        case let .action(id, _, _, _):
            return id
        case let .footer(id, _, _):
            return id
        }
    }

    static func ==(lhs: IlvPrivacyEntry, rhs: IlvPrivacyEntry) -> Bool {
        switch lhs {
        case let .paint(lhsId, lhsSection, lhsPaint, lhsColors, lhsTitle, lhsLabel):
            if case let .paint(rhsId, rhsSection, rhsPaint, rhsColors, rhsTitle, rhsLabel) = rhs, lhsId == rhsId, lhsSection == rhsSection, lhsPaint == rhsPaint, lhsColors == rhsColors, lhsTitle == rhsTitle, lhsLabel == rhsLabel {
                return true
            } else {
                return false
            }
        case let .hero(lhsId, lhsTitle, lhsSubtitle):
            if case let .hero(rhsId, rhsTitle, rhsSubtitle) = rhs, lhsId == rhsId, lhsTitle == rhsTitle, lhsSubtitle == rhsSubtitle {
                return true
            } else {
                return false
            }
        case let .row(lhsId, lhsSection, lhsPage, lhsIcon, lhsTitle, lhsLabel):
            if case let .row(rhsId, rhsSection, rhsPage, rhsIcon, rhsTitle, rhsLabel) = rhs, lhsId == rhsId, lhsSection == rhsSection, lhsPage == rhsPage, lhsIcon == rhsIcon, lhsTitle == rhsTitle, lhsLabel == rhsLabel {
                return true
            } else {
                return false
            }
        case let .lockedChat(lhsId, lhsPeerId, lhsTitle):
            if case let .lockedChat(rhsId, rhsPeerId, rhsTitle) = rhs, lhsId == rhsId, lhsPeerId == rhsPeerId, lhsTitle == rhsTitle {
                return true
            } else {
                return false
            }
        case let .preview(lhsId, lhsCategory, lhsAlpha, lhsAccent):
            if case let .preview(rhsId, rhsCategory, rhsAlpha, rhsAccent) = rhs, lhsId == rhsId, lhsCategory == rhsCategory, lhsAlpha == rhsAlpha, lhsAccent == rhsAccent {
                return true
            } else {
                return false
            }
        case let .slider(lhsId, lhsSection, lhsSlider, lhsTitle, lhsValue):
            if case let .slider(rhsId, rhsSection, rhsSlider, rhsTitle, rhsValue) = rhs, lhsId == rhsId, lhsSection == rhsSection, lhsSlider == rhsSlider, lhsTitle == rhsTitle, lhsValue == rhsValue {
                return true
            } else {
                return false
            }
        case let .colors(lhsId, lhsSelected):
            if case let .colors(rhsId, rhsSelected) = rhs, lhsId == rhsId, lhsSelected == rhsSelected {
                return true
            } else {
                return false
            }
        case let .removable(lhsId, lhsSection, lhsValue, lhsTitle):
            if case let .removable(rhsId, rhsSection, rhsValue, rhsTitle) = rhs, lhsId == rhsId, lhsSection == rhsSection, lhsValue == rhsValue, lhsTitle == rhsTitle {
                return true
            } else {
                return false
            }
        case let .link(lhsId, lhsTitle, lhsValue, lhsURL):
            if case let .link(rhsId, rhsTitle, rhsValue, rhsURL) = rhs, lhsId == rhsId, lhsTitle == rhsTitle, lhsValue == rhsValue, lhsURL == rhsURL {
                return true
            } else {
                return false
            }
        case let .header(lhsId, lhsSection, lhsText):
            if case let .header(rhsId, rhsSection, rhsText) = rhs, lhsId == rhsId, lhsSection == rhsSection, lhsText == rhsText {
                return true
            } else {
                return false
            }
        case let .ghostMaster(lhsId, lhsText, lhsValue):
            if case let .ghostMaster(rhsId, rhsText, rhsValue) = rhs, lhsId == rhsId, lhsText == rhsText, lhsValue == rhsValue {
                return true
            } else {
                return false
            }
        case let .toggle(lhsId, lhsSection, lhsOption, lhsText, lhsValue):
            if case let .toggle(rhsId, rhsSection, rhsOption, rhsText, rhsValue) = rhs, lhsId == rhsId, lhsSection == rhsSection, lhsOption == rhsOption, lhsText == rhsText, lhsValue == rhsValue {
                return true
            } else {
                return false
            }
        case let .flag(lhsId, lhsSection, lhsFlag, lhsText, lhsValue):
            if case let .flag(rhsId, rhsSection, rhsFlag, rhsText, rhsValue) = rhs, lhsId == rhsId, lhsSection == rhsSection, lhsFlag == rhsFlag, lhsText == rhsText, lhsValue == rhsValue {
                return true
            } else {
                return false
            }
        case let .choice(lhsId, lhsSection, lhsChoice, lhsText, lhsValue):
            if case let .choice(rhsId, rhsSection, rhsChoice, rhsText, rhsValue) = rhs, lhsId == rhsId, lhsSection == rhsSection, lhsChoice == rhsChoice, lhsText == rhsText, lhsValue == rhsValue {
                return true
            } else {
                return false
            }
        case let .info(lhsId, lhsSection, lhsText):
            if case let .info(rhsId, rhsSection, rhsText) = rhs, lhsId == rhsId, lhsSection == rhsSection, lhsText == rhsText {
                return true
            } else {
                return false
            }
        case let .action(lhsId, lhsSection, lhsAction, lhsText):
            if case let .action(rhsId, rhsSection, rhsAction, rhsText) = rhs, lhsId == rhsId, lhsSection == rhsSection, lhsAction == rhsAction, lhsText == rhsText {
                return true
            } else {
                return false
            }
        case let .footer(lhsId, lhsSection, lhsText):
            if case let .footer(rhsId, rhsSection, rhsText) = rhs, lhsId == rhsId, lhsSection == rhsSection, lhsText == rhsText {
                return true
            } else {
                return false
            }
        }
    }

    static func <(lhs: IlvPrivacyEntry, rhs: IlvPrivacyEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! IlvPrivacyControllerArguments
        switch self {
        case let .paint(_, _, paint, colors, title, label):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, icon: ilvSwatchImage(colors, border: presentationData.theme.list.itemBlocksSeparatorColor), title: title, label: label, sectionId: self.section, style: .blocks, disclosureStyle: .none, action: {
                arguments.paint(paint)
            })
        case let .hero(_, title, subtitle):
            return IlvSettingsHeroItem(presentationData: presentationData, title: title, subtitle: subtitle, sectionId: self.section)
        case let .row(_, _, page, icon, title, label):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, icon: ilvTileImage(icon), title: title, label: label, sectionId: self.section, style: .blocks, action: {
                arguments.openPage(page)
            })
        case let .link(_, title, value, url):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, icon: ilvLinkIcon(color: presentationData.theme.list.itemPrimaryTextColor), title: title, label: value, labelStyle: .coloredText(presentationData.theme.list.itemAccentColor), sectionId: self.section, style: .blocks, disclosureStyle: .none, action: {
                arguments.openURL(url)
            })
        case let .lockedChat(_, peerId, title):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: title, label: IlvStrings().unlockLabel, labelStyle: .coloredText(presentationData.theme.list.itemDestructiveColor), sectionId: self.section, style: .blocks, disclosureStyle: .none, action: {
                arguments.unlockChat(peerId)
            })
        case let .preview(_, category, _, _):
            let fullPresentationData = arguments.context.sharedContext.currentPresentationData.with { $0 }
            let messages = ilvPreviewMessages(category, strings: IlvStrings(), presentationStrings: fullPresentationData.strings)
            return ThemeSettingsChatPreviewItem(context: arguments.context, systemStyle: .glass, theme: fullPresentationData.theme, componentTheme: fullPresentationData.theme, strings: fullPresentationData.strings, sectionId: self.section, fontSize: fullPresentationData.chatFontSize, chatBubbleCorners: fullPresentationData.chatBubbleCorners, wallpaper: fullPresentationData.chatWallpaper, dateTimeFormat: fullPresentationData.dateTimeFormat, nameDisplayOrder: fullPresentationData.nameDisplayOrder, messageItems: messages)
        case let .slider(_, _, slider, title, value):
            return IlvSliderItem(presentationData: presentationData, title: title, value: value, minValue: 0.2, maxValue: 1.0, valueText: { value in
                return "\(Int((value * 100.0).rounded()))%"
            }, sectionId: self.section, updated: { value in
                arguments.slide(slider, value)
            })
        case let .colors(_, selected):
            let options = IlvAppearance.accentPresets.map { IlvColorOption(id: $0.0, color: UIColor(rgb: presentationData.theme.overallDarkAppearance ? $0.2 : $0.1)) }
            return IlvColorRowItem(presentationData: presentationData, options: options, selected: selected, sectionId: self.section, select: { id in
                arguments.pickAccent(id)
            })
        case let .removable(_, _, value, title):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: title, label: IlvStrings().removeLabel, labelStyle: .coloredText(presentationData.theme.list.itemDestructiveColor), sectionId: self.section, style: .blocks, disclosureStyle: .none, action: {
                arguments.remove(value)
            })
        case let .header(_, _, text):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: text, sectionId: self.section)
        case let .ghostMaster(_, text, value):
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: .glass, title: text, value: value, sectionId: self.section, style: .blocks, updated: { updatedValue in
                arguments.setGhostMode(updatedValue)
            })
        case let .toggle(_, _, option, text, value):
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: .glass, title: text, value: value, sectionId: self.section, style: .blocks, updated: { updatedValue in
                arguments.toggle(option, updatedValue)
            })
        case let .flag(_, _, flag, text, value):
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: .glass, title: text, value: value, sectionId: self.section, style: .blocks, updated: { updatedValue in
                arguments.setFlag(flag, updatedValue)
            })
        case let .choice(_, _, choice, text, value):
            return ItemListCheckboxItem(presentationData: presentationData, systemStyle: .glass, title: text, style: .left, checked: value, zeroSeparatorInsets: false, sectionId: self.section, action: {
                arguments.choose(choice)
            })
        case let .info(_, _, text):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: text, label: "", sectionId: self.section, style: .blocks, disclosureStyle: .none, action: nil)
        case let .action(_, _, action, text):
            return ItemListActionItem(presentationData: presentationData, systemStyle: .glass, title: text, kind: action.isDestructive ? .destructive : .generic, alignment: .natural, sectionId: self.section, style: .blocks, action: {
                arguments.perform(action)
            })
        case let .footer(_, _, text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        }
    }
}

private struct IlvPrivacyState: Equatable {
    var values: [IlvPrivacyOption: Bool]
    var voicePreset: IlvVoicePreset
    var overriddenChats: Int
    var deletedMarks: Int
    var editHistoryCount: Int
    var bubbleAlpha: Double
    var deletedAlpha: Double
    var hideTabTitles: Bool
    var emulatedLatitude: Double?
    var emulatedLongitude: Double?
    var duressSet: Bool
    var duressAction: IlvDuress.Action
    var lockedChatIds: [Int64]
    var filterWords: [String]
    var filterUserIds: [Int64]
    var tabOrder: String
    var accentId: String
    var shownActivities: [String]
    var ghostFolderIds: [Int32]
    var palette: [String: UInt32]
    var palettePerAccount: Bool
    var palettePreset: String?
    var chatEffect: IlvChatEffect
    var snowLook: IlvChatEffect.SnowLook
    var effectAmount: IlvChatEffect.Amount
    var effectSpeed: IlvChatEffect.Speed
    var effectsEverywhere: Bool
    var callVoice: IlvVoicePreset
    var videoBackground: IlvVideoBackground
    var videoFilter: IlvVideoFilter
    var videoBeauty: Bool
    var appFont: IlvAppFont
    var newYear: Bool
    var barkEnabled: Bool
    var barkAddress: String
    var barkResult: IlvBark.Result?

    static func current() -> IlvPrivacyState {
        var values: [IlvPrivacyOption: Bool] = [:]
        for option in IlvPrivacyOption.allCases {
            values[option] = IlvPrivacy.isEnabled(option)
        }
        let coordinate = IlvLocationEmulation.coordinate
        return IlvPrivacyState(values: values, voicePreset: IlvVoicePreset.current, overriddenChats: IlvGhost.overriddenChatCount(), deletedMarks: IlvDeletedMessages.count, editHistoryCount: IlvEditHistory.count, bubbleAlpha: IlvAppearance.bubbleAlpha, deletedAlpha: IlvAppearance.deletedMessageAlpha, hideTabTitles: IlvTabs.hideTitles, emulatedLatitude: coordinate?.0, emulatedLongitude: coordinate?.1, duressSet: IlvDuress.isSet, duressAction: IlvDuress.action, lockedChatIds: IlvChatLock.lockedPeerIds, filterWords: IlvFilter.words, filterUserIds: IlvFilter.userIds.sorted(), tabOrder: IlvTabs.order, accentId: IlvAppearance.accentId, shownActivities: IlvActivityFilter.shownKinds().map { $0.rawValue }.sorted(), ghostFolderIds: IlvGhostFolders.folderIds(), palette: ilvCurrentPalette(), palettePerAccount: IlvPalette.isPerAccount, palettePreset: IlvPalette.currentPresetId, chatEffect: IlvChatEffect.current, snowLook: IlvChatEffect.snowLook, effectAmount: IlvChatEffect.amount, effectSpeed: IlvChatEffect.speed, effectsEverywhere: IlvChatEffect.everywhere, callVoice: IlvVoicePreset.call, videoBackground: IlvVideoEffects.background, videoFilter: IlvVideoEffects.filter, videoBeauty: IlvVideoEffects.beauty, appFont: IlvAppFont.current, newYear: IlvNewYear.isEnabled, barkEnabled: IlvBark.isEnabled, barkAddress: IlvBark.address, barkResult: IlvBark.result)
    }

    func value(_ option: IlvPrivacyOption) -> Bool {
        return self.values[option] ?? option.defaultValue
    }
}

/// Sample messages at the top of a category page that show what the category does.
private func ilvPreviewMessages(_ category: IlvCategory, strings: IlvStrings, presentationStrings: PresentationStrings) -> [ChatPreviewMessageItem] {
    switch category {
    case .privacy:
        return [
            ChatPreviewMessageItem(outgoing: false, reply: nil, text: strings.t("Ты тут? Не вижу, что ты онлайн 👀", "Are you there? I can't see you online 👀"), nameColor: .preset(.blue), backgroundEmojiId: nil),
            ChatPreviewMessageItem(outgoing: true, reply: nil, text: strings.t("Читаю, но меня не видно 👻", "Reading, but you can't see me 👻"), nameColor: .preset(.blue), backgroundEmojiId: nil)
        ]
    case .messages:
        var deleted = ChatPreviewMessageItem(outgoing: false, reply: nil, text: strings.t("Это сообщение удалили, а оно осталось", "This message was deleted, but it stayed"), nameColor: .preset(.blue), backgroundEmojiId: nil)
        deleted.ilvDeleted = true
        var edited = ChatPreviewMessageItem(outgoing: true, reply: nil, text: strings.t("А это я исправил — история правок сохранена", "And this one I edited — the edit history is kept"), nameColor: .preset(.blue), backgroundEmojiId: nil)
        edited.ilvEdited = true
        return [deleted, edited]
    case .security:
        return [
            ChatPreviewMessageItem(outgoing: false, reply: nil, text: strings.t("Дай телефон, посмотрю переписку", "Give me your phone, I'll read your chats"), nameColor: .preset(.blue), backgroundEmojiId: nil),
            ChatPreviewMessageItem(outgoing: true, reply: nil, text: strings.t("Держи 🔒 Без Face ID ничего не откроется", "Here 🔒 Nothing opens without Face ID"), nameColor: .preset(.blue), backgroundEmojiId: nil)
        ]
    case .appearance:
        return [
            ChatPreviewMessageItem(outgoing: false, reply: (presentationStrings.Appearance_PreviewReplyAuthor, presentationStrings.Appearance_PreviewReplyText), text: strings.t("Сообщения в ilvtg выглядят так", "This is how messages look in ilvtg"), nameColor: .preset(.blue), backgroundEmojiId: nil),
            ChatPreviewMessageItem(outgoing: true, reply: nil, text: strings.t("Прозрачность и цвет видны сразу 🍒", "Transparency and color show right away 🍒"), nameColor: .preset(.blue), backgroundEmojiId: nil)
        ]
    case .other:
        return [
            ChatPreviewMessageItem(outgoing: false, reply: nil, text: strings.t("Ты где сейчас?", "Where are you now?"), nameColor: .preset(.blue), backgroundEmojiId: nil),
            ChatPreviewMessageItem(outgoing: true, reply: nil, text: strings.t("В Париже 📍 (на самом деле нет)", "In Paris 📍 (not really)"), nameColor: .preset(.blue), backgroundEmojiId: nil)
        ]
    }
}

private func ilvRootEntries(state: IlvPrivacyState) -> [IlvPrivacyEntry] {
    let strings = IlvStrings()
    var entries: [IlvPrivacyEntry] = []
    let telegramVersion = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? ""
    // The build number is the GitHub Actions run number (ci/build.py), the one in the name of the
    // build's download, so that builds of the same version can be told apart.
    let build = (Bundle.main.infoDictionary?["CFBundleVersion"] as? String) ?? ""
    var versionLine = ilvVersion
    if !build.isEmpty {
        versionLine += " · " + strings.t("сборка", "build") + " " + build
    }
    if !telegramVersion.isEmpty {
        versionLine += " · Telegram " + telegramVersion
    }
    entries.append(.hero(0, "ilvtg", versionLine))
    entries.append(.header(1, .categories, strings.categoriesHeader))
    var id: Int32 = 2
    for category in IlvCategory.allCases {
        var label = ""
        if category == .privacy {
            label = strings.t("Призрак: ", "Ghost: ") + (IlvPrivacyOption.ghostOptions.contains(where: { state.value($0) }) ? strings.on : strings.off)
        }
        entries.append(.row(id, .categories, .category(category), category.icon, strings.title(category), label))
        id += 1
    }
    entries.append(.header(20, .links, strings.linksHeader))
    entries.append(.link(21, strings.sourceCode, "GitHub", ilvSourceCodeURL))
    return entries
}

private func ilvCategoryEntries(state: IlvPrivacyState, category: IlvCategory) -> [IlvPrivacyEntry] {
    let strings = IlvStrings()
    var entries: [IlvPrivacyEntry] = []
    entries.append(.preview(1, category, state.bubbleAlpha, state.accentId))
    if category == .appearance {
        entries.append(.header(2, .accent, strings.t("АКЦЕНТНЫЙ ЦВЕТ", "ACCENT COLOR")))
        entries.append(.colors(3, state.accentId))
        entries.append(.footer(4, .accent, strings.t("Цвет кнопок, ссылок и ваших сообщений во встроенных темах. Если в Telegram выбран свой цвет темы, он остаётся. Если цвет не сменился сразу, перезапустите приложение. Палитры и цвет каждого элемента — в «Своих цветах» ниже; акцент оттуда важнее этого.", "The color of buttons, links and your messages in the built-in themes. A color you picked in Telegram's own theme settings stays. If it doesn't change right away, restart the app. Palettes and the color of each element are under \"Own Colors\" below; an accent set there wins over this one.")))
    }
    var id: Int32 = 10
    for subpage in category.subpages {
        var label = strings.summary(subpage)
        if subpage == .ghost {
            label = (IlvPrivacyOption.ghostOptions.contains(where: { state.value($0) }) ? strings.on : strings.off) + " · " + label
        }
        entries.append(.row(id, .subpages, .subpage(subpage), subpage.icon, strings.title(subpage), label))
        id += 1
    }
    return entries
}

private func ilvPrivacyEntries(state: IlvPrivacyState, showCallsTab: Bool, lockedChats: [(Int64, String)], hiddenUsers: [(Int64, String)], folders: [(Int32, String)], page: IlvPage) -> [IlvPrivacyEntry] {
    switch page {
    case .root:
        return ilvRootEntries(state: state)
    case let .category(category):
        return ilvCategoryEntries(state: state, category: category)
    case let .subpage(subpage):
        let sections = subpage.sections.map { $0.rawValue }
        return ilvAllSettingsEntries(state: state, showCallsTab: showCallsTab, lockedChats: lockedChats, hiddenUsers: hiddenUsers, folders: folders).filter { entry in
            return sections.contains(entry.section)
        }
    }
}

private func ilvAllSettingsEntries(state: IlvPrivacyState, showCallsTab: Bool, lockedChats: [(Int64, String)], hiddenUsers: [(Int64, String)], folders: [(Int32, String)]) -> [IlvPrivacyEntry] {
    let strings = IlvStrings()
    var entries: [IlvPrivacyEntry] = []

    entries.append(.header(0, .ghost, strings.ghostHeader))
    entries.append(.ghostMaster(1, strings.ghostMaster, IlvPrivacyOption.ghostOptions.allSatisfy { state.value($0) }))
    var id: Int32 = 2
    for option in IlvPrivacyOption.ghostOptions + [.showChatGhostButton] {
        entries.append(.toggle(id, .ghost, option, strings.label(option), state.value(option)))
        id += 1
    }
    if state.overriddenChats > 0 {
        entries.append(.action(18, .ghost, .resetChats, strings.resetChats(state.overriddenChats)))
    }
    entries.append(.footer(19, .ghost, strings.ghostFooter))

    // The ids of the ghost page's other sections sort after the ghost section (the page shows
    // only ghost sections).
    entries.append(.header(2200, .palettePresets, strings.palettePresetsHeader))
    var presetId: Int32 = 2201
    for preset in IlvPalette.presets {
        let swatch = [preset.colors[.accent], preset.colors[.outgoingBubble], preset.colors[.chatBackground]].compactMap { $0 }
        entries.append(.paint(presetId, .palettePresets, .preset(preset.id), swatch, strings.t(preset.titleRu, preset.titleEn), state.palettePreset == preset.id ? "✓" : ""))
        presetId += 1
    }
    entries.append(.header(2300, .paletteOwn, strings.paletteOwnHeader))
    var elementId: Int32 = 2301
    for element in IlvPaletteElement.allCases {
        let value = state.palette[element.rawValue]
        entries.append(.paint(elementId, .paletteOwn, .element(element), value.map { [$0] } ?? [], strings.label(element), value.map { IlvPalette.hexString($0) } ?? strings.paletteAsTheme))
        elementId += 1
    }
    entries.append(.flag(2350, .paletteMore, .palettePerAccount, strings.palettePerAccount, state.palettePerAccount))
    if !state.palette.isEmpty {
        entries.append(.action(2351, .paletteMore, .resetPalette, strings.paletteReset))
    }
    entries.append(.footer(2399, .paletteMore, strings.paletteFooter))

    entries.append(.header(2000, .ghostScope, strings.ghostScopeHeader))
    entries.append(.toggle(2001, .ghostScope, .ghostInPrivateChats, strings.label(.ghostInPrivateChats), state.value(.ghostInPrivateChats)))
    entries.append(.toggle(2002, .ghostScope, .ghostInGroups, strings.label(.ghostInGroups), state.value(.ghostInGroups)))
    var folderId: Int32 = 2003
    for (id, title) in folders where state.ghostFolderIds.contains(id) {
        entries.append(.removable(folderId, .ghostScope, .ghostFolder(id), strings.t("Кроме папки «\(title)»", "Except folder \"\(title)\"")))
        folderId += 1
    }
    if folders.contains(where: { !state.ghostFolderIds.contains($0.0) }) {
        entries.append(.action(2098, .ghostScope, .addGhostFolder, strings.addGhostFolder))
    }
    entries.append(.footer(2099, .ghostScope, strings.ghostScopeFooter))

    entries.append(.header(2100, .ghostActivity, strings.ghostActivityHeader))
    var activityId: Int32 = 2101
    for kind in IlvActivityKind.allCases {
        entries.append(.choice(activityId, .ghostActivity, .activity(kind), strings.label(kind), !state.shownActivities.contains(kind.rawValue)))
        activityId += 1
    }
    entries.append(.footer(2149, .ghostActivity, strings.ghostActivityFooter))

    entries.append(.header(2150, .ghostExtras, strings.ghostExtrasHeader))
    entries.append(.toggle(2151, .ghostExtras, .ghostReadAfterSend, strings.label(.ghostReadAfterSend), state.value(.ghostReadAfterSend)))
    entries.append(.toggle(2152, .ghostExtras, .ghostReadAfterReaction, strings.label(.ghostReadAfterReaction), state.value(.ghostReadAfterReaction)))
    entries.append(.toggle(2153, .ghostExtras, .ghostSilentSend, strings.label(.ghostSilentSend), state.value(.ghostSilentSend)))
    entries.append(.toggle(2154, .ghostExtras, .ghostStoryWarning, strings.label(.ghostStoryWarning), state.value(.ghostStoryWarning)))
    entries.append(.action(2155, .ghostExtras, .readAllLocally, strings.readAllLocally))
    entries.append(.footer(2199, .ghostExtras, strings.ghostExtrasFooter))

    entries.append(.header(20, .messages, strings.messagesHeader))
    entries.append(.toggle(21, .messages, .keepDeletedMessages, strings.label(.keepDeletedMessages), state.value(.keepDeletedMessages)))
    entries.append(.toggle(22, .messages, .keepSelfDestructing, strings.label(.keepSelfDestructing), state.value(.keepSelfDestructing)))
    entries.append(.toggle(23, .messages, .replayViewOnce, strings.label(.replayViewOnce), state.value(.replayViewOnce)))
    entries.append(.toggle(24, .messages, .keepEditHistory, strings.label(.keepEditHistory), state.value(.keepEditHistory)))
    if state.deletedMarks > 0 {
        entries.append(.action(37, .messages, .clearDeletedMarks, strings.clearDeletedMarks(state.deletedMarks)))
    }
    if state.editHistoryCount > 0 {
        entries.append(.action(38, .messages, .clearEditHistory, strings.clearEditHistory(state.editHistoryCount)))
    }
    entries.append(.action(36, .messages, .openJournal, strings.openJournal))
    entries.append(.footer(39, .messages, strings.messagesFooter + "\n\n" + strings.editHistoryFooter))

    entries.append(.header(160, .spyExtras, strings.spyExtrasHeader))
    entries.append(.toggle(161, .spyExtras, .showRegistrationDate, strings.label(.showRegistrationDate), state.value(.showRegistrationDate)))
    entries.append(.toggle(162, .spyExtras, .exactLastSeen, strings.label(.exactLastSeen), state.value(.exactLastSeen)))
    entries.append(.toggle(163, .spyExtras, .secondsInTimestamps, strings.label(.secondsInTimestamps), state.value(.secondsInTimestamps)))
    entries.append(.toggle(164, .spyExtras, .notifyTrackedOnline, strings.label(.notifyTrackedOnline), state.value(.notifyTrackedOnline)))
    entries.append(.action(165, .spyExtras, .openTracking, strings.t("Слежка за активностью…", "Activity tracking…")))
    entries.append(.footer(179, .spyExtras, strings.spyExtrasFooter))

    entries.append(.header(140, .deletedAlpha, strings.deletedAlphaHeader))
    entries.append(.slider(141, .deletedAlpha, .deletedAlpha, strings.t("Непрозрачность", "Opacity"), state.deletedAlpha))
    entries.append(.footer(159, .deletedAlpha, strings.deletedAlphaFooter))

    entries.append(.header(80, .content, strings.contentHeader))
    entries.append(.toggle(81, .content, .ignoreCopyProtection, strings.label(.ignoreCopyProtection), state.value(.ignoreCopyProtection)))
    entries.append(.toggle(82, .content, .hideScreenshots, strings.label(.hideScreenshots), state.value(.hideScreenshots)))
    entries.append(.toggle(83, .content, .ignoreIosRestrictions, strings.label(.ignoreIosRestrictions), state.value(.ignoreIosRestrictions)))
    entries.append(.toggle(84, .content, .ignoreAllRestrictions, strings.label(.ignoreAllRestrictions), state.value(.ignoreAllRestrictions)))
    entries.append(.toggle(85, .content, .showSensitiveContent, strings.label(.showSensitiveContent), state.value(.showSensitiveContent)))
    entries.append(.footer(99, .content, strings.contentFooter))

    entries.append(.header(1000, .voice, strings.voiceHeader))
    id = 1001
    for preset in IlvVoicePreset.allCases {
        entries.append(.choice(id, .voice, .voice(preset), strings.label(preset), state.voicePreset == preset))
        id += 1
    }

    entries.append(.header(1010, .callVoice, strings.callVoiceHeader))
    var callVoiceId: Int32 = 1011
    for preset in IlvVoicePreset.allCases {
        entries.append(.choice(callVoiceId, .callVoice, .callVoice(preset), strings.label(preset), state.callVoice == preset))
        callVoiceId += 1
    }
    entries.append(.footer(1039, .callVoice, strings.callVoiceFooter))

    entries.append(.header(1040, .media, strings.mediaHeader))
    entries.append(.toggle(1041, .media, .blurFacesInVideoMessages, strings.label(.blurFacesInVideoMessages), state.value(.blurFacesInVideoMessages)))
    entries.append(.toggle(1042, .media, .rearCameraVideoMessages, strings.label(.rearCameraVideoMessages), state.value(.rearCameraVideoMessages)))
    entries.append(.footer(1079, .media, strings.mediaFooter))

    entries.append(.header(1100, .videoBackground, strings.videoBackgroundHeader))
    var backgroundId: Int32 = 1101
    for background in IlvVideoBackground.allCases {
        entries.append(.choice(backgroundId, .videoBackground, .videoBackground(background), strings.label(background), state.videoBackground == background))
        backgroundId += 1
    }
    entries.append(.header(1120, .videoFilter, strings.videoFilterHeader))
    var videoFilterId: Int32 = 1121
    for filter in IlvVideoFilter.allCases {
        entries.append(.choice(videoFilterId, .videoFilter, .videoFilter(filter), strings.label(filter), state.videoFilter == filter))
        videoFilterId += 1
    }
    entries.append(.header(1140, .videoBeauty, strings.videoBeautyHeader))
    entries.append(.flag(1141, .videoBeauty, .videoBeauty, strings.videoBeauty, state.videoBeauty))
    entries.append(.footer(1159, .videoBeauty, strings.videoEffectsFooter))

    entries.append(.header(2700, .appFont, strings.appFontHeader))
    var fontId: Int32 = 2701
    for font in IlvAppFont.allCases {
        entries.append(.choice(fontId, .appFont, .appFont(font), strings.label(font), state.appFont == font))
        fontId += 1
    }
    entries.append(.footer(2729, .appFont, strings.appFontFooter))

    entries.append(.header(200, .appearance, strings.appearanceHeader))
    entries.append(.toggle(201, .appearance, .classicDesign, strings.label(.classicDesign), state.value(.classicDesign)))
    entries.append(.toggle(202, .appearance, .streamerMode, strings.label(.streamerMode), state.value(.streamerMode)))
    entries.append(.toggle(207, .appearance, .streamerWhileRecording, strings.label(.streamerWhileRecording), state.value(.streamerWhileRecording)))
    entries.append(.toggle(203, .appearance, .showPeerId, strings.label(.showPeerId), state.value(.showPeerId)))
    entries.append(.toggle(204, .appearance, .hidePremiumPromos, strings.label(.hidePremiumPromos), state.value(.hidePremiumPromos)))
    entries.append(.action(205, .appearance, .openAppIcons, strings.t("Иконка приложения…", "App icon…")))
    entries.append(.action(206, .appearance, .openTextSize, strings.t("Размер текста и скругление сообщений…", "Text size and message corners…")))
    entries.append(.footer(219, .appearance, strings.appearanceFooter + "\n\n" + strings.streamerFooter))

    entries.append(.header(220, .bubbleAlpha, strings.bubbleAlphaHeader))
    entries.append(.slider(221, .bubbleAlpha, .bubbleAlpha, strings.t("Непрозрачность", "Opacity"), state.bubbleAlpha))

    entries.append(.header(230, .chatEffects, strings.chatEffectsHeader))
    var effectId: Int32 = 2600
    for effect in IlvChatEffect.allCases {
        entries.append(.choice(effectId, .chatEffects, .chatEffect(effect), strings.label(effect), state.chatEffect == effect))
        effectId += 1
    }
    if state.chatEffect != .off {
        if state.chatEffect == .snow {
            entries.append(.header(2620, .effectLook, strings.snowLookHeader))
            var lookId: Int32 = 2621
            for look in IlvChatEffect.SnowLook.allCases {
                entries.append(.choice(lookId, .effectLook, .snowLook(look), strings.label(look), state.snowLook == look))
                lookId += 1
            }
        }
        entries.append(.header(2630, .effectAmount, strings.effectAmountHeader))
        var amountId: Int32 = 2631
        for amount in IlvChatEffect.Amount.allCases {
            entries.append(.choice(amountId, .effectAmount, .effectAmount(amount), strings.label(amount), state.effectAmount == amount))
            amountId += 1
        }
        entries.append(.header(2640, .effectSpeed, strings.effectSpeedHeader))
        var speedId: Int32 = 2641
        for speed in IlvChatEffect.Speed.allCases {
            entries.append(.choice(speedId, .effectSpeed, .effectSpeed(speed), strings.label(speed), state.effectSpeed == speed))
            speedId += 1
        }
        entries.append(.header(2650, .effectPlace, strings.effectPlaceHeader))
        entries.append(.flag(2651, .effectPlace, .effectsEverywhere, strings.effectsEverywhere, state.effectsEverywhere))
        entries.append(.footer(2659, .effectPlace, strings.chatEffectsFooter))
    } else {
        entries.append(.footer(2619, .chatEffects, strings.chatEffectsFooter))
    }

    entries.append(.header(2760, .streaks, strings.streaksHeader))
    entries.append(.toggle(2761, .streaks, .showStreaks, strings.label(.showStreaks), state.value(.showStreaks)))
    if state.value(.showStreaks) {
        entries.append(.toggle(2762, .streaks, .streakReminders, strings.label(.streakReminders), state.value(.streakReminders)))
    }
    entries.append(.footer(2769, .streaks, strings.streaksFooter))

    entries.append(.header(2750, .newYear, strings.newYearHeader))
    entries.append(.flag(2751, .newYear, .newYear, strings.newYearToggle, state.newYear))
    entries.append(.footer(2759, .newYear, strings.newYearFooter))

    entries.append(.header(240, .tabs, strings.tabsHeader))
    entries.append(.flag(242, .tabs, .showCallsTab, strings.showCallsTab, showCallsTab))
    entries.append(.flag(243, .tabs, .showTabTitles, strings.showTabTitles, !state.hideTabTitles))
    entries.append(.choice(244, .tabs, .tabOrder("standard"), strings.t("Порядок: стандартный", "Order: standard"), state.tabOrder == "standard"))
    entries.append(.choice(245, .tabs, .tabOrder("chatsFirst"), strings.t("Порядок: чаты первыми", "Order: chats first"), state.tabOrder == "chatsFirst"))
    entries.append(.choice(246, .tabs, .tabOrder("chatsLast"), strings.t("Порядок: чаты справа", "Order: chats on the right"), state.tabOrder == "chatsLast"))
    entries.append(.action(247, .tabs, .renameTabs, strings.t("Переименовать вкладку…", "Rename a tab…")))

    entries.append(.header(260, .location, strings.locationHeader))
    if let latitude = state.emulatedLatitude, let longitude = state.emulatedLongitude {
        entries.append(.info(261, .location, strings.locationOn(latitude, longitude)))
        entries.append(.action(262, .location, .disableLocation, strings.locationDisable))
    } else {
        entries.append(.info(261, .location, strings.locationOff))
    }
    entries.append(.footer(279, .location, strings.locationFooter))

    entries.append(.header(280, .duress, strings.duressHeader))
    entries.append(.action(281, .duress, .setDuress, state.duressSet ? strings.duressChange : strings.duressSet))
    if state.duressSet {
        entries.append(.action(282, .duress, .clearDuress, strings.duressClear))
    }
    entries.append(.choice(283, .duress, .duressAction(.logout), strings.duressLogout, state.duressAction == .logout))
    entries.append(.choice(284, .duress, .duressAction(.deleteAccounts), strings.duressDelete, state.duressAction == .deleteAccounts))
    entries.append(.footer(299, .duress, strings.duressFooter))

    entries.append(.header(100, .stories, strings.storiesHeader))
    entries.append(.toggle(101, .stories, .hideStories, strings.label(.hideStories), state.value(.hideStories)))
    entries.append(.toggle(102, .stories, .downloadStories, strings.label(.downloadStories), state.value(.downloadStories)))
    entries.append(.footer(119, .stories, strings.storiesFooter))

    entries.append(.header(400, .lockedChats, strings.lockedChatsHeader))
    var lockedId: Int32 = 401
    for (peerId, title) in lockedChats {
        entries.append(.lockedChat(lockedId, peerId, title))
        lockedId += 1
    }
    entries.append(.action(498, .lockedChats, .lockChat, strings.lockChat))
    entries.append(.footer(499, .lockedChats, strings.lockedChatsFooter))

    entries.append(.header(360, .battery, strings.batteryHeader))
    entries.append(.action(361, .battery, .applyBatterySaving, strings.batteryApply))
    entries.append(.action(362, .battery, .openEnergySettings, strings.batteryOpen))
    entries.append(.footer(379, .battery, strings.batteryFooter))

    entries.append(.header(380, .calls, strings.t("ЗВОНКИ", "CALLS")))
    entries.append(.toggle(381, .calls, .confirmCalls, strings.label(.confirmCalls), state.value(.confirmCalls)))
    entries.append(.toggle(382, .calls, .callsViaServer, strings.label(.callsViaServer), state.value(.callsViaServer)))
    entries.append(.toggle(383, .calls, .recordCalls, strings.label(.recordCalls), state.value(.recordCalls)))
    if state.value(.recordCalls) {
        entries.append(.toggle(384, .calls, .recordCallsBeep, strings.label(.recordCallsBeep), state.value(.recordCallsBeep)))
    }
    entries.append(.action(385, .calls, .openCallRecordings, strings.t("Записи звонков…", "Call recordings…")))
    entries.append(.footer(399, .calls, strings.callsFooter + "\n\n" + strings.callRecordingFooter))

    entries.append(.header(290, .developer, strings.t("ДЛЯ РАЗРАБОТЧИКОВ", "FOR DEVELOPERS")))
    entries.append(.toggle(291, .developer, .developerStats, strings.label(.developerStats), state.value(.developerStats)))
    entries.append(.footer(292, .developer, strings.t("Плавающая панель поверх приложения: сколько памяти занимает ilvtg и сколько ещё доступно, загрузка процессора (100% — одно ядро полностью), число потоков, кадров в секунду, нагрев телефона, заряд и время работы. Перетаскивайте панель пальцем, нажатие сворачивает и разворачивает её. Обновляется раз в секунду, пока включена.", "A floating panel over the app: how much memory ilvtg uses and how much is still available, CPU load (100% = one core fully busy), threads, frames per second, thermal state, battery and uptime. Drag it to move it, tap to collapse or expand. Updates every second while on.")))
    entries.append(.header(3000, .notifications, strings.t("УВЕДОМЛЕНИЯ БЕЗ PUSH", "NOTIFICATIONS WITHOUT PUSH")))
    entries.append(.toggle(3001, .notifications, .localNotifications, strings.label(.localNotifications), state.value(.localNotifications)))
    if state.value(.localNotifications) {
        entries.append(.toggle(3002, .notifications, .localNotificationPreviews, strings.label(.localNotificationPreviews), state.value(.localNotificationPreviews)))
    }
    entries.append(.flag(3003, .notifications, .bark, strings.t("Уведомления через Bark", "Notifications through Bark"), state.barkEnabled))
    if state.barkEnabled {
        if state.barkAddress.isEmpty {
            entries.append(.action(3004, .notifications, .barkAddress, strings.t("Указать адрес Bark…", "Set the Bark address…")))
        } else {
            entries.append(.action(3004, .notifications, .barkAddress, strings.t("Адрес Bark: ", "Bark address: ") + ilvBarkShortAddress(state.barkAddress)))
            entries.append(.action(3005, .notifications, .barkTest, strings.t("Отправить проверку в Bark", "Send a test to Bark")))
        }
        if let result = state.barkResult {
            switch result {
            case let .registered(accounts):
                entries.append(.info(3006, .notifications, accounts > 1 ? strings.t("Подключено для \(accounts) аккаунтов: Telegram шлёт уведомления в Bark.", "Connected for \(accounts) accounts: Telegram sends notifications to Bark.") : strings.t("Подключено: Telegram шлёт уведомления в Bark.", "Connected: Telegram sends notifications to Bark.")))
            case let .failed(reason):
                entries.append(.info(3006, .notifications, strings.t("Не подключено: \(reason)", "Not connected: \(reason)")))
            }
        }
    }
    entries.append(.footer(3019, .notifications, strings.t(
        "Push-уведомления от Telegram не приходят в приложение без подписи Apple, поэтому ilvtg показывает уведомления сам: сразу после того, как вы вышли из приложения, и каждый раз, когда iOS даёт ему обновиться в фоне. Это не мгновенно: iOS сама решает, как часто будить приложение (обычно раз в 15 минут — несколько часов, чаще, если вы часто открываете ilvtg). Нужно включить «Обновление контента» для ilvtg в настройках iOS и не смахивать приложение из переключателя. Отключённые в Telegram чаты не уведомляют, скрытые чаты не показываются, а при код-пароле, в заблокированных и секретных чатах видно только «Новое сообщение».",
        "Telegram's push notifications don't reach an app without Apple's signature, so ilvtg shows notifications itself: right after you leave the app, and every time iOS lets it refresh in the background. It isn't instant: iOS decides how often to wake the app (usually every 15 minutes to a few hours, more often if you open ilvtg a lot). Turn on Background App Refresh for ilvtg in the iOS settings and don't swipe the app away in the app switcher. Muted chats don't notify, hidden chats are never shown, and with a passcode, in locked and secret chats only \"New message\" is shown."
    ) + "\n\n" + strings.t(
        "Bark — мгновенно, даже когда ilvtg закрыт. Установите бесплатное приложение Bark из App Store, скопируйте из него свой адрес (https://api.day.app/…) и вставьте сюда. Telegram будет присылать уведомления на этот адрес, а Bark покажет «ilvtg: Новые сообщения» — без имён и текста. Содержимое Telegram шифрует ключом, который ilvtg сразу выбрасывает, поэтому прочитать его не может никто: ни Bark, ни Apple, ни ilvtg. Telegram узнаёт адрес Bark, а Bark — только время уведомлений. Можно указать и свой сервер Bark. Отключённые в Telegram чаты не уведомляют.",
        "Bark: instant, even while ilvtg is closed. Install the free Bark app from the App Store, copy your address from it (https://api.day.app/…) and paste it here. Telegram sends notifications to that address and Bark shows \"ilvtg: New messages\", without names or text. Telegram encrypts the content for a key that ilvtg throws away at once, so nobody can read it: not Bark, not Apple, not ilvtg. Telegram learns the Bark address and Bark only when notifications come. Your own Bark server works too. Muted chats don't notify."
    )))

    entries.append(.header(3100, .updates, strings.t("ОБНОВЛЕНИЯ", "UPDATES")))
    entries.append(.toggle(3101, .updates, .checkUpdates, strings.label(.checkUpdates), state.value(.checkUpdates)))
    entries.append(.action(3102, .updates, .checkUpdatesNow, strings.t("Проверить сейчас", "Check now")))
    entries.append(.footer(3119, .updates, strings.t(
        "Раз в день ilvtg спрашивает у GitHub номер последней версии и, если вышла новая, предлагает открыть страницу релиза. Запрос уходит только на api.github.com и не содержит ничего о вас, но GitHub видит ваш IP-адрес. Поэтому по умолчанию выключено. Сейчас установлена версия \(ilvVersion).",
        "Once a day ilvtg asks GitHub for the latest version number and, if a new one is out, offers to open the release page. The request goes only to api.github.com and carries nothing about you, but GitHub sees your IP address, so this is off by default. Installed version: \(ilvVersion)."
    )))

    entries.append(.header(300, .tools, strings.toolsHeader))
    entries.append(.action(301, .tools, .exportChat, strings.exportChat))
    entries.append(.footer(319, .tools, strings.exportFooter))

    entries.append(.header(500, .privacyTools, strings.privacyToolsHeader))
    entries.append(.toggle(501, .privacyTools, .cleanLinks, strings.label(.cleanLinks), state.value(.cleanLinks)))
    entries.append(.toggle(502, .privacyTools, .stripMetadata, strings.label(.stripMetadata), state.value(.stripMetadata)))
    entries.append(.toggle(503, .privacyTools, .panicShake, strings.label(.panicShake), state.value(.panicShake)))
    entries.append(.toggle(504, .privacyTools, .clearCacheOnLaunch, strings.label(.clearCacheOnLaunch), state.value(.clearCacheOnLaunch)))
    entries.append(.toggle(505, .privacyTools, .appSwitcherShield, strings.label(.appSwitcherShield), state.value(.appSwitcherShield)))
    entries.append(.toggle(507, .privacyTools, .localDrafts, strings.label(.localDrafts), state.value(.localDrafts)))
    entries.append(.toggle(508, .privacyTools, .attachCameraOnTap, strings.label(.attachCameraOnTap), state.value(.attachCameraOnTap)))
    entries.append(.toggle(509, .privacyTools, .noLinkPreviews, strings.label(.noLinkPreviews), state.value(.noLinkPreviews)))
    entries.append(.action(506, .privacyTools, .openHiddenChats, strings.t("Скрытые чаты…", "Hidden chats…")))
    entries.append(.footer(519, .privacyTools, strings.privacyToolsFooter))

    entries.append(.header(600, .chatTools, strings.chatToolsHeader))
    entries.append(.toggle(601, .chatTools, .confirmMediaSend, strings.label(.confirmMediaSend), state.value(.confirmMediaSend)))
    entries.append(.toggle(602, .chatTools, .autoArchiveStrangers, strings.label(.autoArchiveStrangers), state.value(.autoArchiveStrangers)))
    entries.append(.toggle(603, .chatTools, .translateOnDevice, strings.label(.translateOnDevice), state.value(.translateOnDevice)))
    entries.append(.toggle(604, .chatTools, .hideReactions, strings.label(.hideReactions), state.value(.hideReactions)))
    entries.append(.toggle(606, .chatTools, .highQualityMedia, strings.label(.highQualityMedia), state.value(.highQualityMedia)))
    entries.append(.action(605, .chatTools, .openTemplates, strings.t("Шаблоны сообщений…", "Message templates…")))
    entries.append(.footer(619, .chatTools, strings.chatToolsFooter))

    entries.append(.header(620, .filterWords, strings.chatsFilterHeader))
    var filterId: Int32 = 621
    for word in state.filterWords.prefix(150) {
        entries.append(.removable(filterId, .filterWords, .filterWord(word), word))
        filterId += 1
    }
    entries.append(.action(798, .filterWords, .addFilterWord, strings.addFilterWord))

    if !hiddenUsers.isEmpty {
        entries.append(.header(800, .filterUsers, strings.filterUsersHeader))
        var hiddenId: Int32 = 801
        for (userId, title) in hiddenUsers.prefix(150) {
            entries.append(.removable(hiddenId, .filterUsers, .filterUser(userId), title))
            hiddenId += 1
        }
    }
    entries.append(.footer(999, hiddenUsers.isEmpty ? .filterWords : .filterUsers, strings.filterFooter))

    entries.append(.header(320, .network, strings.networkHeader))
    entries.append(.toggle(321, .network, .blockSponsored, strings.label(.blockSponsored), state.value(.blockSponsored)))
    entries.append(.footer(350, .network, strings.networkFooter))

    return entries
}

private func ilvStartChatExport(context: AccountContext, peerId: EnginePeer.Id, controller: ViewController?) {
    let strings = IlvStrings()
    let presentationData = context.sharedContext.currentPresentationData.with { $0 }
    let disposable = MetaDisposable()
    let progress = OverlayStatusController(theme: presentationData.theme, type: .loading(cancelled: {
        disposable.dispose()
    }))
    controller?.present(progress, in: .window(.root))

    disposable.set((ilvExportChat(account: context.account, peerId: peerId)
    |> deliverOnMainQueue).start(next: { [weak progress, weak controller] event in
        switch event {
        case .progress:
            break
        case let .completed(url):
            progress?.dismiss()
            let activityController = UIActivityViewController(activityItems: [url], applicationActivities: nil)
            activityController.completionWithItemsHandler = { _, _, _, _ in
                // The export holds the whole chat: do not leave it in the temporary folder.
                try? FileManager.default.removeItem(at: url)
            }
            if let view = controller?.view {
                activityController.popoverPresentationController?.sourceView = view
                activityController.popoverPresentationController?.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1.0, height: 1.0)
            }
            context.sharedContext.applicationBindings.presentNativeController(activityController)
        case .failed:
            progress?.dismiss()
            controller?.present(UndoOverlayController(presentationData: presentationData, content: .info(title: strings.exportTitle, text: strings.exportFailed, timeout: nil, customUndoText: nil), elevatedLayout: false, action: { _ in
                return false
            }), in: .window(.root))
        }
    }))
}

/// Asks for the fake passcode twice in a native alert.
private func ilvPresentDuressPrompt(context: AccountContext, completion: @escaping (Bool) -> Void) {
    let strings = IlvStrings()
    let alert = UIAlertController(title: strings.duressPromptTitle, message: strings.duressPromptText, preferredStyle: .alert)
    for _ in 0 ..< 2 {
        alert.addTextField(configurationHandler: { textField in
            textField.isSecureTextEntry = true
            textField.keyboardType = .asciiCapable
            textField.autocorrectionType = .no
            textField.autocapitalizationType = .none
        })
    }
    alert.addAction(UIAlertAction(title: strings.cancel, style: .cancel, handler: { _ in
        completion(false)
    }))
    alert.addAction(UIAlertAction(title: strings.save, style: .default, handler: { [weak alert] _ in
        let first = alert?.textFields?.first?.text ?? ""
        let second = alert?.textFields?.last?.text ?? ""
        if first.isEmpty || first != second {
            completion(false)
            let presentationData = context.sharedContext.currentPresentationData.with { $0 }
            context.sharedContext.mainWindow?.present(UndoOverlayController(presentationData: presentationData, content: .info(title: nil, text: strings.duressMismatch, timeout: nil, customUndoText: nil), elevatedLayout: false, action: { _ in
                return false
            }), on: .root, blockInteraction: false, completion: {})
            return
        }
        IlvDuress.set(code: first)
        completion(true)
    }))
    context.sharedContext.applicationBindings.presentNativeController(alert)
}

/// Picks a tab, then asks for its new title (empty: Telegram's title).
private func ilvPresentTabRename(context: AccountContext) {
    let strings = IlvStrings()
    let presentationStrings = context.sharedContext.currentPresentationData.with { $0 }.strings
    let tabs = [presentationStrings.DialogList_Title, presentationStrings.Calls_TabTitle, presentationStrings.Settings_Title]
    let sheet = UIAlertController(title: strings.t("Какую вкладку переименовать?", "Which tab?"), message: nil, preferredStyle: .actionSheet)
    for original in tabs {
        let current = IlvTabs.titles[original] ?? original
        sheet.addAction(UIAlertAction(title: current, style: .default, handler: { _ in
            let alert = UIAlertController(title: original, message: strings.t("Оставьте пустым, чтобы вернуть стандартное название.", "Leave empty for the default title."), preferredStyle: .alert)
            alert.addTextField(configurationHandler: { field in
                field.text = IlvTabs.titles[original]
                field.placeholder = original
            })
            alert.addAction(UIAlertAction(title: strings.cancel, style: .cancel, handler: nil))
            alert.addAction(UIAlertAction(title: strings.save, style: .default, handler: { [weak alert] _ in
                let value = (alert?.textFields?.first?.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                var titles = IlvTabs.titles
                titles[original] = value.isEmpty ? nil : String(value.prefix(20))
                IlvTabs.titles = titles
            }))
            context.sharedContext.applicationBindings.presentNativeController(alert)
        }))
    }
    sheet.addAction(UIAlertAction(title: strings.cancel, style: .cancel, handler: nil))
    context.sharedContext.applicationBindings.presentNativeController(sheet)
}

// MARK: - Own colors

private func ilvCurrentPalette() -> [String: UInt32] {
    var result: [String: UInt32] = [:]
    for element in IlvPaletteElement.allCases {
        if let value = IlvPalette.color(element) {
            result[element.rawValue] = value
        }
    }
    return result
}

/// The icon of a palette row: a circle split into the given colors; an empty ring for "as in the theme".
private func ilvSwatchImage(_ colors: [UInt32], border: UIColor) -> UIImage {
    let size = CGSize(width: 30.0, height: 30.0)
    return UIGraphicsImageRenderer(size: size).image { renderer in
        let context = renderer.cgContext
        let rect = CGRect(origin: .zero, size: size).insetBy(dx: 1.0, dy: 1.0)
        let circle = UIBezierPath(ovalIn: rect)
        if colors.isEmpty {
            border.setStroke()
            circle.lineWidth = 1.5
            let dashes: [CGFloat] = [3.0, 3.0]
            circle.setLineDash(dashes, count: dashes.count, phase: 0.0)
            circle.stroke()
            return
        }
        context.saveGState()
        circle.addClip()
        let sliceWidth = rect.width / CGFloat(colors.count)
        for (index, color) in colors.enumerated() {
            UIColor(rgb: color).setFill()
            context.fill(CGRect(x: rect.minX + sliceWidth * CGFloat(index), y: rect.minY, width: sliceWidth + 0.5, height: rect.height))
        }
        context.restoreGState()
        border.setStroke()
        circle.lineWidth = 1.0
        circle.stroke()
    }
}

/// Keeps the color picker's delegate alive while the picker is on screen.
private final class IlvColorPickerHandler: NSObject, UIColorPickerViewControllerDelegate {
    let picked: (UIColor) -> Void
    static var current: IlvColorPickerHandler?

    init(picked: @escaping (UIColor) -> Void) {
        self.picked = picked
    }

    func colorPickerViewController(_ viewController: UIColorPickerViewController, didSelect color: UIColor, continuously: Bool) {
        if !continuously {
            self.picked(color)
        }
    }

    func colorPickerViewControllerDidFinish(_ viewController: UIColorPickerViewController) {
        self.picked(viewController.selectedColor)
        IlvColorPickerHandler.current = nil
    }
}

/// Pick a color (iOS color picker with eyedropper), type HEX, or go back to the theme's color.
private func ilvPresentPaletteMenu(context: AccountContext, element: IlvPaletteElement, completion: @escaping () -> Void) {
    let strings = IlvStrings()
    let current = IlvPalette.color(element)
    let sheet = UIAlertController(title: strings.label(element), message: current.map { IlvPalette.hexString($0) }, preferredStyle: .actionSheet)
    sheet.addAction(UIAlertAction(title: strings.palettePick, style: .default, handler: { _ in
        let picker = UIColorPickerViewController()
        picker.supportsAlpha = false
        picker.title = strings.label(element)
        if let current = current {
            picker.selectedColor = UIColor(rgb: current)
        }
        let handler = IlvColorPickerHandler(picked: { color in
            var red: CGFloat = 0.0
            var green: CGFloat = 0.0
            var blue: CGFloat = 0.0
            color.getRed(&red, green: &green, blue: &blue, alpha: nil)
            // The picker can return colors outside sRGB (Display P3): keep each part in 0...255.
            let part: (CGFloat) -> UInt32 = { UInt32((min(1.0, max(0.0, $0)) * 255.0).rounded()) }
            let value = (part(red) << 16) | (part(green) << 8) | part(blue)
            if IlvPalette.color(element) != value {
                IlvPalette.setColor(element, value)
                completion()
            }
        })
        IlvColorPickerHandler.current = handler
        picker.delegate = handler
        context.sharedContext.applicationBindings.presentNativeController(picker)
    }))
    sheet.addAction(UIAlertAction(title: strings.paletteHex, style: .default, handler: { _ in
        let alert = UIAlertController(title: strings.label(element), message: nil, preferredStyle: .alert)
        alert.addTextField(configurationHandler: { field in
            field.text = current.map { IlvPalette.hexString($0) }
            field.placeholder = "#E0446A"
            field.autocorrectionType = .no
            field.autocapitalizationType = .allCharacters
        })
        alert.addAction(UIAlertAction(title: strings.cancel, style: .cancel, handler: nil))
        alert.addAction(UIAlertAction(title: strings.save, style: .default, handler: { [weak alert] _ in
            guard let value = IlvPalette.parse(alert?.textFields?.first?.text ?? "") else {
                let presentationData = context.sharedContext.currentPresentationData.with { $0 }
                context.sharedContext.mainWindow?.present(UndoOverlayController(presentationData: presentationData, content: .info(title: nil, text: strings.paletteHexWrong, timeout: nil, customUndoText: nil), elevatedLayout: false, action: { _ in
                    return false
                }), on: .root, blockInteraction: false, completion: {})
                return
            }
            IlvPalette.setColor(element, value)
            completion()
        }))
        context.sharedContext.applicationBindings.presentNativeController(alert)
    }))
    if current != nil {
        sheet.addAction(UIAlertAction(title: strings.paletteUseTheme, style: .destructive, handler: { _ in
            IlvPalette.setColor(element, nil)
            completion()
        }))
    }
    sheet.addAction(UIAlertAction(title: strings.cancel, style: .cancel, handler: nil))
    context.sharedContext.applicationBindings.presentNativeController(sheet)
}

/// Asks for a word or phrase to hide.
private func ilvPresentFilterWordPrompt(context: AccountContext, completion: @escaping () -> Void) {
    let strings = IlvStrings()
    let alert = UIAlertController(title: strings.filterWordTitle, message: nil, preferredStyle: .alert)
    alert.addTextField(configurationHandler: { textField in
        textField.autocorrectionType = .no
        textField.autocapitalizationType = .none
    })
    alert.addAction(UIAlertAction(title: strings.cancel, style: .cancel, handler: nil))
    alert.addAction(UIAlertAction(title: strings.save, style: .default, handler: { [weak alert] _ in
        IlvFilter.addWord(alert?.textFields?.first?.text ?? "")
        completion()
    }))
    context.sharedContext.applicationBindings.presentNativeController(alert)
}

/// The Bark address without most of its key, for the settings row.
private func ilvBarkShortAddress(_ address: String) -> String {
    guard let base = IlvBark.baseURL(address) else {
        return address
    }
    let key = base.lastPathComponent
    let host = base.host ?? ""
    return host + "/" + String(key.prefix(4)) + (key.count > 4 ? "…" : "")
}

private func ilvPresentBarkAddressPrompt(context: AccountContext, completion: @escaping () -> Void) {
    let strings = IlvStrings()
    let alert = UIAlertController(title: strings.t("Адрес Bark", "Bark address"), message: strings.t("Скопируйте адрес из приложения Bark: https://api.day.app/ваш_ключ. Подойдёт и один ключ, и адрес своего сервера Bark.", "Copy the address from the Bark app: https://api.day.app/your_key. The key alone or your own Bark server's address work too."), preferredStyle: .alert)
    alert.addTextField(configurationHandler: { textField in
        textField.text = IlvBark.address
        textField.placeholder = "https://api.day.app/…"
        textField.autocorrectionType = .no
        textField.autocapitalizationType = .none
        textField.keyboardType = .URL
        textField.clearButtonMode = .whileEditing
    })
    alert.addAction(UIAlertAction(title: strings.cancel, style: .cancel, handler: { _ in
        completion()
    }))
    alert.addAction(UIAlertAction(title: strings.save, style: .default, handler: { [weak alert] _ in
        let text = alert?.textFields?.first?.text ?? ""
        if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && IlvBark.baseURL(text) == nil {
            let error = UIAlertController(title: strings.t("Неверный адрес", "Invalid address"), message: strings.t("Нужен адрес вида https://api.day.app/ваш_ключ или сам ключ.", "It should look like https://api.day.app/your_key, or be the key alone."), preferredStyle: .alert)
            error.addAction(UIAlertAction(title: "OK", style: .default, handler: nil))
            context.sharedContext.applicationBindings.presentNativeController(error)
            completion()
            return
        }
        IlvBark.address = text
        completion()
    }))
    context.sharedContext.applicationBindings.presentNativeController(alert)
}

/// Registers (or removes) the Bark address with Telegram for every logged-in account.
private func ilvApplyBark(context: AccountContext, completion: @escaping () -> Void) {
    let _ = (context.sharedContext.activeAccountContexts
    |> take(1)
    |> mapToSignal { contexts -> Signal<String?, NoError> in
        return IlvBark.apply(accounts: contexts.accounts.map { $0.1.account })
    }
    |> deliverOnMainQueue).start(next: { _ in
        completion()
    })
    completion()
}

private func ilvSettingsController(context: AccountContext, page: IlvPage) -> ViewController {
    let strings = IlvStrings()
    // Ghost settings belong to the account these settings were opened from.
    IlvGhostScope.current = context.account.ilvGhostScope
    let statePromise = ValuePromise(IlvPrivacyState.current(), ignoreRepeated: true)
    let refresh = {
        statePromise.set(IlvPrivacyState.current())
    }

    var pushControllerImpl: ((ViewController) -> Void)?
    var exportImpl: ((EnginePeer.Id) -> Void)?
    var showToastImpl: ((String) -> Void)?

    let accountManager = context.sharedContext.accountManager
    let showCallsTab: Signal<Bool, NoError> = accountManager.sharedData(keys: [ApplicationSpecificSharedDataKeys.callListSettings])
    |> map { sharedData -> Bool in
        return (sharedData.entries[ApplicationSpecificSharedDataKeys.callListSettings]?.get(CallListSettings.self) ?? CallListSettings.defaultSettings).showTab
    }
    |> distinctUntilChanged

    let arguments = IlvPrivacyControllerArguments(toggle: { option, value in
        IlvPrivacy.setEnabled(option, value)
        if value && option == .localNotifications {
            ilvRequestNotificationPermission()
        }
        if option == .highQualityMedia {
            ilvApplyMediaQuality(switchChanged: true)
        }
        if option == .showStreaks {
            NotificationCenter.default.post(name: IlvStreaks.didChangeNotification, object: nil)
        }
        if option == .showStreaks || option == .streakReminders {
            IlvStreaks.refreshReminder()
        }
        NotificationCenter.default.post(name: Notification.Name("ilvtg.settingsChanged"), object: nil)
        refresh()
    }, setGhostMode: { value in
        IlvPrivacy.setGhostModeEnabled(value)
        refresh()
    }, setFlag: { flag, value in
        switch flag {
        case .showTabTitles:
            IlvTabs.hideTitles = !value
        case .palettePerAccount:
            IlvPalette.isPerAccount = value
        case .effectsEverywhere:
            IlvChatEffect.everywhere = value
        case .newYear:
            IlvNewYear.isEnabled = value
            ilvApplyNewYearIcon(context: context, enabled: value)
        case .bark:
            IlvBark.isEnabled = value
            if value && IlvBark.baseURL(IlvBark.address) == nil {
                ilvPresentBarkAddressPrompt(context: context, completion: {
                    ilvApplyBark(context: context, completion: refresh)
                })
            } else {
                ilvApplyBark(context: context, completion: refresh)
            }
        case .videoBeauty:
            IlvVideoEffects.beauty = value
        case .showCallsTab:
            let _ = updateCallListSettingsInteractively(accountManager: accountManager, { settings in
                return settings.withUpdatedShowTab(value)
            }).start()
        }
        refresh()
    }, choose: { choice in
        switch choice {
        case let .voice(preset):
            IlvVoicePreset.current = preset
        case let .bubbleAlpha(value):
            IlvAppearance.bubbleAlpha = value
        case let .deletedAlpha(value):
            IlvAppearance.deletedMessageAlpha = value
        case let .duressAction(action):
            IlvDuress.action = action
        case let .tabOrder(order):
            IlvTabs.order = order
        case let .activity(kind):
            IlvActivityFilter.setShown(kind, !IlvActivityFilter.shownKinds().contains(kind))
        case let .chatEffect(effect):
            IlvChatEffect.current = effect
        case let .snowLook(look):
            IlvChatEffect.snowLook = look
        case let .effectAmount(amount):
            IlvChatEffect.amount = amount
        case let .effectSpeed(speed):
            IlvChatEffect.speed = speed
        case let .callVoice(preset):
            IlvVoicePreset.call = preset
            // A call in progress picks the new voice up from this notification.
            NotificationCenter.default.post(name: Notification.Name("ilvtg.settingsChanged"), object: nil)
        case let .videoBackground(background):
            IlvVideoEffects.background = background
        case let .videoFilter(filter):
            IlvVideoEffects.filter = filter
        case let .appFont(font):
            IlvAppFont.current = font
            if font.rawValue != IlvFont.currentId {
                showToastImpl?(strings.appFontRestart)
            }
        }
        refresh()
    }, perform: { action in
        switch action {
        case .resetChats:
            IlvGhost.resetPeerOverrides()
            refresh()
        case .clearDeletedMarks:
            IlvDeletedMessages.clearMarks()
            refresh()
        case .exportChat:
            let selection = context.sharedContext.makePeerSelectionController(PeerSelectionControllerParams(context: context, filter: [.doNotSearchMessages], hasContactSelector: false, title: strings.exportTitle))
            selection.peerSelected = { [weak selection] peer, _ in
                selection?.dismiss()
                exportImpl?(peer.id)
            }
            pushControllerImpl?(selection)
        case .disableLocation:
            IlvLocationEmulation.disable()
            refresh()
        case .setDuress:
            ilvPresentDuressPrompt(context: context, completion: { saved in
                refresh()
                if saved {
                    showToastImpl?(strings.duressSaved)
                }
            })
        case .clearDuress:
            IlvDuress.clear()
            refresh()
        case .clearEditHistory:
            IlvEditHistory.clear()
            refresh()
        case .applyBatterySaving:
            let _ = (updateMediaDownloadSettingsInteractively(accountManager: accountManager, { settings in
                return ilvBatterySavingSettings(settings)
            })
            |> deliverOnMainQueue).start(completed: {
                showToastImpl?(strings.batteryApplied)
            })
        case .openEnergySettings:
            pushControllerImpl?(energySavingSettingsScreen(context: context))
        case .openJournal:
            pushControllerImpl?(ilvDeletedJournalController(context: context))
        case .openHiddenChats:
            ilvOpenHiddenChats(context: context, push: { controller in
                pushControllerImpl?(controller)
            })
        case .openTracking:
            pushControllerImpl?(ilvTrackingController(context: context))
        case .openTemplates:
            pushControllerImpl?(ilvTemplatesController(context: context))
        case .openCallRecordings:
            pushControllerImpl?(ilvCallRecordingsController(context: context))
        case .barkAddress:
            ilvPresentBarkAddressPrompt(context: context, completion: {
                ilvApplyBark(context: context, completion: refresh)
            })
        case .barkTest:
            let _ = (IlvBark.sendTest(address: IlvBark.address)
            |> deliverOnMainQueue).start(next: { failure in
                if let failure = failure {
                    let alert = UIAlertController(title: strings.t("Bark не ответил", "Bark did not answer"), message: failure, preferredStyle: .alert)
                    alert.addAction(UIAlertAction(title: "OK", style: .default, handler: nil))
                    context.sharedContext.applicationBindings.presentNativeController(alert)
                } else {
                    showToastImpl?(strings.t("Отправлено: уведомление должно прийти через пару секунд", "Sent: the notification should arrive in a few seconds"))
                }
            })
        case .openTextSize:
            pushControllerImpl?(themeSettingsController(context: context, focusOnItemTag: .fontSize))
        case .renameTabs:
            ilvPresentTabRename(context: context)
        case .openAppIcons:
            pushControllerImpl?(themeSettingsController(context: context, focusOnItemTag: .icon))
        case .addFilterWord:
            ilvPresentFilterWordPrompt(context: context, completion: {
                refresh()
            })
        case .addGhostFolder:
            let _ = (context.engine.peers.currentChatListFilters()
            |> take(1)
            |> deliverOnMainQueue).start(next: { filters in
                let excepted = IlvGhostFolders.folderIds()
                let sheet = UIAlertController(title: strings.addGhostFolder, message: nil, preferredStyle: .actionSheet)
                for filter in filters {
                    guard case let .filter(id, title, _, _) = filter, !excepted.contains(id) else {
                        continue
                    }
                    sheet.addAction(UIAlertAction(title: title.text, style: .default, handler: { _ in
                        IlvGhostFolders.setExcepted(id, true, account: context.account)
                        refresh()
                    }))
                }
                sheet.addAction(UIAlertAction(title: strings.cancel, style: .cancel, handler: nil))
                context.sharedContext.applicationBindings.presentNativeController(sheet)
            })
        case .resetPalette:
            IlvPalette.reset()
            refresh()
        case .checkUpdatesNow:
            ilvCheckForUpdates(context: context, manual: true)
        case .readAllLocally:
            let _ = (ilvReadAllLocally(account: context.account)
            |> deliverOnMainQueue).start(next: { count in
                showToastImpl?(strings.readAllLocallyDone(count))
            })
        case .lockChat:
            let selection = context.sharedContext.makePeerSelectionController(PeerSelectionControllerParams(context: context, filter: [.doNotSearchMessages], hasContactSelector: false, title: strings.lockChat))
            selection.peerSelected = { [weak selection] peer, _ in
                selection?.dismiss()
                IlvChatLock.setLocked(peer.id, true)
                refresh()
            }
            pushControllerImpl?(selection)
        }
    }, openPage: { page in
        pushControllerImpl?(ilvSettingsController(context: context, page: page))
    }, openURL: { url in
        context.sharedContext.applicationBindings.openUrl(url)
    }, unlockChat: { peerId in
        IlvChatLock.setLocked(EnginePeer.Id(peerId), false)
        refresh()
    }, remove: { value in
        switch value {
        case let .filterWord(word):
            IlvFilter.removeWord(word)
        case let .filterUser(userId):
            IlvFilter.setHidden(userId: EnginePeer.Id(userId), false)
        case let .ghostFolder(id):
            IlvGhostFolders.setExcepted(id, false, account: context.account)
        }
        refresh()
    }, context: context, slide: { slider, value in
        let rounded = (value * 20.0).rounded() / 20.0
        switch slider {
        case .bubbleAlpha:
            IlvAppearance.bubbleAlpha = rounded
        case .deletedAlpha:
            IlvAppearance.deletedMessageAlpha = rounded
        }
        refresh()
    }, pickAccent: { id in
        IlvAppearance.accentId = id
        refresh()
        // Makes Telegram rebuild its theme with the new accent.
        let _ = updatePresentationThemeSettingsInteractively(accountManager: accountManager, { $0 }).start()
    })

    arguments.paint = { paint in
        switch paint {
        case let .preset(id):
            if let preset = IlvPalette.presets.first(where: { $0.id == id }) {
                IlvPalette.apply(preset)
            }
            refresh()
        case let .element(element):
            ilvPresentPaletteMenu(context: context, element: element, completion: {
                refresh()
            })
        }
    }

    let lockedChats: Signal<[(Int64, String)], NoError> = statePromise.get()
    |> map { state -> [Int64] in
        return state.lockedChatIds
    }
    |> distinctUntilChanged
    |> mapToSignal { ids -> Signal<[(Int64, String)], NoError> in
        if ids.isEmpty {
            return .single([])
        }
        return context.engine.data.get(EngineDataMap(ids.map { TelegramEngine.EngineData.Item.Peer.Peer(id: EnginePeer.Id($0)) }))
        |> map { peers -> [(Int64, String)] in
            return ids.map { id -> (Int64, String) in
                var title = "ID \(id)"
                if let maybePeer = peers[EnginePeer.Id(id)], let peer = maybePeer {
                    title = peer.compactDisplayTitle
                }
                return (id, title)
            }
        }
    }

    let hiddenUsers: Signal<[(Int64, String)], NoError> = statePromise.get()
    |> map { state -> [Int64] in
        return state.filterUserIds
    }
    |> distinctUntilChanged
    |> mapToSignal { ids -> Signal<[(Int64, String)], NoError> in
        if ids.isEmpty {
            return .single([])
        }
        return context.engine.data.get(EngineDataMap(ids.map { TelegramEngine.EngineData.Item.Peer.Peer(id: EnginePeer.Id($0)) }))
        |> map { peers -> [(Int64, String)] in
            return ids.map { id -> (Int64, String) in
                var title = "ID \(id)"
                if let maybePeer = peers[EnginePeer.Id(id)], let peer = maybePeer {
                    title = peer.compactDisplayTitle
                }
                return (id, title)
            }
        }
    }

    let folders: Signal<[(Int32, String)], NoError> = context.engine.peers.updatedChatListFilters()
    |> map { filters -> [(Int32, String)] in
        return filters.compactMap { filter -> (Int32, String)? in
            if case let .filter(id, title, _, _) = filter {
                return (id, title.text)
            }
            return nil
        }
    }

    let signal = combineLatest(context.sharedContext.presentationData, statePromise.get(), showCallsTab, lockedChats, hiddenUsers, folders)
    |> deliverOnMainQueue
    |> map { presentationData, state, showCallsTab, lockedChats, hiddenUsers, folders -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(strings.title(page)), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: ilvPrivacyEntries(state: state, showCallsTab: showCallsTab, lockedChats: lockedChats, hiddenUsers: hiddenUsers, folders: folders, page: page), style: .blocks, animateChanges: false)
        return (controllerState, (listState, arguments))
    }

    let controller = ItemListController(context: context, state: signal)
    controller.didAppear = { _ in
        IlvGhostScope.current = context.account.ilvGhostScope
        // Per-chat ghost switches, deleted marks and location emulation change outside this screen.
        refresh()
    }
    pushControllerImpl = { [weak controller] c in
        guard let controller = controller else {
            return
        }
        if let navigationController = controller.navigationController as? NavigationController {
            navigationController.pushViewController(c)
        } else if let navigationController = context.sharedContext.mainWindow?.viewController as? NavigationController {
            navigationController.pushViewController(c)
        }
    }
    exportImpl = { [weak controller] peerId in
        ilvStartChatExport(context: context, peerId: peerId, controller: controller)
    }
    showToastImpl = { [weak controller] text in
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        controller?.present(UndoOverlayController(presentationData: presentationData, content: .info(title: nil, text: text, timeout: nil, customUndoText: nil), elevatedLayout: false, action: { _ in
            return false
        }), in: .current)
    }
    return controller
}

/// Settings → "ilvtg", and Settings → Privacy and Security → "ilvtg Privacy".
public func ilvPrivacyController(context: AccountContext) -> ViewController {
    return ilvSettingsController(context: context, page: .root)
}

/// New Year mode switches the app icon to the New Year one and back to the icon set before it.
private func ilvApplyNewYearIcon(context: AccountContext, enabled: Bool) {
    let bindings = context.sharedContext.applicationBindings
    let current = bindings.getAlternateIconName()
    if enabled {
        if current != IlvNewYear.iconName {
            IlvNewYear.previousIcon = current ?? ""
            bindings.requestSetAlternateIconName(IlvNewYear.iconName, { _ in })
        }
    } else if let previous = IlvNewYear.previousIcon {
        IlvNewYear.previousIcon = nil
        if current == IlvNewYear.iconName {
            bindings.requestSetAlternateIconName(previous.isEmpty ? nil : previous, { _ in })
        }
    }
}
