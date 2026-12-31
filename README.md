<!-- SPDX-FileCopyrightText: 2026 Vitalik Makhnev -->
<!-- SPDX-License-Identifier: MIT AND LicenseRef-Commons-Clause-1.0 -->

# Language Switcher Plus

Language Switcher Plus lets you switch input languages with a quick Fn/Globe or Command tap and fix text typed in the wrong layout or case with customizable global shortcuts.

Having trouble with selected-text actions in professional code editors such as JetBrains IDEs or Visual Studio Code? [Compare Plus and Dev](#plus-or-dev).

[Download the latest release](https://github.com/makhnevvitalik/LanguageSwitcherPlus/releases/latest)

## Contents

- [English](#english)
  - [Features](#features)
  - [Plus or Dev?](#plus-or-dev)
  - [Install and start](#install-and-start)
  - [Permissions](#permissions)
  - [Text actions](#text-actions)
  - [License](#license)
- [Русский](#русский)
  - [Возможности](#возможности)
  - [Plus или Dev?](#plus-или-dev)
  - [Установка и запуск](#установка-и-запуск)
  - [Разрешения](#разрешения)
  - [Действия с текстом](#действия-с-текстом)
  - [Лицензия](#лицензия)

## English

### Features

- Switch between selected macOS input sources with Fn/Globe, Command, or both.
- Choose which input sources participate in switching and text conversion.
- Fix the keyboard layout or change the case of selected text from the menu bar.
- Choose which keystrokes Language Switcher handles in each app.
- Change text to Uppercase, Lowercase, Capitalize Words, or Invert Case.
- Assign global shortcuts using modifiers, F1–F20, letters, and digits with Once, Twice, and Hold + twice press patterns.
- Apply shortcut actions to recently typed text, the last word, or selected text.

### Plus or Dev?

Plus is recommended for most users: macOS limits the app’s access to the system and personal data. If selected-text actions do not work in professional code editors such as JetBrains IDEs or Visual Studio Code, try [Language Switcher Dev](https://github.com/makhnevvitalik/LanguageSwitcherDev). It has broader access to other apps and therefore runs without App Sandbox. Both editions otherwise offer the same features.

### Install and start

Language Switcher Plus requires macOS 14 or later.

1. Download the `.dmg` file from the [latest release](https://github.com/makhnevvitalik/LanguageSwitcherPlus/releases/latest).
2. Open the downloaded file and drag **Language Switcher Plus.app** to **Applications**.
3. Open the app from **Applications** or Spotlight to show its settings window. The menu bar icon opens the quick panel when visible.
4. Under **Keyboard switching**, choose active inputs and enable Fn/Globe, Command, or both.
5. Grant the permissions requested by the app.

#### First-launch notes

- Use the gear menu to change the interface language, enable **Open at Login**, or toggle **Show in Menu Bar**.
- Closing the settings window leaves the app running. With **Open at Login** enabled, it starts in the background. If the menu bar icon is hidden or there is no room for it, open the app from **Applications** or Spotlight to return to settings.
- Plus checks GitHub in the background at launch and every 24 hours while running. A blue dot on the menu bar icon signals an update. The orange Input Monitoring warning takes priority. Choose **Update available** in the panel or settings window to open **About**. You can also choose **Settings → About… → Check for Updates**.
- **Download Update…** downloads and verifies the DMG. Choose where to save it. Plus selects the saved image in Finder and quits. Open the image, drag the new copy into **Applications**, choose **Replace** if asked, then reopen Plus. You can also download the DMG from the release page linked in **About**.
- If you are upgrading from 1.1.0 or 1.2.0, download the DMG from the release page in your browser for this update.
- macOS may block the first launch because the app is distributed independently rather than through the App Store. If this happens, try opening the app once, then go to **System Settings → Privacy & Security**, find the security message for Language Switcher Plus, and select **Open Anyway**.
- When using Fn/Globe, set its macOS action to **Do Nothing** under Keyboard settings so the system action does not conflict with Language Switcher Plus.

### Permissions

| Permission | Used for |
| --- | --- |
| **Input Monitoring** | Language switching and global shortcuts |
| **Accessibility** | Intercepting assigned letter and digit shortcuts, reading and replacing text |

If Input Monitoring is paused, a dot appears on the menu bar icon and a warning appears in the settings. Use **Resume…** to review your next step. If macOS asks, choose **Quit & Reopen**, then start the action again.

### Text actions

Quick example: assign a shortcut to **Convert Layout**, type text using the wrong keyboard layout, and press the shortcut. Language Switcher Plus will correct the text you just typed.

#### Selection in the menu bar panel

Select text in an app, open the menu bar panel and use **Selection**. With two supported layouts, **Fix layout** converts the selection directly. With three or more, **Convert Layout** lets you choose **Automatically** or a target layout for this action only. Shortcuts always use automatic conversion.

Hover over a layout in **Active inputs** to check whether it supports conversion. Layouts without conversion support still work for switching. **Change case** works even if fewer than two supported layouts are selected. Plus reads the selection with ⌘C, so editors that copy an entire line without a selection may change that line.

#### App exceptions

Open the gear menu, choose **Exceptions… → Add…** and select an app. Changes take effect immediately. You can turn off Fn/Globe, a single Command press or text shortcuts independently. These switches only limit features enabled globally. Disabling a single Command press keeps shortcuts such as ⌘K available.

Turn off **Handle key presses** to pass keys through to the app. Turning it back on restores your choices. Panel commands stay available. **Remove from exceptions** restores global settings for that app.

#### Configure shortcuts

Text action shortcuts run **Convert Layout**, **Uppercase**, **Lowercase**, **Capitalize Words**, or **Invert Case** without opening the menu.

Open **Text actions → Shortcuts → Configure…** to assign shortcuts. Use Shift, Control, Option, Command, or F1–F20. Letters and digits require Control, Option, or Command, with optional Shift. Their labels follow the physical positions on a US keyboard. No text-action shortcuts are assigned by default.

With Accessibility enabled, Language Switcher intercepts the letter or digit in an assigned combination from the first press, including for double presses. This keeps the active app from running its own command on the same keys and lets Language Switcher act on recently typed text. The editor blocks shortcuts reported as enabled by macOS. It warns about other standard macOS shortcuts, common app commands, and Option combinations that type a character or start composing one in a keyboard layout enabled in macOS. The warning shows the current layout if affected, or another enabled layout. To proceed, choose **Assign Anyway**. To use different keys, record another combination.

#### Press patterns

- **Once** — press and release the shortcut once. Example: press and release `⇧⌥`.
- **Twice** — press and release the entire shortcut twice. Example: press `⇧⌥`, release it, then press and release `⇧⌥` again.
- **Hold + twice** — hold one or more modifiers and tap another modifier, a function key, a letter, or a digit twice. For example, hold `⇧` and tap `⌥` twice, or hold `⌃` and tap `K` twice.

Which key you hold matters: holding `⇧` and tapping `⌥` is different from holding `⌥` and tapping `⇧`.

Once and Twice may use the same keys for different actions. In that case, the Once action waits for the configured double-press interval. If no Twice action uses those keys, Once runs immediately after release.

#### Apply shortcut to

**Apply shortcut to** determines which text a shortcut acts on.

- **Typed text** — all tracked typed text.
- **Last word** — only the most recently typed word.
- **Selection** — selected text.

In **Typed text** and **Last word**, use the mouse or standard keyboard shortcuts to select text for the action. With no selection, the shortcut acts on all tracked typed text or the last tracked word, depending on the mode. If the active app creates a selection itself, such as for autocomplete, the shortcut may still act on typed text. Menu actions always target the selection.

### Publishing updates

For each new stable release, increase both `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION`. When repackaging the same tag, keep its build number. The release workflow signs the DMG manifest with the same certificate as the app.

### License

Language Switcher Plus is source-available under the [MIT License with the Commons Clause License Condition v1.0](LICENSE). You may use, modify, and redistribute original or modified builds at no charge. Selling the software—including paid distribution through an app store—or a product or service whose value derives substantially from it is prohibited.

Bundled FrequencyWords data is licensed separately under CC BY-SA 4.0. See [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) for attribution and third-party license details.

## Русский

Language Switcher Plus позволяет быстро переключать языки ввода нажатием Fn/Globe или Command и исправлять текст, набранный в неверной раскладке или регистре, с помощью настраиваемых глобальных сочетаний клавиш.

Возникли проблемы с действиями над выделенным текстом в профессиональных редакторах кода, например в IDE от JetBrains или Visual Studio Code? [Сравните Plus и Dev](#plus-или-dev).

[Скачать последнюю версию](https://github.com/makhnevvitalik/LanguageSwitcherPlus/releases/latest)

### Возможности

- Переключение между выбранными источниками ввода macOS с помощью Fn/Globe, Command или обеих клавиш.
- Выбор источников ввода, участвующих в переключении и преобразовании текста.
- Исправление раскладки и изменение регистра выделенного текста из панели.
- Выбор клавиш и сочетаний, которые Language Switcher обрабатывает в каждом приложении.
- Преобразование текста в верхний и нижний регистр, написание слов с прописной буквы или инвертирование регистра.
- Настраиваемые глобальные сочетания из модификаторов, F1–F20, букв и цифр с вариантами «Один раз», «Дважды» и «Удержание + двойное нажатие».
- Применение действий к недавно набранному тексту, последнему слову или выделенному тексту.

### Plus или Dev?

Для большинства пользователей подходит Plus: macOS ограничивает доступ приложения к системе и личным данным. Если действия с выделенным текстом не работают в профессиональных редакторах кода, например в IDE от JetBrains или Visual Studio Code, попробуйте [Language Switcher Dev](https://github.com/makhnevvitalik/LanguageSwitcherDev). Она получает более широкий доступ к другим приложениям и поэтому работает без App Sandbox. В остальном возможности обеих редакций одинаковы.

### Установка и запуск

Language Switcher Plus требует macOS 14 или новее.

1. Скачайте файл `.dmg` из [последнего релиза](https://github.com/makhnevvitalik/LanguageSwitcherPlus/releases/latest).
2. Откройте скачанный файл и перетащите **Language Switcher Plus.app** в папку **Applications**.
3. Откройте приложение из папки **«Программы»** или через Spotlight, чтобы показать окно настроек. Значок в строке меню открывает быструю панель, когда он виден.
4. В разделе **Переключение раскладки** выберите используемые источники и включите Fn/Globe, Command или обе клавиши.
5. Предоставьте запрошенные приложением разрешения.

#### Первый запуск

- В меню шестерёнки можно выбрать **Язык**, включить **Запускать при входе** и управлять настройкой **Показывать в строке меню**.
- После закрытия окна настроек приложение продолжает работать. Если включено открытие при входе, приложение запускается в фоне. Если значок скрыт или для него нет места, откройте приложение из папки **«Программы»** или через Spotlight, чтобы вернуться к настройкам.
- Plus проверяет GitHub в фоне при запуске и каждые 24 часа, пока приложение запущено. Синяя точка на значке в строке меню сообщает о новой версии. Оранжевое предупреждение Input Monitoring имеет приоритет. Нажмите **Доступно обновление** в панели или окне настроек, чтобы открыть окно **«О приложении»**. Для ручной проверки выберите **Настройки → О приложении… → Проверить обновления**.
- Кнопка **«Скачать обновление…»** скачивает и проверяет DMG. Выберите, куда его сохранить. Plus выделит сохранённый образ в Finder и завершит работу. Откройте образ, перетащите новую копию в «Программы», выберите «Заменить», если macOS спросит, и снова откройте Plus. DMG также можно скачать со страницы релиза по ссылке в окне «О приложении».
- При переходе с 1.1.0 или 1.2.0 скачайте DMG для этого обновления со страницы релиза в браузере.
- При первом запуске macOS может заблокировать приложение, поскольку оно распространяется самостоятельно, а не через App Store. В таком случае попробуйте один раз открыть приложение, затем перейдите в **Системные настройки → Конфиденциальность и безопасность**, найдите сообщение о Language Switcher Plus и выберите **Всё равно открыть**.
- При использовании Fn/Globe установите для неё действие **Ничего не делать** в настройках клавиатуры macOS, чтобы системное действие не конфликтовало с Language Switcher Plus.

### Разрешения

| Разрешение | Для чего используется |
| --- | --- |
| **Мониторинг ввода** | Переключение языка и глобальные сочетания |
| **Универсальный доступ** | Перехват назначенных сочетаний с буквами и цифрами, чтение и замена текста |

Если мониторинг ввода приостановлен, на значке в строке меню появляется точка, а в настройках — предупреждение. Нажмите **Возобновить…**, чтобы узнать, что делать дальше. Если macOS предложит действие **Завершить и открыть снова**, выберите его, а затем повторите нужное действие.

### Действия с текстом

Простой пример: назначьте сочетание для действия **Сменить раскладку**, наберите текст в неправильной раскладке и нажмите сочетание. Language Switcher Plus исправит только что набранный текст.

#### Выделение в панели

Выделите текст в приложении и откройте панель через значок в строке меню. Если выбраны две поддерживаемые раскладки, нажмите **Исправить раскладку** в строке **Выделение**. Если раскладок три или больше, откройте **Сменить раскладку** и выберите **Автоматически** или нужную раскладку. Выбор действует один раз. При использовании сочетаний направление определяется автоматически.

Наведите указатель на раскладку в строке **Активные источники ввода**. Если преобразование для неё недоступно, появится подсказка. Переключаться на эту раскладку по-прежнему можно. **Изменить регистр** доступно и при одной поддерживаемой раскладке. Plus получает выделение через ⌘C. Если редактор без выделения копирует всю строку, действие может изменить её целиком.

#### Исключения для приложений

В меню шестерёнки выберите **Исключения… → Добавить…** и укажите приложение. Изменения действуют сразу. Для каждого приложения можно отдельно отключить Fn/Globe, одиночное нажатие Command и сочетания для работы с текстом. Исключения ограничивают функции, включённые в общих настройках. Если отключить одиночное нажатие Command, сочетания вроде ⌘K продолжат работать.

Выключите **Обрабатывать нажатия клавиш**, чтобы передать все клавиши самому приложению. При повторном включении восстановится прежний выбор. Команды панели остаются доступны. Кнопка **Удалить из исключений** возвращает общие настройки для приложения.

#### Настройка сочетаний

Сочетания позволяют запускать действия **Сменить раскладку**, **Верхний регистр**, **Нижний регистр**, **Каждое слово с прописной** и **Инвертировать регистр**, не открывая меню.

Откройте **Действия с текстом → Сочетания клавиш → Настроить…**, чтобы назначить сочетания. Поддерживаются Shift, Control, Option, Command и F1–F20. Для букв и цифр нужен Control, Option или Command. К ним можно добавить Shift. Подписи букв и цифр соответствуют физическим позициям на американской клавиатуре. По умолчанию сочетания для действий с текстом не назначены.

С разрешением «Универсальный доступ» Language Switcher перехватывает букву или цифру в назначенном сочетании с первого нажатия, в том числе для двойного жеста. Благодаря этому активное приложение не выполняет свою команду на этих клавишах, а Language Switcher может обработать недавно набранный текст. Редактор блокирует сочетания, которые macOS сообщает как включённые. Он предупреждает об остальных стандартных сочетаниях macOS, распространённых командах приложений и сочетаниях с Option, которые вводят символ или начинают ввод составного символа в одной из раскладок, включённых в macOS. Предупреждение показывает текущую раскладку, если сочетание влияет на ввод в ней, или другую включённую раскладку. Чтобы продолжить, нажмите **Назначить всё равно**. Чтобы выбрать другие клавиши, запишите новое сочетание.

#### Варианты нажатия

- **Один раз** — один раз нажмите и отпустите сочетание. Пример: нажмите и отпустите `⇧⌥`.
- **Дважды** — дважды полностью нажмите и отпустите сочетание. Пример: нажмите `⇧⌥`, отпустите, затем снова нажмите и отпустите `⇧⌥`.
- **Удержание + двойное нажатие** — удерживайте один или несколько модификаторов и дважды нажмите другой модификатор, функциональную клавишу, букву или цифру. Например, удерживайте `⇧` и дважды нажмите `⌥` или удерживайте `⌃` и дважды нажмите `K`.

Важно, какую клавишу вы удерживаете: удерживать `⇧` и нажимать `⌥` — не то же самое, что удерживать `⌥` и нажимать `⇧`.

Для разных действий можно назначить варианты **Один раз** и **Дважды** с одинаковыми клавишами. В этом случае действие «Один раз» ждёт окончания настроенного интервала двойного нажатия. Если для этих клавиш нет действия «Дважды», «Один раз» выполняется сразу после отпускания.

#### Обрабатывать по сочетанию

В строке **Обрабатывать по сочетанию** выберите текст, к которому применяется действие.

- **Набранное** — весь отслеживаемый набранный текст.
- **Последнее слово** — только последнее введённое слово.
- **Выделение** — выделенный текст.

В режимах **Набранное** и **Последнее слово** сочетание обрабатывает текст, выделенный мышью или стандартными сочетаниями клавиш. Без выделения оно обрабатывает весь отслеживаемый набранный текст или последнее отслеживаемое слово в зависимости от режима. Когда приложение само выделяет текст, например при автодополнении, сочетание может обработать набранный текст. Действия из меню всегда применяются к выделению.

### Публикация обновлений

Для каждого нового стабильного релиза увеличьте `MARKETING_VERSION` и `CURRENT_PROJECT_VERSION`. При повторной упаковке того же тега сохраните номер сборки. CI подписывает манифест DMG тем же сертификатом, что и приложение.

### Лицензия

Исходный код Language Switcher Plus доступен по [лицензии MIT с условием Commons Clause License Condition v1.0](LICENSE). Оригинальные и изменённые сборки можно использовать, изменять и распространять бесплатно. Продажа программы, включая платное распространение через магазины приложений, а также продуктов или услуг, ценность которых в значительной степени основана на ней, запрещена.

Встроенные данные FrequencyWords распространяются отдельно по лицензии CC BY-SA 4.0. Авторские сведения и условия сторонних лицензий приведены в [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
