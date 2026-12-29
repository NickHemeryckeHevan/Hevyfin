import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../state/device.dart';
import 'widgets/common.dart';

/// How the remote moves on a TV: along a line with left/right, between lines with up/down.

/// Arrow-key move that hands focus to the other area (menu ↔ page) when nothing is left
/// in that direction inside the current one.
class EdgeAction extends Action<DirectionalFocusIntent> {
  final TraversalDirection edge;
  final VoidCallback onEdge;

  /// Content area: left/right only move along the current row. Without this, running off
  /// the end of a row jumps sideways to whatever is nearest, often in another row.
  final FocusScopeNode? rowsIn;
  EdgeAction(this.edge, this.onEdge, {this.rowsIn});

  @override
  void invoke(DirectionalFocusIntent intent) {
    final node = primaryFocus;
    if (node == null) return;
    final d = intent.direction;
    final scope = rowsIn;
    if (scope != null && (d == TraversalDirection.left || d == TraversalDirection.right)) {
      if (!rowStep(scope, node, d == TraversalDirection.right) && d == edge) onEdge(); // the first tile: on to the menu
      return; // the last tile: stay put
    }
    if (scope != null && (d == TraversalDirection.up || d == TraversalDirection.down)) {
      lineStep(scope, node, d == TraversalDirection.down);
      return;
    }
    if (!node.focusInDirection(d) && d == edge) onEdge();
  }

  static bool _usable(FocusNode n) => n.canRequestFocus && !n.skipTraversal && n is! FocusScopeNode && n.context != null;

  /// Left/right along the focused item's own line and nowhere else: first in the row it
  /// scrolls in (scrolling on when the next one isn't built yet), then beside that row, then
  /// inside the item (the watched button on an episode). False when the line ends here.
  /// Flutter's own search looks at the whole page instead, and jumps to another line when the
  /// next item is off the side of the screen.
  static bool rowStep(FocusScopeNode scope, FocusNode cur, bool right, {bool again = true}) {
    final ctx = cur.context;
    if (ctx == null) return false;
    final r = cur.rect, route = ModalRoute.of(ctx), row = Scrollable.maybeOf(ctx, axis: Axis.horizontal);
    final own = <FocusNode>[], beside = <FocusNode>[], within = <FocusNode>[];
    for (final n in scope.traversalDescendants) {
      if (identical(n, cur) || !_usable(n) || n.ancestors.contains(cur) && n.rect == r || cur.ancestors.contains(n)) continue;
      if (route != null && ModalRoute.of(n.context!) != route) continue;
      final b = n.rect, c = b.center;
      if (b.isEmpty) continue;
      final sameLine = (c.dy > r.top && c.dy < r.bottom) || (r.center.dy > b.top && r.center.dy < b.bottom);
      if (!sameLine || (right ? c.dx <= r.center.dx : c.dx >= r.center.dx)) continue;
      if (right ? c.dx < r.right : c.dx > r.left) {
        within.add(n);
      } else if (row != null && Scrollable.maybeOf(n.context!, axis: Axis.horizontal) == row) {
        own.add(n);
      } else {
        beside.add(n);
      }
    }
    FocusNode? nearest(List<FocusNode> l) =>
        l.isEmpty ? null : l.reduce((a, b) => (a.rect.center.dx - r.center.dx).abs() <= (b.rect.center.dx - r.center.dx).abs() ? a : b);
    var next = nearest(own);
    if (next == null && row != null && row.position.hasContentDimensions) {
      final at = row.position;
      final to = (at.pixels + (right ? 1 : -1) * at.viewportDimension * .6).clamp(at.minScrollExtent, at.maxScrollExtent);
      if (again && (to - at.pixels).abs() > 1) {
        at.jumpTo(to);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (cur.hasPrimaryFocus && cur.context != null) rowStep(scope, cur, right, again: false);
        });
        return true;
      }
    }
    next ??= nearest(beside) ?? nearest(within);
    if (next == null) return false;
    next.requestFocus();
    // Bring it into view sideways only: the page stays where it is.
    final to = Scrollable.maybeOf(next.context!, axis: Axis.horizontal), box = next.context!.findRenderObject();
    if (to != null && box != null) {
      to.position.ensureVisible(
        box,
        alignment: right ? .9 : .1,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        alignmentPolicy: right ? ScrollPositionAlignmentPolicy.keepVisibleAtEnd : ScrollPositionAlignmentPolicy.keepVisibleAtStart,
      );
    }
    return true;
  }

  /// The page's own vertical scroll: the nearest vertical scrollable that can actually move
  /// (a grid or list inside a page is often fixed and just part of the page).
  static ScrollableState? _pageOf(BuildContext context) {
    var s = Scrollable.maybeOf(context, axis: Axis.vertical);
    while (s != null && s.position.hasContentDimensions && s.position.maxScrollExtent <= 0) {
      final outer = Scrollable.maybeOf(s.context, axis: Axis.vertical);
      if (outer == null) break;
      s = outer;
    }
    return s;
  }

  /// Up/down: the nearest line of things above or below on screen and, in it, the one closest
  /// to straight above or below; brought to the upper part of the screen. Flutter's own search
  /// prefers anything in the same column however far down the page, and stops dead in rows
  /// that are scrolled sideways.
  static void lineStep(FocusScopeNode scope, FocusNode cur, bool down) {
    final area = scope.rect, at = cur.rect;
    final pad = 40.0;
    // Only the page in front: a title opened from Home has Home still underneath.
    final route = cur.context == null ? null : ModalRoute.of(cur.context!);
    final lines = <(FocusNode, Rect)>[];
    for (final n in scope.traversalDescendants) {
      if (identical(n, cur) || !_usable(n)) continue;
      if (n.ancestors.contains(cur) || cur.ancestors.contains(n)) continue;
      if (route != null && ModalRoute.of(n.context!) != route) continue;
      final r = n.rect;
      if (r.isEmpty || r.right < area.left + pad || r.left > area.right - 8) continue; // scrolled away in a row
      if (down ? r.top >= at.center.dy : r.bottom <= at.center.dy) lines.add((n, r));
    }
    final page = cur.context == null ? null : _pageOf(cur.context!)?.position;
    if (lines.isEmpty) {
      // Nothing more to land on: show the rest of the page (or nothing above: stay).
      if (down && page != null) {
        page.animateTo(
          (page.pixels + page.viewportDimension * .6).clamp(0, page.maxScrollExtent),
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOutCubic,
        );
      }
      return;
    }
    final edge = down ? lines.map((l) => l.$2.top).reduce(min) : lines.map((l) => l.$2.bottom).reduce(max);
    // From something page-wide (a banner, text) a row is entered at its start.
    final x = at.width > area.width * .6 ? area.left : at.center.dx;
    final line = lines.where((l) => down ? l.$2.top < edge + 40 : l.$2.bottom > edge - 40).toList()
      ..sort((a, b) => (a.$2.center.dx - x).abs().compareTo((b.$2.center.dx - x).abs()));
    // Straight above or below wins; where a whole line (an episode) and a small button on it
    // both are, the line: the button is reached with left/right.
    final across = line.where((l) => l.$2.left <= x && l.$2.right >= x).toList()..sort((a, b) => b.$2.width.compareTo(a.$2.width));
    if (across.isNotEmpty) line.insert(0, across.first);
    final next = line.first.$1;
    next.requestFocus();
    // Scroll only the page (not the row the item sits in) to bring it up into view.
    final pageState = _pageOf(next.context!), pagePos = pageState?.position;
    final view = pageState?.context.findRenderObject();
    if (pagePos != null && view is RenderBox && view.attached) {
      final r = line.first.$2, vp = pagePos.viewportDimension;
      final onPage = pagePos.pixels + r.top - view.localToGlobal(Offset.zero).dy; // where it sits on the whole page
      // Near the top of the page (a billboard's buttons): show the page from its top.
      final target = onPage + r.height < vp * .8 ? 0.0 : onPage - vp * (r.height > vp * .6 ? .05 : TvRowAnchor.of(next.context!));
      pagePos.animateTo(
        target.clamp(pagePos.minScrollExtent, pagePos.maxScrollExtent),
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
      );
    }
  }
}

