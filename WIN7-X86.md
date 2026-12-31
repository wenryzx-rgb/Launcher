# ElyPrismLauncher 10.0.5 — Windows 7 SP1 32-bit (x86), Qt 5.15.2

В ветке `win7-port` исходники ElyPrismLauncher **10.0.5** адаптированы для
сборки под **Windows 7 SP1, 32-бит (x86)** на **Qt 5.15.2** (`win32_msvc2019`).
Ветка Qt 6 (64-bit, Windows 10/11) сохранена: версия Qt выбирается через
`-DLauncher_QT_VERSION_MAJOR=5|6`.

## Статус проверки (честно)

- **Сборка:** CI workflow `.github/workflows/build-win7-x86.yml` собирает
  launcher и portable-zip на `windows-2022` (MSVC x86, Qt 5.15.2 x86).
- **Статические проверки:** `scripts/verify-win7-x86.py` в CI проверяет, что
  все `.exe`/`.dll` в пакете — 32-битные x86 (PE32, machine `0x014c`), что
  присутствуют нужные runtime/OpenSSL DLL и отсутствуют Win8+/ANGLE DLL и
  импорты функций, которых нет в Windows 7 SP1, а также ожидаемые экспорты
  OpenSSL 1.1.1.
- **Реальный запуск на Windows 7 SP1:** автор этих изменений не имел доступа
  к Windows 7 / MSVC / Qt5-Windows и **не проверял** `.exe` на настоящей
  Windows 7 SP1. Статические проверки и сборка в CI не заменяют запуск на
  старой ОС. Чек-лист для проверки на реальной машине — в конце документа.

## Что изменено для Windows 7 x86

- **CMake / Qt 5.15:** восстановлена совместимость с Qt 5.15 (контейнеры,
  API, `QtConcurrent::run`, `QLibraryInfo`, `QStyleOptionViewItem`,
  `QJsonValue::toInteger`, `QStringConverter`, `isValid()` у `QFuture` и т.д.).
- **Win7 API level:** для Qt5-сборки под Windows задаются
  `_WIN32_WINNT=0x0601`, `WINVER=0x0601`, `NTDDI_VERSION=0x06010000`.
- **Манифест:** в `program_info/prismlauncher.manifest.in` добавлены
  `supportedOS` для Windows 7, 8 и 8.1 (GUID Win7:
  `{35138b9a-5d96-4fbd-8e2d-a2440225f93a}`), `asInvoker`, Common Controls.
- **Файловая система:** ReFS block-cloning (`FSCTL_DUPLICATE_EXTENTS_TO_FILE`,
  требует Windows 8+) отключён на Win7 — используется обычное копирование.
- **Консоль:** `ENABLE_VIRTUAL_TERMINAL_PROCESSING` определяется, если его нет
  в старом Windows SDK.
- **32-bit:** `SysInfo::getSupportedJavaArchitecture()` понимает `x86`
  (не только `i386`), а максимальный объём памяти для Java ограничен
  1536 МБ (32-битный процесс не может адресовать 4 ГБ).
- **Установщик NSIS:** для 32-битной сборки используется `vc_redist.x86.exe`
  (это только для NSIS-установщика, в portable-пакет он не входит).
- **Упаковка Qt 5:** `windeployqt.exe` раскладывает Qt-плагины и DLL.
  Дополнительно в пакет кладутся app-local CRT/UCRT и OpenSSL 1.1.1 x86.
- **vcpkg:** добавлен триплет `cmake/vcpkg-triplets/x86-windows-win7.cmake`
  (x86, static library linkage, `_WIN32_WINNT=0x0601`).
- **Пресеты:** `windows_msvc_win7_x86` в `CMakePresets.json`.

## OpenSSL 1.1.1 x86 для HTTPS

Qt 5.15.2 `Qt5Network` загружает OpenSSL **динамически** во время работы по
именам `libssl-1_1.dll` и `libcrypto-1_1.dll` и требует OpenSSL **≥ 1.1.1**.
Без этих DLL HTTPS (авторизация, загрузки, проверка обновлений) не работает.

Раньше Qt предоставлял для этого пакет `tools_openssl_x86`, но в онлайн-
репозитории Qt он больше не публикуется (там остался только `tools_opensslv3_x64`
для OpenSSL 3 x64, несовместимый с Qt 5.15.2). Поэтому
`scripts/build-openssl-win7-x86.ps1` (используется и в CI, и локальным
скриптом сборки) собирает **OpenSSL 1.1.1w x86** из официального исходника:

- URL: `https://github.com/openssl/openssl/releases/download/OpenSSL_1_1_1w/openssl-1.1.1w.tar.gz`
- SHA-256: `cf3098950cb4d853ad95c0841f1f9c6d3dc102dccfcacd521d93925208b76ac8`
- конфигурация: `VC-WIN32 no-asm shared no-tests -D_WIN32_WINNT=0x0601 -D_WINVER=0x0601`
- сборка: `nmake build_libs`
- результат: `libssl-1_1.dll`, `libcrypto-1_1.dll` (копируются рядом с
  `elyprismlauncher.exe`), `LICENSE-OpenSSL.txt`.

