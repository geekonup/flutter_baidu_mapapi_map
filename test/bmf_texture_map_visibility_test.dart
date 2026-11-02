import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_baidu_mapapi_base/flutter_baidu_mapapi_base.dart' show BMFNativeViewType;
import 'package:flutter_baidu_mapapi_map/flutter_baidu_mapapi_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:visibility_detector/visibility_detector.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _NativePlatformViews platformViews;
  late Duration originalUpdateInterval;

  setUp(() {
    originalUpdateInterval = VisibilityDetectorController.instance.updateInterval;
    VisibilityDetectorController.instance.updateInterval = Duration.zero;
    platformViews = _NativePlatformViews();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform_views, platformViews.handle);
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform_views, null);
    VisibilityDetectorController.instance.updateInterval = originalUpdateInterval;
  });

  testWidgets('creates the native texture map only on first visibility and retains it when scrolled away', (tester) async {
    final scrollController = ScrollController();
    final createdControllers = <BMFMapController>[];
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      scrollController.dispose();
    });

    await tester.pumpWidget(_scrollingPage(scrollController, createdControllers.add));
    await tester.pumpAndSettle();

    expect(tester.getSize(find.byType(BMFTextureMapWidget)), const Size(320, 180));
    expect(platformViews.creates, isEmpty);
    expect(createdControllers, isEmpty);

    scrollController.jumpTo(500);
    await tester.pumpAndSettle();

    final nativeCreation = platformViews.creates.single;
    expect(nativeCreation['viewType'], BMFNativeViewType.sTextureMapView);
    expect(nativeCreation['hybrid'], isTrue);
    expect(createdControllers, hasLength(1));
    expect(find.byType(AndroidView), findsNothing);
    expect(find.byType(PlatformViewLink), findsOneWidget);
    final surface = tester.widget<AndroidViewSurface>(find.byType(AndroidViewSurface));
    expect(surface.controller, isA<ExpensiveAndroidViewController>());
    expect(surface.controller.requiresViewComposition, isTrue);

    for (var i = 0; i < 2; i++) {
      scrollController.jumpTo(0);
      await tester.pumpAndSettle();
      expect(platformViews.disposals, isEmpty);
      scrollController.jumpTo(500);
      await tester.pumpAndSettle();
    }

    expect(platformViews.creates, hasLength(1));
    expect(createdControllers, hasLength(1));

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    expect(platformViews.disposals.single['id'], nativeCreation['id']);
    expect(createdControllers, hasLength(1));
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('creates an initially visible map once and preserves its native view across rebuilds', (tester) async {
    var callbackCount = 0;
    Widget buildPage(int zoomLevel) => _visiblePage(
          BMFTextureMapWidget(
            key: const ValueKey('visible-map'),
            mapOptions: BMFMapOptions(zoomLevel: zoomLevel),
            onBMFMapCreated: (_) => callbackCount++,
          ),
        );
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });

    await tester.pumpWidget(buildPage(15));
    await tester.pumpAndSettle();
    expect(platformViews.creates, hasLength(1));
    expect(platformViews.creates.single['hybrid'], isTrue);
    expect(platformViews.creates.single['viewType'], BMFNativeViewType.sTextureMapView);
    expect(callbackCount, 1);

    await tester.pumpWidget(buildPage(17));
    await tester.pumpAndSettle();
    expect(platformViews.creates, hasLength(1));
    expect(platformViews.disposals, isEmpty);
    expect(callbackCount, 1);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('disposing an offscreen map never creates a native view or runs a pending callback', (tester) async {
    VisibilityDetectorController.instance.updateInterval = const Duration(milliseconds: 200);
    final scrollController = ScrollController();
    var callbackCount = 0;

    await tester.pumpWidget(_scrollingPage(scrollController, (_) => callbackCount++));
    expect(platformViews.creates, isEmpty);

    await tester.pumpWidget(const SizedBox.shrink());
    VisibilityDetectorController.instance.notifyNow();
    await tester.pump(const Duration(milliseconds: 201));

    expect(platformViews.creates, isEmpty);
    expect(platformViews.disposals, isEmpty);
    expect(callbackCount, 0);
    expect(tester.takeException(), isNull);
    scrollController.dispose();
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('updates hit testing and explicit or inherited direction without recreating the map', (tester) async {
    var callbackCount = 0;
    BMFTextureMapWidget map({TextDirection? direction, PlatformViewHitTestBehavior hitTestBehavior = PlatformViewHitTestBehavior.opaque}) => BMFTextureMapWidget(
          key: const ValueKey('updated-map'),
          mapOptions: BMFMapOptions(),
          layoutDirection: direction,
          hitTestBehavior: hitTestBehavior,
          onBMFMapCreated: (_) => callbackCount++,
        );
    Widget page(Widget map, TextDirection direction) => Directionality(
          textDirection: direction,
          child: Align(alignment: Alignment.topLeft, child: SizedBox(width: 320, height: 180, child: map)),
        );
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });

    await tester.pumpWidget(page(map(direction: TextDirection.ltr), TextDirection.ltr));
    await tester.pumpAndSettle();
    final nativeCreation = platformViews.creates.single;
    final controller = tester.widget<AndroidViewSurface>(find.byType(AndroidViewSurface)).controller;
    expect(nativeCreation['direction'], 0);
    expect(platformViews.directions, isEmpty);

    await tester.pumpWidget(page(map(direction: TextDirection.rtl, hitTestBehavior: PlatformViewHitTestBehavior.translucent), TextDirection.ltr));
    await tester.pumpAndSettle();
    expect(platformViews.directions, [
      {'id': nativeCreation['id'], 'direction': 1},
    ]);
    expect(tester.widget<AndroidViewSurface>(find.byType(AndroidViewSurface)).hitTestBehavior, PlatformViewHitTestBehavior.translucent);

    final inheritedMap = map(hitTestBehavior: PlatformViewHitTestBehavior.transparent);
    await tester.pumpWidget(page(inheritedMap, TextDirection.ltr));
    await tester.pumpAndSettle();
    expect(platformViews.directions.last, {'id': nativeCreation['id'], 'direction': 0});
    expect(tester.widget<AndroidViewSurface>(find.byType(AndroidViewSurface)).hitTestBehavior, PlatformViewHitTestBehavior.transparent);

    // Reuse the exact widget so only the inherited Directionality changes.
    await tester.pumpWidget(page(inheritedMap, TextDirection.rtl));
    await tester.pumpAndSettle();
    expect(platformViews.directions.last, {'id': nativeCreation['id'], 'direction': 1});
    expect(platformViews.directions, hasLength(3));
    await tester.pumpWidget(page(inheritedMap, TextDirection.rtl));
    await tester.pumpAndSettle();

    expect(platformViews.directions, hasLength(3));
    expect(tester.widget<AndroidViewSurface>(find.byType(AndroidViewSurface)).controller, same(controller));
    expect(platformViews.creates, hasLength(1));
    expect(callbackCount, 1);
    expect(platformViews.disposals, isEmpty);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    expect(platformViews.disposals, [
      {'id': nativeCreation['id'], 'hybrid': true},
    ]);
    expect(callbackCount, 1);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('separate visible map instances have independent visibility and native view identities', (tester) async {
    var callbackCount = 0;
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });

    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 320,
            height: 360,
            child: Column(
              children: List.generate(
                2,
                (index) => Expanded(
                  child: BMFTextureMapWidget(
                    key: ValueKey(index),
                    mapOptions: BMFMapOptions(),
                    onBMFMapCreated: (_) => callbackCount++,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(platformViews.creates, hasLength(2));
    expect(platformViews.creates.every((creation) => creation['hybrid'] == true && creation['viewType'] == BMFNativeViewType.sTextureMapView), isTrue);
    expect(platformViews.creates.map((creation) => creation['id']).toSet(), hasLength(2));
    expect(callbackCount, 2);
    expect(tester.takeException(), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('preserves the unsupported message on iOS without creating a platform view', (tester) async {
    await tester.pumpWidget(_visiblePage(BMFTextureMapWidget(mapOptions: BMFMapOptions(), onBMFMapCreated: (_) {})));
    await tester.pumpAndSettle();

    expect(find.text('BMFTextureMapWidget不支持TargetPlatform.iOS'), findsOneWidget);
    expect(platformViews.creates, isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
}

Widget _scrollingPage(ScrollController controller, ValueChanged<BMFMapController> onCreated) {
  return Directionality(
    textDirection: TextDirection.ltr,
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: 320,
        height: 300,
        child: SingleChildScrollView(
          controller: controller,
          child: Column(
            children: [
              const SizedBox(height: 600),
              SizedBox(
                height: 180,
                child: BMFTextureMapWidget(mapOptions: BMFMapOptions(), onBMFMapCreated: onCreated),
              ),
              const SizedBox(height: 600),
            ],
          ),
        ),
      ),
    ),
  );
}

Widget _visiblePage(Widget child) => Directionality(
      textDirection: TextDirection.ltr,
      child: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(width: 320, height: 180, child: child),
      ),
    );

class _NativePlatformViews {
  final creates = <Map<Object?, Object?>>[];
  final disposals = <Map<Object?, Object?>>[];
  final directions = <Map<Object?, Object?>>[];

  Future<Object?> handle(MethodCall call) async {
    switch (call.method) {
      case 'create':
        final arguments = Map<Object?, Object?>.from(call.arguments as Map);
        creates.add(arguments);
        return arguments['hybrid'] == true ? null : arguments['id'];
      case 'dispose':
        disposals.add(Map<Object?, Object?>.from(call.arguments as Map));
        return null;
      case 'setDirection':
        directions.add(Map<Object?, Object?>.from(call.arguments as Map));
        return null;
      case 'resize':
        final arguments = call.arguments as Map;
        return {'width': arguments['width'], 'height': arguments['height']};
      default:
        return null;
    }
  }
}
