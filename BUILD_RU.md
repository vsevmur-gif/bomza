# Сборка miOS Recovery 1.5.19 на Mac

**Если приложения не открываются, сборка на Mac для восстановления не нужна.**
Сначала прочитайте [инструкцию по восстановлению](docs/ROLLBACK_RU.md).
Оставьте внедрение твиков выключенным. Не устанавливайте диагностическую
сборку с семью фильтрами на устройство с такой неисправностью.

В стандартном пакете Recovery отключены все восемь фильтров. В отдельной
[диагностической сборке 1.5.19-4](docs/ACTIVE_DAEMONS_RU.md) активны семь
фильтров, а перехваты запросов отключены. Обе сборки не изолируют аккаунты.
Приведённые ниже требования Xcode относятся только к нативному коду.
Для пакета Rollback 1.5.19-3 используются только сценарии оболочки.

Для iPhone XR и новее сборку `.deb` необходимо выполнять на macOS с Xcode:
Linux-линкер создаёт старый arm64e ABI, несовместимый с системными процессами
iOS 15. Скрипт `scripts/check-package.py` отклоняет такой архив.

Эта инструкция относится только к standalone-проекту из этого архива. Это продолжение первой версии miOS с отдельным приложением управления, а не сборка загруженного Instagram-твика miOS-v2.4.1. Код отключения DeviceCheck/App Attest, обхода аттестации и извлечения токенов сюда не переносился.

Минимальная версия задана как iOS 15.3. Схема — rootless для Dopamine. Это нижняя граница deployment target, а не обещание работы на всех последующих iOS: устройство, версия iOS, jailbreak и загрузчик tweak должны быть совместимы между собой. В пакет включены семь отдельных daemon-dylib с точными фильтрами, но в резервной версии 1.5.19 они остаются отключёнными после установки. Не включай их и не делай userspace reboot ради проверки рабочих аккаунтов, пока не установлен виновный модуль. Проверка готовности модулей обязательна; неизвестные приватные ABI требуют адаптации. См. docs/IPS_RECOVERY_RU.md и docs/BOOT_LOGS_RU.md.

## 1. Подготовить Xcode

Установи полный Xcode через App Store или Apple Developer и открой его один раз. Одного пакета Command Line Tools недостаточно.

Если Xcode установлен в стандартную папку:

```sh
sudo xcode-select --switch /Applications/Xcode.app/Contents/Developer
sudo xcodebuild -runFirstLaunch
xcrun --sdk iphoneos --show-sdk-path
```

Последняя команда должна вывести существующий путь к iPhoneOS SDK. Если Xcode имеет другое имя, укажи его фактический путь. Theos и проект далее собираются от обычного пользователя, без sudo.

## 2. Установить Theos

Нужен один из менеджеров пакетов, указанных в официальной инструкции Theos; на Mac обычно используется Homebrew: https://brew.sh/.

Официальный установщик Theos:

```sh
curl -fsSL https://raw.githubusercontent.com/theos/theos/master/bin/install-theos -o /tmp/install-theos
bash /tmp/install-theos
```

В установщике выбери каталог `~/theos`. Затем в том же терминале:

```sh
export THEOS="$HOME/theos"
test -f "$THEOS/makefiles/common.mk"
```

Если выбрал другой каталог, используй его в THEOS. Для постоянной настройки добавь эту строку export в ~/.zshrc самостоятельно. Не устанавливай второй экземпляр поверх уже настроенного Theos; существующий можно использовать с его текущим путём.

## 3. Установить SDK libSandy в Theos

Проект линкуется с libSandy. Нужна библиотека именно для rootless в SDK Theos, а позднее — соответствующий пакет на устройстве.

Для первой установки используй SDK 16.5 из https://github.com/theos/sdks и XPC-заголовки из https://github.com/theos/templates-legacy (templates/ios/xpc_service/headers). Они нужны для частных API зависимости; публичный SDK Xcode 18.2 помечает xpc_connection_create_mach_service как недоступную на iOS. SDK 16.5 должен находиться в $THEOS/sdks/iPhoneOS16.5.sdk, а XPC-заголовки — в headers/xpc внутри libSandy. Прежняя команда install_to_theos.sh без подготовки SDK недостаточна.

Если ты уже выполнил подготовку SDK и заголовков по предыдущим командам, пересобери библиотеку с новым минимумом:

