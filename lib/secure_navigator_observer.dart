import 'package:flutter/widgets.dart';
import 'package:no_screenshot/overlay_mode.dart';

/// Configuration for a single route's protection policy.
class SecureRouteConfig {
  const SecureRouteConfig({
    this.mode = OverlayMode.secure,
    this.blurRadius = 30.0,
    this.color = 0xFF000000,
  });

  final OverlayMode mode;
  final double blurRadius;
  final int color;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SecureRouteConfig &&
          runtimeType == other.runtimeType &&
          mode == other.mode &&
          blurRadius == other.blurRadius &&
          color == other.color;

  @override
  int get hashCode => Object.hash(mode, blurRadius, color);
}

/// A [NavigatorObserver] that applies different protection levels per route.
///
/// ```dart
/// MaterialApp(
///   navigatorObservers: [
///     SecureNavigatorObserver(
///       policies: {
///         '/payment': SecureRouteConfig(mode: OverlayMode.secure),
///         '/profile': SecureRouteConfig(mode: OverlayMode.blur, blurRadius: 50),
///         '/home': SecureRouteConfig(mode: OverlayMode.none),
///       },
///     ),
///   ],
/// )
/// ```
///
/// ## Transition safety
///
/// The native secure flag (`FLAG_SECURE` / overlay) is *window-global*, but
/// policies are per route. Applying the destination policy at the start of a
/// transition would lower protection while the outgoing protected page is still
/// animating out — and therefore still visible to a screen recording, exposing
/// it for the duration of the transition.
///
/// To avoid that, this observer follows one rule: **raise protection
/// immediately, but never lower it while a protected route is still on screen.**
/// Lowering is deferred until the transition settles (the incoming route has
/// finished covering the protected page, or the outgoing protected route has
/// finished animating out).
class SecureNavigatorObserver extends NavigatorObserver {
  SecureNavigatorObserver({
    this.policies = const {},
    this.defaultConfig = const SecureRouteConfig(mode: OverlayMode.none),
  });

  final Map<String, SecureRouteConfig> policies;
  final SecureRouteConfig defaultConfig;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    final topConfig = _configForRoute(route);
    if (_isSecure(topConfig)) {
      // Raising protection is always safe immediately — it covers the incoming
      // page from the first transition frame.
      _apply(topConfig);
      return;
    }
    // Incoming route is unprotected. If the page it is covering is protected,
    // that page stays visible until the entrance transition completes, so keep
    // protection on until then.
    if (_isSecure(_configForRoute(previousRoute))) {
      _applyWhenSettled(route, AnimationStatus.completed, topConfig);
    } else {
      _apply(topConfig);
    }
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    // `previousRoute` is being revealed; `route` is animating out.
    final topConfig = _configForRoute(previousRoute);
    if (_isSecure(topConfig)) {
      _apply(topConfig);
      return;
    }
    // Revealed route is unprotected. If the popping route is protected, it
    // stays visible until its exit transition finishes — defer lowering.
    if (_isSecure(_configForRoute(route))) {
      _applyWhenSettled(route, AnimationStatus.dismissed, topConfig);
    } else {
      _apply(topConfig);
    }
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    final topConfig = _configForRoute(newRoute);
    if (_isSecure(topConfig) || !_isSecure(_configForRoute(oldRoute))) {
      _apply(topConfig);
    } else {
      _applyWhenSettled(newRoute, AnimationStatus.completed, topConfig);
    }
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    // Removals are not animated transitions; re-assert the revealed policy.
    _apply(_configForRoute(previousRoute));
  }

  SecureRouteConfig _configForRoute(Route<dynamic>? route) {
    final name = route?.settings.name;
    return (name != null ? policies[name] : null) ?? defaultConfig;
  }

  bool _isSecure(SecureRouteConfig config) => config.mode != OverlayMode.none;

  void _apply(SecureRouteConfig config) {
    applyOverlayMode(
      config.mode,
      blurRadius: config.blurRadius,
      color: config.color,
    );
  }

  /// Applies [config] once [route]'s transition reaches [settledStatus] — i.e.
  /// once the protected page it is covering/uncovering is no longer visible.
  /// Applies immediately if the route has no transition animation or is already
  /// settled.
  void _applyWhenSettled(
    Route<dynamic>? route,
    AnimationStatus settledStatus,
    SecureRouteConfig config,
  ) {
    final animation = route is TransitionRoute ? route.animation : null;
    if (animation == null || animation.status == settledStatus) {
      _apply(config);
      return;
    }
    void statusListener(AnimationStatus status) {
      if (status == settledStatus) {
        animation.removeStatusListener(statusListener);
        _apply(config);
      }
    }

    animation.addStatusListener(statusListener);
  }
}
