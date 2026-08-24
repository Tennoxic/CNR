import 'dart:async';

import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

class PairingScannerPage extends StatefulWidget {
  const PairingScannerPage({super.key});

  @override
  State<PairingScannerPage> createState() => _PairingScannerPageState();
}

class _PairingScannerPageState extends State<PairingScannerPage>
    with WidgetsBindingObserver {
  final MobileScannerController _controller = MobileScannerController(
    autoStart: false,
  );

  bool _handled = false;
  bool _starting = false;
  String? _detectionError;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // The MobileScanner widget must be attached before its controller starts.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_startScanner());
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
    unawaited(_controller.dispose());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Android emits inactive/resumed while the camera permission dialog is
    // visible. Do not stop a controller that is still waiting for permission.
    if (!_controller.value.hasCameraPermission) return;

    switch (state) {
      case AppLifecycleState.resumed:
        unawaited(_startScanner());
      case AppLifecycleState.detached:
      case AppLifecycleState.hidden:
      case AppLifecycleState.inactive:
      case AppLifecycleState.paused:
        if (_controller.value.isRunning) {
          unawaited(_controller.stop());
        }
    }
  }

  Future<void> _startScanner() async {
    if (!mounted || _starting || _controller.value.isRunning) return;
    setState(() {
      _starting = true;
      _detectionError = null;
    });
    try {
      await _controller.start();
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  void _handleCapture(BarcodeCapture capture) {
    if (_handled) return;
    for (final barcode in capture.barcodes) {
      final raw = barcode.rawValue?.trim();
      if (raw == null || raw.isEmpty) continue;
      _handled = true;
      Navigator.of(context).pop(raw);
      return;
    }
  }

  void _handleDetectionError(Object error, StackTrace stackTrace) {
    if (!mounted) return;
    setState(() => _detectionError = error.toString());
  }

  String? _cameraErrorMessage(MobileScannerState state) {
    final error = state.error;
    if (error == null) return _detectionError;
    if (error.errorCode == MobileScannerErrorCode.permissionDenied) {
      return 'Camera permission is required. Allow camera access for CNR in Android settings, then tap Retry.';
    }
    return error.errorDetails?.message ?? error.errorCode.message;
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<MobileScannerState>(
      valueListenable: _controller,
      builder: (context, scannerState, child) {
        final cameraError = _cameraErrorMessage(scannerState);
        return Scaffold(
          appBar: AppBar(title: const Text('Scan pairing QR')),
          body: Stack(
            fit: StackFit.expand,
            children: [
              MobileScanner(
                controller: _controller,
                onDetect: _handleCapture,
                onDetectError: _handleDetectionError,
              ),
              if (cameraError != null)
                Positioned.fill(
                  child: ColoredBox(
                    color: Colors.black.withValues(alpha: 0.88),
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Card(
                          child: Padding(
                            padding: const EdgeInsets.all(20),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.camera_alt_outlined, size: 48),
                                const SizedBox(height: 16),
                                const Text(
                                  'Camera unavailable',
                                  style: TextStyle(fontSize: 18),
                                  textAlign: TextAlign.center,
                                ),
                                const SizedBox(height: 8),
                                Text(cameraError, textAlign: TextAlign.center),
                                const SizedBox(height: 16),
                                FilledButton.icon(
                                  onPressed: _starting ? null : _startScanner,
                                  icon: _starting
                                      ? const SizedBox.square(
                                          dimension: 18,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                          ),
                                        )
                                      : const Icon(Icons.refresh),
                                  label: const Text('Retry'),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                )
              else ...[
                if (!scannerState.isInitialized || _starting)
                  const Center(child: CircularProgressIndicator()),
                Align(
                  alignment: Alignment.bottomCenter,
                  child: SafeArea(
                    minimum: const EdgeInsets.all(24),
                    child: Card(
                      color: Colors.black.withValues(alpha: 0.72),
                      child: const Padding(
                        padding: EdgeInsets.all(16),
                        child: Text(
                          'Point the camera at the QR shown by the desktop Router.',
                          style: TextStyle(color: Colors.white),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}