В CI результат кэшируется (`actions/cache@v4`, ключ зависит от скрипта).

## Что удалено из portable-пакета и почему

- `d3dcompiler_47.dll` — PE-файл уровня Windows 8 (subsystem 6.02), нужен был
  только ANGLE; без ANGLE не требуется.
- `libEGL.dll`, `libGLESv2.dll` (`libGLESv2.dll` импортирует `d3d9.dll`) —
  ANGLE-бэкенд Qt. Launcher статически не импортирует EGL/GLES; `qwindows.dll`
  загружает их только динамически как fallback. Без них Qt использует
  системный `opengl32.dll`, а 3D-превью скинов создаётся только если
  `QOpenGLContext::create()` успешен.
  **Следствие:** для 3D-превью скинов нужен нормальный драйвер GPU с OpenGL
  (2.0+ для шейдеров). На «чистой» Windows 7 с GDI Generic OpenGL 1.1 превью
  может не отрисоваться/закрыться; основная растровая часть UI от OpenGL не
  зависит. Реальное поведение на Win7 не проверялось.
- `opengl32sw.dll` — software OpenGL из Qt, не входит в поставку
  (`--no-opengl-sw`).
- `vc_redist.x86.exe` — установщик VC++ Redistributable, требует установки в
  систему; вместо него в пакете app-local DLL.
- `vccorlib140.dll` — WinRT-компонент CRT, не используется Qt 5.15.2, но
  импортирует WinRT API (`api-ms-win-core-winrt-*`, отсутствующие на Win7).
- Лишние CRT DLL (`concrt140.dll`, `msvcp140_2.dll`, `msvcp140_atomic_wait.dll`,
  `msvcp140_codecvt_ids.dll`, `vcruntime140_threads.dll`) не копируются:
  в пакете оставлены только реально импортируемые `msvcp140.dll`,
  `msvcp140_1.dll`, `vcruntime140.dll` (плюс UCRT `ucrtbase.dll` и
  `api-ms-win-*`). `windeployqt --compiler-runtime` в Qt 5.15 умеет копировать
  только `vc_redist.x86.exe`, поэтому CRT раскладывается вручную из
  `Redist\MSVC\...\x86\Microsoft.VC143.CRT` (предпочитается не-spectre
  каталог).

## Требования для локальной сборки на Windows

1. **Windows 10/11 x64** как хост (кросс-компиляция x86).
2. **Visual Studio 2022 Build Tools** с x86 C++ toolchain и Windows SDK.
   Запускать сборку из **x86 MSVC developer prompt**: «x64_x86 Cross Tools
   Command Prompt for VS 2022» или «x86 Native Tools Command Prompt for VS 2022»
   (в обычном x64 prompt `cl.exe` будет x64, а пресет использует Ninja).
3. **CMake ≥ 3.28**, **Ninja**, **Git**.
4. **vcpkg** (`VCPKG_ROOT`), зависимости из `vcpkg.json` ставятся в manifest
   режиме (ECM, libqrencode, pkgconf, cmark, libarchive, tomlplusplus, zlib).
5. **Qt 5.15.2 win32_msvc2019 + Qt Network Authorization**:
   ```powershell
   pip install aqtinstall
   aqt install-qt windows desktop 5.15.2 win32_msvc2019 -m qtnetworkauth -O C:\Qt
   ```
   Итоговый путь: `C:\Qt\5.15.2\msvc2019` (32-bit!).
6. **JDK 17** (`JAVA_HOME` или `java` в `PATH`; JDK 21+ не подходит из-за
   `-source 7` в `libraries/launcher`).
7. **Strawberry Perl** (`perl.exe`) и `tar.exe` — для сборки OpenSSL.
8. **Python 3** — для `scripts/verify-win7-x86.py`.

## Сборка

Из x86 MSVC prompt PowerShell:

```powershell
$env:VCPKG_ROOT = "C:\vcpkg"
$env:QT_ROOT_DIR = "C:\Qt\5.15.2\msvc2019"
.\scripts\build-win7-x86.ps1 -QtRoot $env:QT_ROOT_DIR
```

