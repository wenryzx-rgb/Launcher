# ElyPrismLauncher 10.0.5 — сборка для Windows 7 SP1 32-bit (x86)

В этой ветке (`win7-port`) исходники ElyPrismLauncher **10.0.5** адаптированы для
сборки под **Windows 7 SP1, 32-бит (x86)** на **Qt 5.15.2** (`win32_msvc2019`).
Ветка Qt 6 (64-bit, Windows 10/11) при этом сохранена: выбор версии Qt
происходит через `-DLauncher_QT_VERSION_MAJOR=5|6`.

> ⚠️ **Важно:** бинарник `.exe` нельзя собрать и запустить в Termux/Android.
> В этом репозитории подготовлены исходники, CMake-пресеты, vcpkg-триплет,
> CI-workflow и скрипт сборки. Готовый `.exe` нужно собрать на Windows-машине
> или в GitHub Actions (workflow `Build Windows 7 32-bit (Qt 5.15)`).

## Что изменено для Windows 7 x86

- **CMake / Qt 5.15:** восстановлена совместимость с Qt 5.15 (контейнеры,
  API, `QtConcurrent::run`, `QLibraryInfo`, `QStyleOptionViewItem`,
  `QJsonValue::toInteger`, `QStringConverter`, `isValid()` у `QFuture` и т.д.).
- **Win7 API level:** для Qt5-сборки под Windows задаются
  `_WIN32_WINNT=0x0601`, `WINVER=0x0601`, `NTDDI_VERSION=0x06010000`.
- **Манифест:** в `program_info/prismlauncher.manifest.in` добавлены
  `supportedOS` для Windows 7, 8 и 8.1 (GUID Win7:
  `{35138b9a-5d96-4fbd-8e2d-a2440225f93a}`).
- **Файловая система:** ReFS block-cloning (`FSCTL_DUPLICATE_EXTENTS_TO_FILE`,
  требует Windows 8+) отключён на Win7 — используется обычное копирование.
- **Консоль:** `ENABLE_VIRTUAL_TERMINAL_PROCESSING` определяется, если его нет
  в старом Windows SDK.
- **32-bit:** `SysInfo::getSupportedJavaArchitecture()` понимает `x86`
  (не только `i386`), а максимальный объём памяти для Java ограничен
  1536 МБ (32-битный процесс не может адресовать 4 ГБ).
- **Установщик NSIS:** для 32-битной сборки используется `vc_redist.x86.exe`.
- **Упаковка Qt 5:** добавлен блок установки runtime-зависимостей и
  `qt.conf`; Qt-плагины и DLL раскладываются `windeployqt.exe`.
- **vcpkg:** добавлен триплет `cmake/vcpkg-triplets/x86-windows-win7.cmake`
  (x86, static library linkage, `_WIN32_WINNT=0x0601`).
- **Пресеты:** `windows_msvc_win7_x86` (configure/build/test) в
  `CMakePresets.json`.

## Требования для сборки на Windows

1. **Windows 10/11 x64** как хост-система (сборка кросс-компиляцией x86).
2. **Visual Studio 2022 Build Tools** с компонентом «MSVC v143 — VS 2022 C++
   x86/x64 build tools» и Windows 10/11 SDK. (ABI совместим с Qt 5.15.2
   `win32_msvc2019`, собранным MSVC 2019 v142.)
3. **CMake ≥ 3.28**, **Ninja**, **Git**.
4. **vcpkg** (`VCPKG_ROOT`), зависимости из `vcpkg.json` ставятся автоматически
   в manifest-режиме (ECM, libqrencode, pkgconf, cmark, libarchive, tomlplusplus,
   zlib).
5. **Qt 5.15.2 для 32-бит MSVC 2019** + модуль **Qt Network Authorization**:
   ```powershell
   pip install aqtinstall
   aqt install-qt windows desktop 5.15.2 win32_msvc2019 -m qtnetworkauth -O C:\Qt
   ```
   Итоговый путь: `C:\Qt\5.15.2\msvc2019` (32-bit!).