/// Something on top of the page (a picker, a question over the video, the episode list): it
/// takes the remote as it opens and keeps it, with the same moves as the pages. Put
/// `autofocus` on what the remote should start on.
class TvArea extends StatefulWidget {
  final Widget child;
  const TvArea({super.key, required this.child});
  @override
  State<TvArea> createState() => _TvAreaState();
}

class _TvAreaState extends State<TvArea> {
  final _scope = FocusScopeNode(debugLabel: 'tv area');

  @override
  void initState() {
    super.initState();
    if (!Device.isTv) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || (_scope.hasFocus && FocusManager.instance.primaryFocus is! FocusScopeNode)) return;
      _scope.requestFocus();
      // Nothing asked for the remote: the first thing there is.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || (_scope.hasFocus && FocusManager.instance.primaryFocus is! FocusScopeNode)) return;
        _scope.traversalDescendants.where(EdgeAction._usable).firstOrNull?.requestFocus();
      });
    });
  }

  @override
  void dispose() {
    _scope.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => !Device.isTv
      ? widget.child
      : Actions(
          actions: {DirectionalFocusIntent: EdgeAction(TraversalDirection.left, () {}, rowsIn: _scope)},
          child: Shortcuts(
            shortcuts: const {
              SingleActivator(LogicalKeyboardKey.arrowDown): DirectionalFocusIntent(TraversalDirection.down, ignoreTextFields: false),
              SingleActivator(LogicalKeyboardKey.arrowUp): DirectionalFocusIntent(TraversalDirection.up, ignoreTextFields: false),
            },
            child: FocusScope(node: _scope, child: widget.child),
          ),
        );
}
