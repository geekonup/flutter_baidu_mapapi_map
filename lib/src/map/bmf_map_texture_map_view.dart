import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_baidu_mapapi_base/flutter_baidu_mapapi_base.dart' show BMFNativeViewType;
import 'package:flutter_baidu_mapapi_map/src/map/bmf_map_controller.dart';
import 'package:flutter_baidu_mapapi_map/src/map/bmf_map_view.dart';
import 'package:flutter_baidu_mapapi_map/src/models/bmf_map_options.dart';
import 'package:visibility_detector/visibility_detector.dart';

/// textureMapView,android设备独有
///
/// 原生地图在首次进入可见区域时创建，之后滚动离屏不会销毁地图实例。
class BMFTextureMapWidget extends StatefulWidget {
  const BMFTextureMapWidget({
    Key? key,
    required this.onBMFMapCreated,
    this.hitTestBehavior = PlatformViewHitTestBehavior.opaque,
    this.layoutDirection,
    this.mapOptions,
  }) : super(key: key);

  /// 创建mapView回调
  final BMFMapCreatedCallback onBMFMapCreated;

  /// 渗透点击事件，接收范围 opaque > translucent > transparent；
  final PlatformViewHitTestBehavior hitTestBehavior;

  /// 嵌入视图文本方向
  final TextDirection? layoutDirection;

  /// map属性配置
  final BMFMapOptions? mapOptions;
  @override
  _BMFTextureMapWidgetState createState() => _BMFTextureMapWidgetState();
}

class _BMFTextureMapWidgetState extends State<BMFTextureMapWidget> {
  final Key _visibilityKey = UniqueKey();
  late final ValueNotifier<PlatformViewHitTestBehavior> _hitTestBehavior;
  AndroidViewController? _platformController;
  TextDirection? _layoutDirection;
  bool _hasBeenVisible = false;

  final _gestureRecognizers = <Factory<OneSequenceGestureRecognizer>>[
    Factory<OneSequenceGestureRecognizer>(() => EagerGestureRecognizer()),
  ].toSet();

  @override
  void initState() {
    super.initState();
    _hitTestBehavior = ValueNotifier(widget.hitTestBehavior);
  }

  @override
  Widget build(BuildContext context) {
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      // ios没有textureView
      return Text('BMFTextureMapWidget不支持$defaultTargetPlatform');
    } else if (defaultTargetPlatform == TargetPlatform.android) {
      // 首次可见时再创建，并直接合成原生 TextureMapView，避免再经过一层
      // Flutter 平台视图纹理缓冲队列；此后离屏或重建 Widget 都保留同一实例。
      return VisibilityDetector(
        key: _visibilityKey,
        onVisibilityChanged: _hasBeenVisible ? null : _onVisibilityChanged,
        child: _hasBeenVisible
            ? PlatformViewLink(
                viewType: BMFNativeViewType.sTextureMapView,
                // PlatformViewLink caches this surface; notify it when hit testing changes.
                surfaceFactory: (context, controller) => ValueListenableBuilder<PlatformViewHitTestBehavior>(
                  valueListenable: _hitTestBehavior,
                  builder: (context, hitTestBehavior, child) => AndroidViewSurface(
                    controller: controller as AndroidViewController,
                    gestureRecognizers: _gestureRecognizers,
                    hitTestBehavior: hitTestBehavior,
                  ),
                ),
                onCreatePlatformView: (params) {
                  final direction = widget.layoutDirection ?? Directionality.of(context);
                  _layoutDirection = direction;
                  final controller = PlatformViewsService.initExpensiveAndroidView(
                    id: params.id,
                    viewType: BMFNativeViewType.sTextureMapView,
                    layoutDirection: direction,
                    creationParams: widget.mapOptions!.toMap() as dynamic,
                    creationParamsCodec: const StandardMessageCodec(),
                    onFocus: () => params.onFocusChanged(true),
                  );
                  _platformController = controller;
                  controller
                    ..addOnPlatformViewCreatedListener(params.onPlatformViewCreated)
                    ..addOnPlatformViewCreatedListener(_onPlatformCreated)
                    ..create();
                  return controller;
                },
              )
            : const SizedBox.expand(),
      );
    } else {
      return Text('flutter_baidu_mapapi_map插件尚不支持$defaultTargetPlatform');
    }
  }

  @override
  void didChangeDependencies() {
    print('didChangeDependencies');
    super.didChangeDependencies();
    _syncLayoutDirection();
  }

  @override
  void dispose() {
    VisibilityDetectorController.instance.forget(_visibilityKey);
    _hitTestBehavior.dispose();
    // PlatformViewLink owns and disposes the native controller.
    _platformController = null;
    print('implement dispose');
    super.dispose();
  }

  @override
  void didUpdateWidget(BMFTextureMapWidget oldWidget) {
    print('didUpdateWidget');
    super.didUpdateWidget(oldWidget);
    _hitTestBehavior.value = widget.hitTestBehavior;
    _syncLayoutDirection();
  }

  void _syncLayoutDirection() {
    final controller = _platformController;
    if (controller == null) {
      return;
    }
    final direction = widget.layoutDirection ?? Directionality.of(context);
    if (_layoutDirection == direction) {
      return;
    }
    _layoutDirection = direction;
    controller.setLayoutDirection(direction);
  }

  void _onVisibilityChanged(VisibilityInfo info) {
    if (!mounted || _hasBeenVisible || info.visibleFraction <= 0) {
      return;
    }
    setState(() {
      _hasBeenVisible = true;
    });
  }

  void _onPlatformCreated(int id) {
    // ignore: unnecessary_null_comparison
    if (widget.onBMFMapCreated == null) {
      return;
    }
    widget.onBMFMapCreated(new BMFMapController.withId(id));
  }
}