6. **JDK 17** (для сборки Java-компонентов лаунчера; `JAVA_HOME` или `java`
   в `PATH`). JDK 21+ не подходит из-за `-source 7` в `libraries/launcher`.

## Сборка

Из PowerShell (или «x64 Native Tools Command Prompt for VS 2022»):

```powershell
$env:VCPKG_ROOT = "C:\vcpkg"
$env:QT_ROOT_DIR = "C:\Qt\5.15.2\msvc2019"
.\scripts\build-win7-x86.ps1 -QtRoot $env:QT_ROOT_DIR
```

Скрипт выполнит configure (`windows_msvc_win7_x86`), сборку в `build\`,
установку в `install\`, `windeployqt`, копирование app-local DLL рантайма
MSVC (`MSVCP140.dll`, `MSVCP140_1.dll`, `VCRUNTIME140.dll` и др.) и UCRT
(чтобы работало на «чистой» Windows 7 SP1 без установленного VC++
Redistributable и KB2999226) и упакует portable-zip в
`ElyPrismLauncher-Windows-MSVC-Win7-x86-Qt5-Portable-Release.zip`.

Либо вручную:

```powershell
cmake --preset windows_msvc_win7_x86 -DCMAKE_PREFIX_PATH="C:\Qt\5.15.2\msvc2019"
cmake --build --preset windows_msvc_win7_x86 --config Release
cmake --install build --config Release --prefix install
# затем windeployqt для install\elyprismlauncher.exe и скрипт упаковки
```

## GitHub Actions

Workflow `.github/workflows/build-win7-x86.yml` запускается вручную
(`workflow_dispatch`) или при пуше в ветки `win7-port` / `win7-*`.
Он собирает портативный zip на `windows-2022` с Qt 5.15.2 `win32_msvc2019`
и выкладывает артефакт `ElyPrismLauncher-Windows-MSVC-Win7-x86-Portable-Qt5`.

## Ограничения и заметки по Windows 7

- Нужна **Windows 7 SP1**. Для сетевых запросов (авторизация Microsoft,
  загрузка ресурсов) желательно установить обновления, включающие TLS 1.2
  (KB3140245 и обновления SChannel), и корневые сертификаты.
- Автообновлятор и 64-битные сборки Java для Win7 недоступны; лаунчер
  подбирает 32-битную Java (`windows-x86`). Установите Java 8/17 x86 или
  используйте встроенную загрузку Java (если для неё есть x86-сборка).
- Ограничение памяти Java в 32-битном режиме — до 1536 МБ на инстанс.
- `ENABLE_LTO` для Win7-пресета отключён; `guard:cf`/CFG не добавлялись.
- **Проверено:** configure и компиляция Qt 5.15 в окружении Termux (Android
  aarch64) — см. примечание ниже. **Не проверено:** реальная сборка MSVC x86,
  запуск `.exe` и работа на Windows 7 SP1 (в Termux нет MSVC/Windows SDK/Qt5
  для Windows). При первой сборке на Windows/CI возможны мелкие ошибки
  компилятора MSVC (особенно в Windows-специфичных файлах), которые надо
  будет поправить по логам.
- Апстримный `qt5removal.diff` (удаление Qt5 в 10.0) восстановлен вручную;
  если какой-то Qt6-only вызов остался в непроверенной ветке кода — его
  поймает компилятор на Windows.

## Проверка Qt5-компиляции (Termux)

В Termux (Android aarch64, clang 21, Qt 5.15.18, JDK 17) выполнялась
проверочная сборка `launcher` с `-DLauncher_QT_VERSION_MAJOR=5`. Она
подтверждает синтаксическую и API-совместимость исходников с Qt 5.15, но не
заменяет сборку MSVC x86 под Windows.