Скрипт выполняет configure/build/install (`windows_msvc_win7_x86`), собирает
OpenSSL 1.1.1w x86 (`scripts\build-openssl-win7-x86.ps1`, результат в
`openssl-x86\`), запускает `windeployqt`, удаляет ненужные ANGLE/D3DCompiler/
vc_redist DLL, копирует app-local CRT (`MSVCP140.dll`, `MSVCP140_1.dll`,
`VCRUNTIME140.dll`), UCRT и OpenSSL, собирает `install-portable\`, прогоняет
статическую проверку `scripts/verify-win7-x86.py` и создаёт zip
`ElyPrismLauncher-Windows-MSVC-Win7-x86-Qt5-Portable-Release.zip`.

## GitHub Actions

Workflow `.github/workflows/build-win7-x86.yml` запускается вручную
(`workflow_dispatch`) или при пуше в `win7-port` / `win7-*` (при изменении
исходников, скриптов, workflow, `WIN7-X86.md`). Шаги: сборка MSVC x86 + Qt
5.15.2, сборка/кэш OpenSSL 1.1.1w x86, установка, очистка пакета, app-local
CRT/UCRT/OpenSSL, `verify-win7-x86.py`, упаковка zip и upload артефакта
`ElyPrismLauncher-Windows-MSVC-Win7-x86-Portable-Qt5`.

## Проверка пакета

`python scripts/verify-win7-x86.py <папка_пакета>` проверяет:

- все `.exe`/`.dll` — PE32 x86 (machine `0x014c`);
- нет `d3dcompiler_47.dll`, `libEGL.dll`, `libGLESv2.dll`, `opengl32sw.dll`,
  `vc_redist.x86.exe`;
- есть обязательные файлы: `elyprismlauncher.exe`, `libssl-1_1.dll`,
  `libcrypto-1_1.dll`, CRT/UCRT, `platforms/qwindows.dll`;
- у OpenSSL DLL ожидаемые экспорты (`SSL_CTX_new`, `TLS_client_method`,
  `OPENSSL_init_ssl`; `OPENSSL_init_crypto`, `OpenSSL_version_num`,
  `CRYPTO_malloc`), `libssl-1_1.dll` импортирует `libcrypto-1_1.dll`;
- каждый импорт DLL либо разрешается локальным файлом пакета, либо входит в
  список системных DLL Windows 7 SP1; запрещены WinRT/`combase`/`dcomp`/
  `d3d12`/`d3dcompiler_47`/ANGLE;
- импортируемые функции не входят в список функций Windows 8+/10+ (WaitOnAddress,
  WakeByAddress, SetDefaultDllDirectories, GetSystemTimePreciseAsFileTime,
  GetThreadDescription, RoInitialize, WindowsCreateString, DPI/pointer API,
  GetProcessInformation, CreateFile2, CopyFile2, VirtualAlloc2, D3D12 и т.п.).

**Ограничения статической проверки:** она не запускает бинарник и не может
доказать отсутствие проблем с драйверами, TLS/корневыми сертификатами,
реестром, DEP/ASLR или реальным поведением Qt на Windows 7 SP1. Список
запрещённых функций не является полным перечнем всех API, появившихся после
Windows 7; UCRT-заглушки `api-ms-win-core-*` экспортируют и Win8-функции,
поэтому проверяются только реально импортируемые символы. Динамически
загружаемый `opengl32.dll` не проверяется статически.

## Чек-лист проверки на реальной Windows 7 SP1 x86

1. Распаковать zip **целиком** в папку с путём без проблемных символов (лучше
   `C:\ElyPrism`), не запускать `.exe` из архива.
2. Установить обновления Windows 7 SP1 для TLS 1.2 (KB3140245 и обновления
   SChannel) и актуальные корневые сертификаты; без них сетевые функции могут
   не работать.
3. Установить **32-битную Java 8** (x86) и проверить, что лаунчер её видит.
4. Запустить `elyprismlauncher.exe`: должно открыться главное окно без ошибок
   «не найден DLL»/«точка входа не найдена».
5. Проверить создание инстанса, запуск игры (Minecraft 1.7–1.12.x и т.п.) и
   работу с Java x86.
6. Проверить HTTPS: вход в аккаунт Microsoft/ely.by, загрузку версий/ресурсов
   (OpenSSL DLL должны лежать рядом с `.exe`; при ошибке TLS смотреть
   `qtlogging.ini`/логи в `%APPDATA%`).
7. Открыть управление скинами: если драйвер GPU поддерживает OpenGL 2.0+,
   3D-превью должно работать через `opengl32.dll`; без OpenGL-драйвера
   превью может быть пустым/закрыться — это ожидаемое ограничение после
   удаления ANGLE, но лаунчер должен продолжать работать.
8. Если что-то не работает — приложить точный текст ошибки/лог и версию
   Windows 7 (SP1, x86/x64), драйвер GPU и версию Java.

## Известные ограничения

- Нужна **Windows 7 SP1** (RTM без SP1 не поддерживается).
- 32-битный процесс: максимум памяти Java на инстанс — 1536 МБ; 64-битные
  сборки Java и автообновлятор для Win7 недоступны.
- Для HTTPS нужны TLS 1.2-обновления Windows 7 и актуальные корневые
  сертификаты.
- `ENABLE_LTO` для Win7-пресета отключён; `guard:cf`/CFG не добавлялись.
- Без ANGLE 3D-превью скинов зависит от системного OpenGL-драйвера.
