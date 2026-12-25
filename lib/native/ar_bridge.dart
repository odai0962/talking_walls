import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../config/wall_config.dart';

/// الجسر مع كود الـ AR الأصلي (ARCore على أندرويد، ARKit على آيفون).
class ArBridge {
  static const _channel = MethodChannel('talking_walls/ar');
  static const _eventChannel = EventChannel('talking_walls/ar_events');
  static const viewType = 'talking_walls/ar_view';

  /// أحداث: {type: tracking, wall, tracked} / {type: ready, images} /
  /// {type: warning, message} / {type: error, code, message}
  static final Stream<Map<String, dynamic>> events = _eventChannel
      .receiveBroadcastStream()
      .map((e) => Map<String, dynamic>.from(e as Map));

  /// supported / needs_install / unsupported
  static Future<String> checkSupport() async =>
      await _channel.invokeMethod<String>('checkSupport') ?? 'unsupported';

  /// installed / requested / declined / unsupported
  static Future<String> requestInstall() async =>
      await _channel.invokeMethod<String>('requestInstall') ?? 'unsupported';

  static Future<bool> cameraPermission() async =>
      await _channel.invokeMethod<bool>('cameraPermission') ?? false;

  static Future<void> openSettings() => _channel.invokeMethod('openSettings');

  static Future<void> configure(List<WallSpec> walls) =>
      _channel.invokeMethod('configure', {'walls': [for (final w in walls) w.toNative()]});

  static Future<void> restartTracking() => _channel.invokeMethod('restartTracking');

  static Future<void> setFace({
    required String? wall,
    required bool visible,
    required double face,
    required double restore,
    required double mouth,
    required bool thinking,
    bool glance = false,
  }) =>
      _channel.invokeMethod('setFace', {
        'wall': wall,
        'visible': visible,
        'face': face,
        'restore': restore,
        'mouth': mouth,
        'thinking': thinking,
        'glance': glance,
      });
}

/// شاشة الكاميرا الأصلية. اللمس بيمرق لـ Flutter (الأزرار والحركات المخفية).
class ArCameraView extends StatelessWidget {
  const ArCameraView({super.key});

  @override
  Widget build(BuildContext context) {
    if (Platform.isIOS) {
      return const UiKitView(
        viewType: ArBridge.viewType,
        creationParamsCodec: StandardMessageCodec(),
        hitTestBehavior: PlatformViewHitTestBehavior.transparent,
      );
    }
    // أندرويد: Hybrid Composition لأن الكاميرا GLSurfaceView
    return PlatformViewLink(
      viewType: ArBridge.viewType,
      surfaceFactory: (context, controller) => AndroidViewSurface(
        controller: controller as AndroidViewController,
        gestureRecognizers: const <Factory<OneSequenceGestureRecognizer>>{},
        hitTestBehavior: PlatformViewHitTestBehavior.transparent,
      ),
      onCreatePlatformView: (params) {
        return PlatformViewsService.initExpensiveAndroidView(
          id: params.id,
          viewType: ArBridge.viewType,
          layoutDirection: TextDirection.ltr,
          creationParamsCodec: const StandardMessageCodec(),
          onFocus: () => params.onFocusChanged(true),
        )
          ..addOnPlatformViewCreatedListener(params.onPlatformViewCreated)
          ..create();
      },
    );
  }
}
