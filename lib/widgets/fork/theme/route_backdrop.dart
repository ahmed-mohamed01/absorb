import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'backdrop.dart';

/// Adds the backdrop to the page that moves with the route. Flutter's own
/// platform builders still supply the transitions, durations and delegates.
class ForkBackdropTransitions extends PageTransitionsTheme {
  ForkBackdropTransitions(PageTransitionsTheme original)
    : super(builders: original.builders);

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    // The app shell already paints its own tab backdrops and uses a solid
    // ground for cover fades, sidebars and bars above those tabs.
    final name = route.settings.name;
    final appRoot =
        route.isFirst && (name == null || name == Navigator.defaultRouteName);
    return super.buildTransitions<T>(
      route,
      context,
      animation,
      secondaryAnimation,
      appRoot || route.fullscreenDialog ? child : _RouteBackdrop(child: child),
    );
  }
}

class _RouteBackdrop extends StatelessWidget {
  const _RouteBackdrop({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final backdrop = forkBackdrop(context);
    final theme = Theme.of(context);
    final ground =
        theme.extension<_RouteGround>() ??
        _RouteGround(theme.scaffoldBackgroundColor, theme.appBarTheme);
    // Keep the route subtree mounted when the user changes theme.
    return DecoratedBox(
      decoration: backdrop ?? const BoxDecoration(),
      child: Theme(
        data: backdrop == null
            ? _solidTheme(theme)
            : theme.copyWith(
                scaffoldBackgroundColor: Colors.transparent,
                appBarTheme: ground.appBar.copyWith(
                  backgroundColor: WidgetStateColor.resolveWith(
                    (states) => states.contains(WidgetState.scrolledUnder)
                        ? ground.color
                        : Colors.transparent,
                  ),
                  surfaceTintColor: Colors.transparent,
                  scrolledUnderElevation: 0,
                  systemOverlayStyle:
                      ground.appBar.systemOverlayStyle ??
                      (theme.brightness == Brightness.dark
                          ? SystemUiOverlayStyle.light
                          : SystemUiOverlayStyle.dark),
                ),
                extensions: [
                  ...theme.extensions.values.where((e) => e is! _RouteGround),
                  ground,
                ],
              ),
        child: child,
      ),
    );
  }
}

// Captured by Flutter with the route theme, including when a sheet moves to
// the root navigator or a pushed page hosts a nested navigator.
class _RouteGround extends ThemeExtension<_RouteGround> {
  const _RouteGround(this.color, this.appBar);

  final Color color;
  final AppBarThemeData appBar;

  @override
  bool operator ==(Object other) =>
      other is _RouteGround && other.color == color && other.appBar == appBar;

  @override
  int get hashCode => Object.hash(color, appBar);

  @override
  _RouteGround copyWith({Color? color, AppBarThemeData? appBar}) =>
      _RouteGround(color ?? this.color, appBar ?? this.appBar);

  @override
  _RouteGround lerp(covariant _RouteGround? other, double t) => other == null
      ? this
      : _RouteGround(
          Color.lerp(color, other.color, t)!,
          AppBarThemeData.lerp(appBar, other.appBar, t),
        );
}

/// Allows a pinned toolbar or a modal to keep its solid ground on a page
/// whose Scaffold lets the route backdrop show through.
Color forkSolidGround(ThemeData theme) =>
    theme.extension<_RouteGround>()?.color ?? theme.scaffoldBackgroundColor;

ThemeData _solidTheme(ThemeData theme) {
  final ground = theme.extension<_RouteGround>();
  if (ground == null) return theme;
  return theme.copyWith(
    scaffoldBackgroundColor: ground.color,
    appBarTheme: ground.appBar,
    extensions: theme.extensions.values.where((e) => e is! _RouteGround),
  );
}

Widget forkWithSolidGround(BuildContext context, WidgetBuilder builder) {
  final theme = Theme.of(context);
  final solid = _solidTheme(theme);
  if (identical(theme, solid)) return builder(context);
  return Theme(
    data: solid,
    child: Builder(builder: builder),
  );
}