```sh
cd "$HOME/Developer/libSandy"
make clean ONLY_LIBRARY=1 THEOS_PACKAGE_SCHEME=rootless TARGET=iphone:clang:16.5:15.3 SDKVERSION=16.5 ARCHS="arm64 arm64e"
make FINALPACKAGE=1 ONLY_LIBRARY=1 THEOS_PACKAGE_SCHEME=rootless TARGET=iphone:clang:16.5:15.3 SDKVERSION=16.5 ARCHS="arm64 arm64e"
```

Только после успешной сборки:

```sh
mkdir -p "$THEOS/lib/iphone/rootless" "$THEOS/include"
cp .theos/obj/libsandy.dylib "$THEOS/lib/iphone/rootless/"
cp libSandy.h "$THEOS/include/"
```

Это библиотека для линковки на Mac; установленный пакет libSandy на телефоне остаётся отдельной зависимостью.

Для версии 1.5.2 на iPhone также нужна rootless libundirect >= 1.1.5. В официальном репозитории https://opa334.github.io/ проверено наличие пакета 1.1.6 для `iphoneos-arm64`. Добавь репозиторий в Sileo/Zebra, чтобы пакетный менеджер мог установить зависимость. В Theos нужны актуальные rootless.h/libroot; отдельный SDK libundirect не требуется.

После подготовки SDK 16.5 и local XPC headers можно выполнить из папки miOS одну команду для пересборки зависимости и проекта с общим минимумом 15.3:

```sh
export THEOS="$HOME/theos"
bash scripts/rebuild-ios1531.sh
```

Скрипт использует $HOME/Developer/libSandy. Другой путь можно передать переменной MIOS_LIBSANDY_SOURCE. При ошибке сборки библиотека не копируется и сборка miOS не продолжается.

## 4. Распаковать и собрать проект

Сохрани архив в Downloads. Используй новую папку, чтобы не смешать его с Instagram-версией:

```sh
mkdir -p "$HOME/Developer/mios-standalone-1.5.19"
unzip "$HOME/Downloads/miOS-1.5.19-ips-recovery-source.zip" -d "$HOME/Developer/mios-standalone-1.5.19"
cd "$HOME/Developer/mios-standalone-1.5.19/miOS"
export THEOS="$HOME/theos"
bash scripts/build-rootless.sh
```

Скрипт:

1. Проверяет наличие macOS, полного Xcode/iPhoneOS SDK, Theos и rootless libSandy.
2. Запускает C-проверки, тесты хранилища, модели профиля устройства, файлов App Groups и Keychain-адаптера с тестовым backend на macOS Foundation/Security. Реальный Keychain пользователя в этих тестах не используется.
3. Выполняет clean, затем package с FINALPACKAGE=1 и rootless.
4. Выводит пути к файлам `.deb` в папке `packages/`.

Он ничего не устанавливает на телефон и не отправляет в GitHub.

Эквивалентные команды самой сборки после проверки окружения:

```sh
make clean THEOS_PACKAGE_SCHEME=rootless
make package FINALPACKAGE=1 THEOS_PACKAGE_SCHEME=rootless
```

В Makefile приложение MiOS собирается как arm64, tweak — arm64/arm64e. Имя архитектуры Debian-пакета — iphoneos-arm64. Theos применяет rootless-префикс к путям установки.

## 5. Проверка готового файла

Сценарий `scripts/build-rootless.sh` проверяет состав архива до копирования в
`packages/`. Результат аудита записывается в `packages/package-audit.json`.
У стандартной сборки должно быть `mode=recovery` и `active_service_filters=0`.
Установка и перезапуск служб для проверки файла не требуются.

<details>
<summary>Архивные инструкции для прежних функциональных сборок. К Recovery, Rollback и диагностической версии не применяются.</summary>

## 5. Результат и проверка на устройстве

Результат — `.deb` с приложением MiOS, MiOSTweak и профилем libSandy. На устройстве должны быть совместимый Dopamine, включённое внедрение твиков и зависимость `com.opa334.libsandy`. Устанавливай rootless-пакет через используемый на устройстве менеджер пакетов.

После изменения настроек в miOS полностью закрывай выбранное приложение и открывай заново. Изменения не применяются к уже открытым файловым дескрипторам. Поддерживаются отдельные пространства для записей паролей Keychain и файлов App Groups. Это не полная изоляция аккаунтов: ключи/сертификаты Keychain, NSUserDefaults/CFPreferences, WebKit, прямые POSIX-операции и Foundation-only расширения не охвачены. Удаление контейнера в UI удаляет его локальные файлы; записи Keychain и файлы групп/расширений сохраняются.

