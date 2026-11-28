import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Native cameras on phones/Android emulator; an explicit debug bridge on iOS Simulator.
class CameraScreen extends StatefulWidget {
  final bool captureEnabled;
  const CameraScreen({super.key, this.captureEnabled = false});

  @override
  State<CameraScreen> createState() => _CameraScreenState();
}

class _CameraScreenState extends State<CameraScreen>
    with WidgetsBindingObserver {
  CameraController? _controller;
  HttpClient? _client;
  Uint8List? _frame;
  String? _error;
  bool _loading = true;
  bool _active = true;
  bool _bridge = false;
  bool _capturing = false;
  int _generation = 0;
  Future<void> _work = Future.value();

  bool get _ios => defaultTargetPlatform == TargetPlatform.iOS;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _start();
  }

  bool _current(int generation) =>
      mounted && _active && generation == _generation;

  void _start() {
    final generation = ++_generation;
    _active = true;
    setState(() {
      _loading = true;
      _error = null;
      _frame = null;
    });
    _work = _work.then((_) => _initialize(generation));
  }

  Future<void> _initialize(int generation) async {
    try {
      await _release();
      if (!_current(generation)) return;
      // Both conditions are required. Release builds and physical iPhones never use it.
      const token = String.fromEnvironment('DWELLIO_MAC_CAMERA_TOKEN');
      _bridge = false;
      if (kDebugMode && _ios && token.isNotEmpty) {
        _bridge =
            await const MethodChannel(
              'dwellio/environment',
            ).invokeMethod<bool>('isSimulator') ??
            false;
      }
      if (!_current(generation)) return;
      if (_bridge) {
        _client = HttpClient()..connectionTimeout = const Duration(seconds: 3);
        unawaited(_pollFrames(generation, token));
        return;
      }
      final cameras = await availableCameras().timeout(
        const Duration(seconds: 8),
      );
      if (!_current(generation)) return;
      if (cameras.isEmpty) {
        throw CameraException(
          'NoCamera',
          _ios
              ? 'iOS Simulator has no system camera. Use the Mac camera test launcher or a real iPhone.'
              : 'No camera is available on this device.',
        );
      }
      final camera = cameras.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.back,
        orElse: () => cameras.first,
      );
      final controller = CameraController(
        camera,
        ResolutionPreset.medium,
        enableAudio: false,
      );
      _controller = controller;
      await controller.initialize();
      if (!_current(generation)) {
        await _release();
        return;
      }
      setState(() => _loading = false);
    } catch (error) {
      if (_current(generation)) {
        setState(() {
          _loading = false;
          _error = switch (error) {
            CameraException() =>
              error.description ??
                  'Allow camera access in Settings, then try again.',
            TimeoutException() =>
              'The camera did not respond. Check camera permissions and try again.',
            _ =>
              'Could not start the camera. Close other camera apps and try again.',
          };
        });
      }
    }
  }

  Future<void> _pollFrames(int generation, String token) async {
    const port = int.fromEnvironment(
      'DWELLIO_MAC_CAMERA_PORT',
      defaultValue: 8746,
    );
    final uri = Uri(
      scheme: 'http',
      host: 'localhost',
      port: port,
      path: '/frame.jpg',
    );
    while (_current(generation)) {
      try {
        final request = await _client!.getUrl(uri);
        request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
        final response = await request.close().timeout(
          const Duration(seconds: 6),
        );
        if (response.statusCode != HttpStatus.ok) {
          await response.drain<void>();
          throw HttpException(
            response.statusCode == HttpStatus.unauthorized
                ? 'The Mac camera test session expired. Restart the camera test launcher and reopen the app.'
                : 'Mac camera is not ready. Allow camera access on your Mac, then retry.',
          );
        }
        final data = await consolidateHttpClientResponseBytes(
          response,
        ).timeout(const Duration(seconds: 3));
        if (!_current(generation)) return;
        setState(() {
          _frame = data;
          _loading = false;
          _error = null;
        });
      } catch (error) {
        if (!_current(generation)) return;
        setState(() {
          _loading = false;
          _frame = null;
          _error = error is HttpException
              ? error.message
              : 'The Mac camera test feed is offline. Start the camera test launcher, then retry.';
        });
        return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 120));
    }
  }

  Future<void> _release() async {
    _client?.close(force: true);
    _client = null;
    final controller = _controller;
    _controller = null;
    if (controller != null) {
      try {
        await controller.dispose();
      } on CameraException {
        /* Already closed. */
      }
    }
  }

  void _stop() {
    _active = false;
    ++_generation;
    _client?.close(force: true);
    _work = _work.then((_) => _release());
    if (mounted) {
      setState(() {
        _frame = null;
        _loading = false;
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _stop();
    } else if (state == AppLifecycleState.resumed) {
      _start();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _active = false;
    ++_generation;
    _client?.close(force: true);
    unawaited(_work.then((_) => _release()));
    super.dispose();
  }

  Widget _button(String text, VoidCallback action) => _ios
      ? CupertinoButton.filled(onPressed: action, child: Text(text))
      : FilledButton(onPressed: action, child: Text(text));

  Future<void> _capture() async {
    if (_capturing || _loading || !_active || _error != null) return;
    setState(() => _capturing = true);
    try {
      Uint8List bytes;
      if (_bridge) {
        bytes = Uint8List.fromList(_frame!);
      } else {
        final photo = await _controller!.takePicture();
        bytes = await photo.readAsBytes();
        try {
          await File(photo.path).delete();
        } on FileSystemException {
          /* Native cache cleanup can finish later. */
        }
      }
      if (mounted) Navigator.pop(context, bytes);
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'The photo could not be captured. Please retry.',
        );
      }
    } finally {
      if (mounted) setState(() => _capturing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    Widget preview;
    if (!_active) {
      preview = const Center(child: Text('Camera paused'));
    } else if (_error != null) {
      preview = Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Text(_error!, textAlign: TextAlign.center),
        ),
      );
    } else if (_loading) {
      preview = Center(
        child: _ios
            ? const CupertinoActivityIndicator()
            : const CircularProgressIndicator(),
      );
    } else {
      preview = ColoredBox(
        color: Colors.black,
        child: Center(
          child: Semantics(
            label: 'Live camera preview',
            child: ExcludeSemantics(
              child: _bridge
                  ? Image.memory(
                      _frame!,
                      gaplessPlayback: true,
                      fit: BoxFit.contain,
                    )
                  : CameraPreview(_controller!),
            ),
          ),
        ),
      );
    }
    final body = SafeArea(
      child: Column(
        children: [
          Expanded(child: SizedBox.expand(child: preview)),
          ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height / 2,
            ),
            child: SingleChildScrollView(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _bridge
                          ? 'MacBook camera — simulator test feed'
                          : 'Live camera preview',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 12),
                    if (widget.captureEnabled &&
                        !_loading &&
                        _error == null &&
                        _active) ...[
                      _button(
                        _capturing ? 'Taking photo…' : 'Use room photo',
                        () => unawaited(_capture()),
                      ),
                      const SizedBox(height: 12),
                    ],
                    _button(
                      !_active
                          ? 'Start camera'
                          : _error != null
                          ? 'Retry camera'
                          : 'Stop camera',
                      !_active || _error != null ? _start : _stop,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
    return _ios
        ? CupertinoPageScaffold(
            navigationBar: const CupertinoNavigationBar(middle: Text('Camera')),
            child: body,
          )
        : Scaffold(
            appBar: AppBar(title: const Text('Camera')),
            body: body,
          );
  }
}
