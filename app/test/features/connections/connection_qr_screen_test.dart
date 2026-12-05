import 'dart:async';

import 'package:amicus/features/auth/auth_providers.dart';
import 'package:amicus/features/connections/connection_qr_repository.dart';
import 'package:amicus/features/connections/connection_qr_screen.dart';
import 'package:amicus/features/connections/connections_repository.dart';
import 'package:amicus/features/feed/feed_repository.dart';
import 'package:amicus/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';

const _code = '0123456789abcdef0123456789abcdef';

class _QrRepository implements ConnectionQrRepository {
  ConnectionQrStatus status = ConnectionQrStatus.pending;
  final redeemedCodes = <String>[];
  int requestFetches = 0;
  Completer<String> redemption = Completer<String>();

  @override
  Future<String> createCode() async => _code;

  @override
  Future<ConnectionQrStatus> getStatus(String code) async => status;

  @override
  Future<String> redeem(String code) {
    redeemedCodes.add(code);
    return redemption.future;
  }
}

class _Camera extends MobileScannerPlatform {
  final captures = StreamController<BarcodeCapture?>.broadcast();
  bool running = false;

  @override
  Stream<BarcodeCapture?> get barcodesStream => captures.stream;
  @override
  Stream<TorchState> get torchStateStream => const Stream.empty();
  @override
  Stream<double> get zoomScaleStateStream => const Stream.empty();

  @override
  Future<MobileScannerViewAttributes> start(StartOptions startOptions) async {
    expect(startOptions.formats, [BarcodeFormat.qrCode]);
    running = true;
    return const MobileScannerViewAttributes(
      cameraDirection: CameraFacing.back,
      currentTorchMode: TorchState.off,
      size: Size(640, 480),
    );
  }

  @override
  Widget buildCameraView() => const SizedBox(width: 640, height: 480);

  @override
  Future<void> stop() async => running = false;

  @override
  Future<void> dispose() async => running = false;

  void detect(String value) => captures.add(
    BarcodeCapture(
      barcodes: [Barcode(rawValue: value, format: BarcodeFormat.qrCode)],
    ),
  );
}

Widget _app(_QrRepository repo, Widget screen) => ProviderScope(
  overrides: [
    connectionQrRepositoryProvider.overrideWithValue(repo),
    connectionRequestsProvider.overrideWith((ref) async {
      repo.requestFetches++;
      return const [];
    }),
    currentUserIdProvider.overrideWithValue('viewer'),
  ],
  child: MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    locale: const Locale('en'),
    supportedLocales: AppLocalizations.supportedLocales,
    home: screen,
  ),
);

void main() {
  testWidgets('the displayed QR disappears after successful redemption', (
    tester,
  ) async {
    final repo = _QrRepository();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(_app(repo, const ShowConnectionQrScreen()));
    await tester.pump();

    final qrFinder = find.byType(QrImageView);
    expect(qrFinder, findsOneWidget);
    final container = ProviderScope.containerOf(tester.element(qrFinder));
    await container.read(connectionRequestsProvider.future);
    expect(repo.requestFetches, 1);

    repo.status = ConnectionQrStatus.connected;
    await tester.pump(const Duration(seconds: 3));
    await tester.pump();

    expect(qrFinder, findsNothing);
    expect(
      find.text('Your new connection is in your Connections list.'),
      findsOneWidget,
    );
    expect(container.read(feedRefreshTickProvider), 1);
    await container.read(connectionRequestsProvider.future);
    expect(repo.requestFetches, 2);
  });

  testWidgets(
    'scanning validates the payload and retries a single redemption',
    (tester) async {
      final previous = MobileScannerPlatform.instance;
      final camera = _Camera();
      MobileScannerPlatform.instance = camera;
      addTearDown(() async {
        MobileScannerPlatform.instance = previous;
        await camera.captures.close();
      });
      final repo = _QrRepository();
      await tester.pumpWidget(_app(repo, const ScanConnectionQrScreen()));
      await tester.pumpAndSettle();

      camera.detect('https://example.com');
      await tester.pumpAndSettle();
      expect(repo.redeemedCodes, isEmpty);

      await tester.tap(find.text('Scan again'));
      await tester.pumpAndSettle();
      camera.detect('$connectionQrPrefix$_code');
      camera.detect('$connectionQrPrefix$_code');
      await tester.pump();
      await tester.pump();
      expect(repo.redeemedCodes, [_code]);
      expect(camera.running, isFalse);

      repo.redemption.completeError(TimeoutException('test timeout'));
      await tester.pumpAndSettle();
      repo.redemption = Completer<String>();
      await tester.tap(find.text('Try again'));
      await tester.pump();
      expect(repo.redeemedCodes, [_code, _code]);
      expect(camera.running, isFalse);

      repo.redemption.complete('Alex');
      await tester.pumpAndSettle();
      expect(find.text("You're now connected with Alex"), findsOneWidget);
    },
  );
}
