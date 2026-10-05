# Генерация и сканирование QR (CoreImage, VisionKit, AVFoundation)

## В одном абзаце

Приложение участника каждые 30 секунд **рисует** QR из подписанной строки. Приложение охраны **сканирует** его камерой.

- Рендер — встроенный в CoreImage `CIQRCodeGenerator`.
- Сканирование — сначала VisionKit `DataScannerViewController` (готовый живой сканер Apple с подсветкой). Там, где он не поддерживается или недоступен, — фолбэк на сессию захвата AVFoundation с `AVCaptureMetadataOutput`.

В симуляторе нет камеры, поэтому в приложении охраны есть DEBUG-меню «Simulate scan», которое выдаёт настоящие подписанные payload.

## Как это используется в PoloClub

### Генерация (участник)

`QRCodeGenerator` (`Packages/PoloKit/Sources/PoloSecurity/QRCodeGenerator.swift:7`):

- `CIFilter.qrCodeGenerator()` с `message = Data(string.utf8)` и `correctionLevel = "M"` (восстанавливает ~15% повреждений).
- На выходе крошечное изображение, по пикселю на модуль. Оно увеличивается `CGAffineTransform` на `scale` (10 пикселей на модуль) и превращается в `CGImage` через **переиспользуемый** `CIContext`: создавать его дорого, поэтому генератор держит один.
- В SwiftUI: `Image(cgImage, scale: 1, label:)` + `.interpolation(.none)` + `.resizable()`, чтобы края модулей оставались чёткими (`PoloMember/Presentation/Pass/PassCodeView.swift:14`).
- Белый фон с отступом даёт «тихую зону», нужную QR, в том числе в тёмной теме (`PassCodeView.swift:28`).
- `PassViewModel` подписывает и рисует **один раз на окно и credential**, а результат кэширует вне наблюдения (`PoloMember/Presentation/Pass/PassViewModel.swift:45,134`). Кольцо обратного отсчёта крутит `TimelineView(.periodic(from: .now, by: 1))` (`ReadyPassView.swift:12`).
- Пока QR на экране, яркость поднимается до максимума. Она восстанавливается при исчезновении экрана и уходе в фон (`FullBrightness.swift`). Экран берётся из активной window scene: `UIScreen.main` устарел.

### Сканирование (охрана)

`QRScannerView` (`PoloGuard/Presentation/Gate/Scanner/QRScannerView.swift:8`) выбирает путь:

1. Нет камеры (`AVCaptureDevice.default(for: .video) == nil`, например симулятор) → «Use Simulate scan».
2. Разрешение на камеру — `AVCaptureDevice.authorizationStatus`:
   - `.notDetermined` → `requestAccess` в `.task`;
   - отказ → объяснение и кнопка «Open Settings».
3. Разрешено:
   - `DataScannerViewController.isSupported && isAvailable` → `DataScannerView`;
   - иначе → `CaptureScannerView`.

`DataScannerView` (`Scanner/DataScannerView.swift:6`) — это `UIViewControllerRepresentable`:

- `recognizedDataTypes: [.barcode(symbologies: [.qr])]`, `recognizesMultipleItems: false`, `isHighlightingEnabled: true`;
- `updateUIViewController` запускает и останавливает сканирование по `isActive`: пока на экране результат, сканер на паузе;
- делегат `dataScanner(_:didAdd:allItems:)` берёт `payloadStringValue` первого штрихкода.

`CaptureScannerView` (`Scanner/CaptureScannerView.swift:5`) — фолбэк:

- `UIView` с `layerClass` = `AVCaptureVideoPreviewLayer`;
- `AVCaptureMetadataOutput` с `metadataObjectTypes = [.qr]` и делегатом на main-очереди;
- `startRunning()` блокирует поток, поэтому выполняется на приватной последовательной очереди.

Кроме того:

- `NSCameraUsageDescription` задаётся через настройку сборки `INFOPLIST_KEY_NSCameraUsageDescription`.
- `GateViewModel.handleScan` игнорирует сканы, пока результат на экране или проверяется (`GateViewModel.swift:51`). Это «антидребезг» для сканера, который сообщает один и тот же код много раз.
- Хаптика: `.sensoryFeedback(trigger: viewModel.state)` — `.success` при ALLOW, `.error` при DENY (`GateView.swift:37`).

### DEMO: Simulate scan

`DemoScanGenerator` (`Packages/PoloKit/Sources/PoloMockServer/DemoScanGenerator.swift:9`) строит настоящий подписанный payload на каждый сценарий: valid, guest, screenshot, forgedIssuer, otherDevice, revoked, expired. Охрана прогоняет ровно ту же проверку, что и для скана камерой.

