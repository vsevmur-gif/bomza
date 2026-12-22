# miOS 1.5.19 — IPS recovery source

**If apps no longer open, do not install the seven-service preview.** Check
ordinary iOS after a full restart. Keep tweak injection disabled when
returning to Dopamine and remove the previous miOS package if possible.
[Rollback instructions in Russian](docs/ROLLBACK_RU.md) cover the script-only
1.5.19-3 fallback for the older 1.5.19-2 package.

## iOS 15.3.1 crash evidence

Three Apple processes crashed while libobjc registered the first class of
MiOSTweak, before its +load filter could check the application. This recovery
build compiles MiOSTweak from an inert C marker and ships all eight filters
parked inside the package. It does not inject app hooks or isolate profiles;
an app may open its normal data. The previous functional source remains in
MiOSTweak/Tweak.x for analysis but is not part of this recovery binary.

See [the IPS analysis](docs/IPS_RECOVERY_RU.md),
[the Doritos load-order comparison](docs/DORITOS_LOAD_ORDER_RU.md), and
[boot log instructions](docs/BOOT_LOGS_RU.md). A working release requires a
clean Xcode arm64e build and device validation; these files do not establish
that userspace reboot now succeeds.

The original DoritoX 4.1.5 package is now available. Its filters, three
LaunchDaemons and installation scripts are analysed in
[the package audit](docs/DORITOX_PACKAGE_AUDIT_RU.md), which supersedes older
statements below about missing installer files.
The [parity matrix](docs/DORITOX_PARITY_GAPS_RU.md) records the remaining
differences in services, lifecycle and storage without treating file presence
as proof of runtime behavior.
The [Recovery upgrade changes](docs/RECOVERY_UPGRADE_RU.md) add pre-unpack
parking of legacy filters, support the verified rootless loader link and
validate local test bundles. [MiOS Lab](docs/LAB_RU.md) tests its own data API;
it is separate from application injection.
The [service rehearsal](docs/STAGED_LAB_RU.md) checks seven modules only in
temporary files; Recovery does not activate their filters on the iPhone.
The [daemon startup changes](docs/DAEMON_STARTUP_RU.md) select a
pass-through path in builds that lack an application lease writer.

The separate [1.5.19-4 diagnostic preview](docs/ACTIVE_DAEMONS_RU.md)
targets securityd, cfprefsd, containermanagerd, lsd, accountsd, mediaserverd
and SpringBoard with seven active filters. Each matching library can load
and log its entry, then skips service hooks and request interception.
MiOSTweak remains parked. This preview provides no application isolation.
The loader and Objective-C runtime can still fail before the constructor.
No iPhone boot or application launch result has been verified.

## Historical implementation notes

These describe previous versions. The current diagnostic preview skips
the functional hooks discussed below.

## 1.5.15 safety change

`postinst` no longer restarts system services while the package manager is
running. Daemon injection also stops before installing XPC and service hooks
if the libSandy configuration grant fails. An enrolled app still fails closed
when required daemon reports are absent. These changes have passed the
portable tests; they are not proof that a userspace reboot on iOS 15.3 is safe.
Build with macOS Xcode and validate the generated package before installation.
The separately included `mios-reload-services` utility is no longer run by
the installer and must not be used as a substitute for device validation.

## 1.5.14 startup change

The SpringBoard module no longer wraps all XPC handlers. It waits five seconds
after the home screen starts before installing its launch and selection hooks.
The installer does not force a SpringBoard restart. This is a targeted boot
stability change, not a verified device fix: if the previous package caused a
SpringBoard loop, recover with tweak injection disabled and remove it first.
Native Default HTTPStorages and WebKit session cleanup remain unverified.
For A12 and newer devices, build the release on macOS with current Xcode.
The package audit rejects Linux-produced old-ABI arm64e slices; do not install
such a package into iOS 15 system processes.

Добавлена очистка исходного Default: файлы, cookies, локальные записи входа и разрешённые App Groups. Каталоги дополнительных контейнеров и их именованные записи сохраняются. Очистка показывает отдельные состояния «ожидается» и «выполнена при запуске». Убраны неявный переход в Default при потере сохранённого выбора и подстановка шаблона вместо отсутствующего выбранного профиля. [Подробности и ограничения 1.5.4](docs/DEFAULT_RESET_1.5.4_RU.md).

Сохранены изменения 1.5.3: cookie namespace для приложения и App Groups, нормализация закэшированного User-Agent при создании NSURLSession/задач и согласование масштаба/разрешения в Instagram UA. [Сравнение InstaVault/WhamInsta](docs/INSTAGRAM_1.5.3_RU.md).

Добавлены контекстные хуки mediaserverd для MobileGestalt, sysctl и системного plist, а также OpenUDID +value, производный от сохранённой идентичности контейнера.

Добавлены хуки Facebook SDK (`_collectPersistentData`) и YouTube (`YTVersionUtils`, размеры экрана и плотность) для выбранной модели. Они устанавливаются только при наличии соответствующих классов и проверенной сигнатуры метода; статус доступен в диагностике.

Историческая ревизия требовала нативной сборки для rootless iOS 15.3. Изменения: расширенная очистка локального Keychain и private data расширений при следующем запуске, сигнатуры securityd из Ghidra, Instagram UA hooks. Проверка на iPhone ещё требуется; точное соответствие Doritos не подтверждено.

Сохранён rootless-запуск установщика из [1.5.2-2](docs/ROOTLESS_STARTUP_1.5.2-2_RU.md). Исправление пустых отчётов служб и полная изоляция на реальном iPhone всё ещё не подтверждены.

Поддержка objc_direct в cfprefsd, containermanagerd и lsd с отдельными обёртками ABI, зависимостью libundirect и диагностикой установки. Сохранены исправления bootstrap, выбора модели и проверки устройства из 1.5.1. **Полная контейнеризация на iPhone пока не подтверждена.** Это исходники для сборки и проверки, не обещание «всё 1:1 с Doritos».

[Изменения objc_direct, диагностика и ограничения 1.5.2](docs/OBJC_DIRECT_1.5.2_RU.md).

[Предыдущие исправления 1.5.1](docs/RESEARCH_AND_FIXES_1.5.1_RU.md).

На Mac с Xcode, Theos и rootless SDK libSandy:

```sh
export THEOS="$HOME/theos"
bash scripts/build-rootless.sh
```

Скрипт запускает тесты, собирает .deb и проверяет наличие основного твика и всех семи daemon-dylib, их архитектуры и фильтры. Результат проверки: packages/package-audit.json. Подготовка окружения: [BUILD_RU.md](BUILD_RU.md).

На iPhone необходима rootless-версия libundirect >= 1.1.5 (зависимость пакета). В 1.5.19 инъекция miOS отключена внутри пакета: не активируй контейнер для рабочего аккаунта и не включай все восемь модулей до проверки причины зависания. Отчёт диагностики не включает cookies, пароли, GPS и содержимое Keychain.

DeviceCheck/App Attest, подписи и штатные проверки Keychain не изменяются. accountsd, media, private ABI и асинхронные маршруты имеют ограничения, перечисленные в отчёте. Перед рабочими аккаунтами необходим тест A → B → A.