## Настроить модель и iOS для Instagram

1. Открой miOS → Apps → Instagram и включи Enable miOS.
2. Открой Device & iOS и включи Use selected device & iOS.
3. Укажи Device identifier (например iPhone15,2), iOS version и при необходимости соответствующий iOS build. Пустое поле оставляет реальное значение. Формат проверяется, но база совместимости моделей и релизов сюда не включена.
4. Включи Meta User-Agent для обработки строк в Foundation-запросах.
5. Save, затем полностью закрой и открой Instagram. Контейнеризация для профиля устройства не требуется.

Native Instagram UA (experimental) — дополнительный перехват METAGenerateInstagramStyleUserAgentInfoString с десятью аргументами из твоего исходника. Он выключен по умолчанию. Сигнатура приватная и здесь не подтверждена на бинаре Instagram. Включай его отдельно при проверке своей версии приложения; несовместимость может привести к падению Instagram. Если символ отсутствует, хук пропускается. Для Threads/Facebook работает только отдельный маршрут Meta User-Agent через Foundation, не этот приватный C-вызов.

</details>

## Ошибки сборки

| Сообщение | Что проверить |
|---|---|
| `makefiles/common.mk: No such file` | THEOS должен указывать на установленный Theos, а не на папку проекта |
| `SDK "iphoneos" cannot be located` | Полный Xcode, xcode-select и установка компонентов Xcode |
| `library not found for -lsandy` | Результат install_to_theos.sh и файл lib/iphone/rootless/libsandy.dylib |
| `Missing filter property list` | Запуск make из папки miOS с Makefile и корневым MiOSTweak.plist |
| `unsupported architecture arm64e` | Сборка через полный Xcode на Mac; не заменять toolchain старым несовместимым |
| Ошибка теста хранилища | Сохранить полный вывод. Не считать такую сборку проверенной и не отключать тест ради установки |
| `.deb` собран, но приложение не запускается | Нужен crash log с устройства: успешная компиляция не подтверждает совместимость исполнения |

## Исторические результаты проверок предыдущего архива

В Linux-среде прошли C-тесты выбора приложений, границ путей и буферов системных параметров, проверка метаданных/фильтра/plist, обработка обоих .x препроцессором Logos и синтаксический разбор Objective-C. C-тесты также проверены с AddressSanitizer и UndefinedBehaviorSanitizer. Проверен отказ build-скрипта с понятным сообщением, если нет macOS/Xcode.

Тесты Foundation добавлены, но здесь не выполнялись: требуется macOS. Нативная компиляция iOS и запуск на устройстве не выполнялись. Это исходники для сборки и проверки, а не готовый проверенный релиз.

## Официальные источники

- Theos на macOS: https://theos.dev/docs/installation-macos
- Rootless и архитектуры: https://theos.dev/docs/rootless
- libSandy: https://github.com/opa334/libSandy
- Скрипт установки libSandy: https://github.com/opa334/libSandy/blob/main/install_to_theos.sh


## Архивный пример обновления до 1.2.0. Для 1.5.19 не применять

Скачай miOS-standalone-1.2.0.zip в Downloads. При уже настроенных Theos/libSandy:

```sh
bash <<'MIOS_BUILD'
set -euo pipefail
export THEOS="$HOME/theos"
mios_archive="$HOME/Downloads/miOS-standalone-1.2.0.zip"
mios_parent="$HOME/Developer/mios-standalone-1.1.0"
mios_project="$mios_parent/miOS"
test -f "$mios_archive"
test -d "$mios_project"
ditto "$mios_project" "$mios_parent/miOS-backup-$(date +%Y%m%d-%H%M%S)"
unzip -o "$mios_archive" -d "$mios_parent"
cd "$mios_project"
bash scripts/build-rootless.sh
open packages
MIOS_BUILD
```

Пакет версии 1.2.0 установи через Sileo поверх предыдущего. Если miOS сейчас открыто, закрой его до обновления. Установка deb запускает подготовку прав MiOS/apps. Минимум iOS остаётся 15.3.

В makefile старый исходник MiOSMapTiles.m исключён из списка компиляции: он может остаться после распаковки поверх 1.1.2, но новый экран карты его не использует. В новом архиве этот устаревший файл отсутствует.

Скрипт на Mac дополнительно запускает реальные Foundation-тесты хранения профилей/миграции и парсинга результатов поиска. В среде подготовки Linux они не выполнялись.