## Решения и компромиссы

- **Сначала VisionKit.** Он берёт на себя камеру, фокус, подсветку и подсказки при минимуме кода. Нужны iOS 16+ и устройство с Neural Engine (A12+). Ещё он может быть недоступен в рантайме (ограничения, камера занята), поэтому проверяются и `isSupported`, и `isAvailable`.
- **Фолбэк на AVFoundation** для неподдерживаемых устройств. Кода больше, зато работает везде, где есть камера.
- **Уровень коррекции M.** H переживает больше повреждений, но делает код плотнее. Payload ~300+ символов (две подписи + claims), а плотный код хуже читается с бликующего экрана. M — баланс.
- **Короткие ключи claims и base64url** держат payload, а значит и версию (размер) QR, минимальными.
- **Никакого рендера QR на каждый кадр.** Подпись и рендер — раз в окно.

## На что наступили

- `DataScannerViewController` сообщает распознанный объект многократно. Без проверки состояния один код дал бы несколько решений и записей в журнал.
- `startRunning()` на main подвешивает UI. Он вынесен на последовательную очередь, а `AVCaptureSession` обёрнут в `@unchecked Sendable` с задокументированным инвариантом.
- В симуляторе нет камеры. Все сценарии сканирования проверены на реальном iPhone XR (iOS 18.7, бесплатная подпись) против одноразовой утилиты на Mac, показывавшей живые коды `DemoScanGenerator`.
- QR на тёмном фоне в тёмной теме не сканируется, поэтому он всегда на белом.

## Вопросы для интервью

1. **Как сгенерировать QR на iOS без зависимостей?**
   `CIFilter.qrCodeGenerator()`:
   - задать `message` (как `Data`) и `correctionLevel`;
   - масштабировать `outputImage` аффинным преобразованием;
   - отрендерить через `CIContext` в `CGImage`;
   - показывать без интерполяции.

2. **Почему увеличенный QR размыт и как это исправить?**
   Фильтр выдаёт пиксель на модуль, и плавное увеличение размывает края. Нужно масштабировать целочисленным преобразованием до растеризации и использовать `.interpolation(.none)` в SwiftUI.

3. **Какие бывают уровни коррекции ошибок QR?**
   L (~7%), M (~15%), Q (~25%), H (~30%) восстанавливаемых кодовых слов. Чем выше уровень, тем плотнее код (больше версия) при том же payload.

4. **`DataScannerViewController` против `AVCaptureMetadataOutput`?**
   DataScanner — высокоуровневый живой сканер с UI и подсветкой, iOS 16+ на поддерживаемых устройствах. AVCapture — низкоуровневый, полный контроль, работает на любом устройстве с камерой, но требует ручного управления сессией и превью.

5. **Чем `isSupported` отличается от `isAvailable`?**
   `isSupported` — про железо и ОС. `isAvailable` — про условия в рантайме: разрешение камеры, ограничения, занятость камеры.

6. **Почему `AVCaptureSession.startRunning()` нужно вызывать вне main?**
   Это блокирующий вызов, он может занимать сотни миллисекунд. Apple рекомендует отдельную последовательную очередь для управления сессией.

7. **Как избежать повторных сканов?**
   Через состояние: принимать payload только в `.scanning` и ставить сканер на паузу, пока показан результат (`isActive`). Снова включать по «Next scan».

8. **Как правильно обрабатывать разрешение на камеру?**
   Проверить `authorizationStatus` и запрашивать только при `.notDetermined`. При отказе или ограничении объяснить, зачем нужна камера, и дать ссылку в Settings. Задать понятный `NSCameraUsageDescription`.

9. **Как тестировать сканирование без камеры?**
   Отделить обработку payload от захвата. `handleScan(_ payload:)` покрыт юнит-тестами на сконструированных payload. DEBUG-генератор даёт настоящие подписанные коды для симулятора. Путь камеры проверяется на реальном устройстве.

10. **Зачем поднимать яркость для QR участника?**
    Сканеры быстрее и надёжнее читают контрастный код. Прежнюю яркость нужно восстанавливать при исчезновении экрана и уходе в фон, чтобы не оставить экран на 100%.

11. **Что ограничивает объём данных в QR и как вы его уменьшили?**
    Версия (размер сетки) × уровень коррекции × режим кодирования (байтовый режим на UTF-8 наименее эффективен). Мы использовали короткие JSON-ключи, base64url без паддинга и компактные подписи Ed25519.
