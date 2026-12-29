import 'dart:async';

import 'package:flutter/material.dart';

import '../../api/jellyfin.dart';
import '../../state/device.dart';
import 'common.dart';

/// The show's seasons as a line of pills: the one showing is filled orange, the one under
/// the remote or mouse lifts and turns white. On TV, resting on a season shows it.
class SeasonPills extends StatefulWidget {
  final List<Item> seasons;
  final Item selected;
  final ValueChanged<Item> onPick;
  const SeasonPills({super.key, required this.seasons, required this.selected, required this.onPick});
  @override
  State<SeasonPills> createState() => _SeasonPillsState();
}

class _SeasonPillsState extends State<SeasonPills> {
  Timer? _rest;
  final _nodes = <String, FocusNode>{};
  final _row = ScrollController();
  bool _inside = false;

  FocusNode _node(Item s) => _nodes[s.id] ??= FocusNode(debugLabel: 'season ${s.name}');

  @override
  void initState() {
    super.initState();
    // Season 12 of 20 is showing: its pill is on screen from the start.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final box = _nodes[widget.selected.id]?.context?.findRenderObject();
      if (mounted && box != null && _row.hasClients) _row.position.ensureVisible(box, alignment: .5);
    });
  }

  @override
  void dispose() {
    _rest?.cancel();
    _row.dispose();
    for (final n in _nodes.values) {
      n.dispose();
    }
    super.dispose();
  }

  /// Coming onto the line from the episodes or the tabs lands on the season showing.
  void _focused(Item s) {
    if (!_inside && s.id != widget.selected.id) {
      _inside = true;
      _nodes[widget.selected.id]?.requestFocus();
      return;
    }
    _inside = true;
    if (!Device.isTv) return;
    _rest?.cancel();
    _rest = Timer(const Duration(milliseconds: 450), () {
      if (mounted && s.id != widget.selected.id) widget.onPick(s);
    });
  }

  @override
  Widget build(BuildContext context) => Focus(
    canRequestFocus: false,
    skipTraversal: true,
    onFocusChange: (v) => v ? null : _inside = false,
    child: SingleChildScrollView(
      controller: _row,
      scrollDirection: Axis.horizontal,
      clipBehavior: Clip.none,
      child: Row(
        children: [
          for (final s in widget.seasons)
            Padding(
              padding: const EdgeInsets.only(right: 10),
              child: Pill(
                focusNode: _node(s),
                label: s.name,
                selected: s.id == widget.selected.id,
                onTap: () => widget.onPick(s),
                onFocus: () => _focused(s),
              ),
            ),
        ],
      ),
    ),
  );
}
