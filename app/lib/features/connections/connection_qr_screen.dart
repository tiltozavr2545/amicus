import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../l10n/app_localizations.dart';
import '../../shared/refresh_after_await.dart';
import '../../shared/write_ban.dart';
import '../auth/auth_providers.dart';
import '../feed/feed_repository.dart';
import 'connection_qr_repository.dart';
import 'connections_repository.dart';

void _refreshConnections(ProviderContainer container, String? userId) {
  if (container.read(currentUserIdProvider) != userId) return;
  container.invalidate(friendsProvider);
  container.invalidate(connectionRequestsProvider);
  container.read(feedRefreshTickProvider.notifier).bump();
}

class ShowConnectionQrScreen extends ConsumerStatefulWidget {
  const ShowConnectionQrScreen({super.key});

  @override
  ConsumerState<ShowConnectionQrScreen> createState() =>
      _ShowConnectionQrScreenState();
}

class _ShowConnectionQrScreenState
    extends ConsumerState<ShowConnectionQrScreen> {
  late final AppLifecycleListener _lifecycle;
  Timer? _poll;
  String? _code;
  Object? _issueError;
  ConnectionQrStatus _status = ConnectionQrStatus.pending;
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onResume: () => unawaited(_checkStatus()),
      onStateChange: (state) {
        if (state != AppLifecycleState.resumed) _poll?.cancel();
      },
    );
    unawaited(_issueCode());
  }

  @override
  void dispose() {
    _poll?.cancel();
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _issueCode() async {
    setState(() {
      _code = null;
      _issueError = null;
      _status = ConnectionQrStatus.pending;
    });
    try {
      final code = await ref.read(connectionQrRepositoryProvider).createCode();
      if (!mounted) return;
      setState(() => _code = code);
      unawaited(_checkStatus());
    } catch (error) {
      if (mounted) setState(() => _issueError = error);
    }
  }

  bool get _inForeground =>
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;

  Future<void> _checkStatus() async {
    final code = _code;
    if (code == null ||
        _checking ||
        !_inForeground ||
        _status != ConnectionQrStatus.pending) {
      return;
    }
    _poll?.cancel();
    _checking = true;
    final container = refreshAfterAwait(context);
    final userId = ref.read(currentUserIdProvider);
    try {
      final status = await ref
          .read(connectionQrRepositoryProvider)
          .getStatus(code);
      if (status == ConnectionQrStatus.connected) {
        _refreshConnections(container, userId);
      }
      if (mounted) setState(() => _status = status);
    } catch (_) {
      // The next poll can recover a transient network failure.
    } finally {
      _checking = false;
      if (mounted && _inForeground && _status == ConnectionQrStatus.pending) {
        _poll = Timer(const Duration(seconds: 3), _checkStatus);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final code = _code;
    final error = _issueError;
    final bannedUntil = error == null ? null : writeBanUntil(error);
    final Widget body;
    if (error != null) {
      body = _QrMessage(
        icon: Icons.error_outline,
        message: bannedUntil == null
            ? l10n.qrCreateError
            : l10n.writeRestrictedError(bannedUntil),
        action: l10n.qrTryAgainButton,
        onPressed: _issueCode,
      );
    } else if (_status == ConnectionQrStatus.expired) {
      body = _QrMessage(
        icon: Icons.timer_off_outlined,
        message: l10n.qrExpiredMessage,
        action: l10n.qrNewCodeButton,
        onPressed: _issueCode,
      );
    } else if (_status == ConnectionQrStatus.connected) {
      body = _QrMessage(
        icon: Icons.check_circle_outline,
        message: l10n.qrConnectionAddedMessage,
        action: l10n.qrDoneButton,
        onPressed: () => Navigator.pop(context, true),
      );
    } else {
      body = Column(
        children: [
          Text(l10n.qrShowInstructions, textAlign: TextAlign.center),
          const SizedBox(height: 24),
          if (code == null)
            const CircularProgressIndicator()
          else
            ColoredBox(
              color: Colors.white,
              child: QrImageView(
                data: '$connectionQrPrefix$code',
                size: 248,
                padding: const EdgeInsets.all(24),
                semanticsLabel: l10n.qrShowTitle,
              ),
            ),
          if (code != null) ...[
            const SizedBox(height: 16),
            Text(
              l10n.qrValidityMessage,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ],
      );
    }

    return _QrPage(title: l10n.qrShowTitle, child: body);
  }
}

class ScanConnectionQrScreen extends ConsumerStatefulWidget {
  const ScanConnectionQrScreen({super.key});

  @override
  ConsumerState<ScanConnectionQrScreen> createState() =>
      _ScanConnectionQrScreenState();
}

class _ScanConnectionQrScreenState
    extends ConsumerState<ScanConnectionQrScreen> {
  bool _redeeming = false;
  String? _name;
  String? _errorMessage;
  String? _retryCode;

  void _onDetect(BarcodeCapture capture) {
    if (_redeeming || _name != null || _errorMessage != null) return;
    var sawQr = false;
    for (final barcode in capture.barcodes) {
      if (barcode.format != BarcodeFormat.qrCode) continue;
      sawQr = true;
      final code = connectionCodeFromQr(barcode.rawValue);
      if (code != null) {
        unawaited(_redeem(code));
        return;
      }
    }
    if (sawQr) {
      setState(
        () => _errorMessage = AppLocalizations.of(context)!.qrInvalidError,
      );
    }
  }

  Future<void> _redeem(String code) async {
    if (_redeeming) return;
    setState(() {
      _redeeming = true;
      _errorMessage = null;
      _retryCode = null;
    });
    final container = refreshAfterAwait(context);
    final userId = ref.read(currentUserIdProvider);
    try {
      final name = await ref.read(connectionQrRepositoryProvider).redeem(code);
      _refreshConnections(container, userId);
      if (mounted) setState(() => _name = name);
    } catch (error) {
      if (!mounted) return;
      final l10n = AppLocalizations.of(context)!;
      final bannedUntil = writeBanUntil(error);
      final message = switch (error) {
        PostgrestException(code: 'PT404') => l10n.qrUnavailableError,
        PostgrestException(code: 'PT409') => l10n.qrUsedError,
        PostgrestException(code: 'PT422') => l10n.qrOwnError,
        _ when bannedUntil != null => l10n.writeRestrictedError(bannedUntil),
        _ => null,
      };
      setState(() {
        _errorMessage = message ?? l10n.qrRedeemError;
        if (message == null) _retryCode = code;
      });
    } finally {
      if (mounted) setState(() => _redeeming = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final error = _errorMessage;
    final name = _name;
    final retryCode = _retryCode;
    final Widget body;
    if (_redeeming) {
      body = const CircularProgressIndicator();
    } else if (name != null) {
      body = _QrMessage(
        icon: Icons.check_circle_outline,
        message: l10n.nowConnectedWithMessage(name),
        action: l10n.qrDoneButton,
        onPressed: () => Navigator.pop(context),
      );
    } else if (error != null) {
      body = _QrMessage(
        icon: Icons.error_outline,
        message: error,
        action: retryCode == null
            ? l10n.qrScanAgainButton
            : l10n.qrTryAgainButton,
        onPressed: retryCode == null
            ? () => setState(() => _errorMessage = null)
            : () => _redeem(retryCode),
        secondaryAction: retryCode == null
            ? null
            : TextButton(
                onPressed: () => setState(() {
                  _errorMessage = null;
                  _retryCode = null;
                }),
                child: Text(l10n.qrScanAgainButton),
              ),
      );
    } else {
      body = Column(
        children: [
          Text(l10n.qrScanInstructions, textAlign: TextAlign.center),
          const SizedBox(height: 24),
          AspectRatio(
            aspectRatio: 1,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: _ConnectionQrCamera(onDetect: _onDetect),
            ),
          ),
        ],
      );
    }
    return _QrPage(title: l10n.qrScanTitle, child: body);
  }
}

class _ConnectionQrCamera extends StatefulWidget {
  const _ConnectionQrCamera({required this.onDetect});

  final ValueChanged<BarcodeCapture> onDetect;

  @override
  State<_ConnectionQrCamera> createState() => _ConnectionQrCameraState();
}

class _ConnectionQrCameraState extends State<_ConnectionQrCamera> {
  final _controller = MobileScannerController(
    autoStart: false,
    formats: const [BarcodeFormat.qrCode],
  );
  late final AppLifecycleListener _lifecycle;
  Future<void> _operation = Future.value();

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onResume: _start,
      onInactive: () => _schedule(_controller.stop),
    );
    _start();
  }

  // Wait for a pending permission prompt or camera start before stopping or
  // disposing the controller.
  void _schedule(Future<void> Function() action) {
    _operation = _operation.then((_) async {
      try {
        await action();
      } on MobileScannerException {
        // The controller exposes camera failures through the scanner widget.
      }
    });
  }

  void _start() {
    _schedule(() async {
      if (mounted) await _controller.start();
    });
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _schedule(() async {
      try {
        await _controller.stop();
      } finally {
        await _controller.dispose();
      }
    });
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MobileScanner(
      controller: _controller,
      onDetect: widget.onDetect,
      placeholderBuilder: (_) =>
          const Center(child: CircularProgressIndicator()),
      errorBuilder: (context, error) {
        final l10n = AppLocalizations.of(context)!;
        return Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: _QrMessage(
              icon: Icons.no_photography_outlined,
              message:
                  error.errorCode == MobileScannerErrorCode.permissionDenied
                  ? l10n.qrCameraPermissionError
                  : l10n.qrCameraUnavailableError,
              action: l10n.qrTryAgainButton,
              onPressed: _start,
            ),
          ),
        );
      },
    );
  }
}

class _QrPage extends StatelessWidget {
  const _QrPage({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(title)),
    body: SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 340),
            child: child,
          ),
        ),
      ),
    ),
  );
}

class _QrMessage extends StatelessWidget {
  const _QrMessage({
    required this.icon,
    required this.message,
    required this.action,
    required this.onPressed,
    this.secondaryAction,
  });

  final IconData icon;
  final String message;
  final String action;
  final VoidCallback onPressed;
  final Widget? secondaryAction;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(icon, size: 32, color: Theme.of(context).colorScheme.primary),
      const SizedBox(height: 12),
      Semantics(
        liveRegion: true,
        child: Text(message, textAlign: TextAlign.center),
      ),
      const SizedBox(height: 16),
      FilledButton(onPressed: onPressed, child: Text(action)),
      if (secondaryAction != null) secondaryAction!,
    ],
  );
}
