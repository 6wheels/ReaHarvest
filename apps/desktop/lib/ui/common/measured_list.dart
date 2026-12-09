import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// A change of height below it is not reported (rounding).
const _tolerance = 0.01;

/// An item of a [MeasuredList]: its key (unique in the list), its height
/// until it is laid out, and its widget.
typedef MeasuredItem = ({Object key, double estimate, Widget child});

/// Height of one line of a [Text] of [style] in [context].
double lineHeight(BuildContext context, TextStyle style) {
  final painter = TextPainter(
    text: TextSpan(
      text: 'Hg',
      style: DefaultTextStyle.of(context).style.merge(style),
    ),
    textDirection: TextDirection.ltr,
    textScaler: MediaQuery.textScalerOf(context),
  )..layout();
  final height = painter.height;
  painter.dispose();
  return height;
}

/// A lazy list whose scroll extent stays stable: the extent of each item
/// is given to Flutter, its height measured once laid out and kept by key,
/// its [MeasuredItem.estimate] until then. An item that changes height
/// updates its extent, the first visible item kept in place. The heights
/// kept are dropped when the width of the list or the text scale changes.
class MeasuredList extends StatefulWidget {
  const MeasuredList({
    super.key,
    required this.items,
    this.padding = EdgeInsets.zero,
  });

  final List<MeasuredItem> items;
  final EdgeInsets padding;

  @override
  State<MeasuredList> createState() => _MeasuredListState();
}

class _MeasuredListState extends State<MeasuredList> {
  final _controller = ScrollController();

  /// Height of each item laid out, by key.
  final _heights = <Object, double>{};

  /// Heights measured since the last frame, applied after it.
  final _measured = <Object, double>{};

  /// Width and text scale the [_heights] were measured at.
  double? _width;
  TextScaler? _scaler;

  /// Whether the user drags the list ([_onScroll]).
  var _dragging = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  double _extent(MeasuredItem item) => _heights[item.key] ?? item.estimate;

  void _onHeight(Object key, double height) {
    if (_measured.isEmpty) {
      SchedulerBinding.instance.addPostFrameCallback((_) => _apply());
    }
    _measured[key] = height;
  }

  /// Keeps the heights measured.
  void _apply() {
    if (!mounted) return;
    _keepFirstVisible(widget.items, widget.items, () {
      setState(() {
        _heights.addAll(_measured);
        _measured.clear();
      });
    });
  }

  @override
  void didUpdateWidget(MeasuredList oldWidget) {
    super.didUpdateWidget(oldWidget);
    _keepFirstVisible(oldWidget.items, widget.items, () {});
  }

  /// Runs [change] from the items [before] to the items [after], the
  /// first visible item kept in place: the position follows the change of
  /// the items above it.
  void _keepFirstVisible(
    List<MeasuredItem> before,
    List<MeasuredItem> after,
    VoidCallback change,
  ) {
    final position = _controller.hasClients ? _controller.position : null;
    final pixels = position?.pixels ?? 0;
    Object? first;
    var top = widget.padding.top;
    for (final item in before) {
      final extent = _extent(item);
      if (top + extent > pixels) {
        first = item.key;
        break;
      }
      top += extent;
    }
    change();
    if (position == null || first == null) return;
    var now = widget.padding.top;
    for (final item in after) {
      if (item.key == first) {
        if (now != top) _correct(position, pixels + now - top);
        return;
      }
      now += _extent(item);
    }
  }

  /// Moves [position] to [pixels] with no jump on screen. An animation or a
  /// fling would set its own position at the next frame: it is stopped. A
  /// drag goes on, as it moves the list by its own deltas.
  void _correct(ScrollPosition position, double pixels) {
    final animated = position.isScrollingNotifier.value && !_dragging;
    final scheduler = SchedulerBinding.instance;
    final afterFrame =
        scheduler.schedulerPhase == SchedulerPhase.postFrameCallbacks;
    if (animated && afterFrame) _stop();
    position.correctPixels(pixels);
    // In a build or a layout, stopping now would notify the scroll
    // listeners there: stopped once the frame is laid out.
    if (animated && !afterFrame) scheduler.addPostFrameCallback((_) => _stop());
  }

  void _stop() {
    if (!mounted || !_controller.hasClients) return;
    final position = _controller.position;
    position.jumpTo(position.pixels);
  }

  /// Follows whether the user drags the list.
  bool _onScroll(ScrollNotification notification) {
    if (notification.depth != 0) return false;
    switch (notification) {
      case ScrollStartNotification(:final dragDetails):
        _dragging = dragDetails != null;
      case ScrollUpdateNotification(:final dragDetails):
        _dragging = dragDetails != null;
      case ScrollEndNotification():
        _dragging = false;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final items = widget.items;
    final keys = {for (final (i, item) in items.indexed) item.key: i};
    _heights.removeWhere((key, _) => !keys.containsKey(key));
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth != _width || scaler != _scaler) {
          _width = constraints.maxWidth;
          _scaler = scaler;
          _keepFirstVisible(items, items, _heights.clear);
        }
        return NotificationListener<ScrollNotification>(
          onNotification: _onScroll,
          child: ListView.custom(
            controller: _controller,
            padding: widget.padding,
            itemExtentBuilder: (i, _) =>
                i < items.length ? _extent(items[i]) : null,
            childrenDelegate: _Delegate(
              (context, i) {
                final item = items[i];
                return _Measure(
                  key: ValueKey(item.key),
                  onHeight: (height) => _onHeight(item.key, height),
                  child: item.child,
                );
              },
              childCount: items.length,
              findChildIndexCallback: (key) => keys[(key as ValueKey).value],
              extent: items.fold(0, (sum, item) => sum + _extent(item)),
            ),
          ),
        );
      },
    );
  }
}

/// Gives the sum of the extents of the items as the extent of the list, in
/// place of the one Flutter extrapolates from the items laid out.
class _Delegate extends SliverChildBuilderDelegate {
  _Delegate(
    super.builder, {
    required super.childCount,
    required super.findChildIndexCallback,
    required this.extent,
  });

  final double extent;

  @override
  double estimateMaxScrollOffset(
    int firstIndex,
    int lastIndex,
    double leadingScrollOffset,
    double trailingScrollOffset,
  ) => extent;
}

/// Lays out its child at its natural height inside the extent given by the
/// list, and reports that height when it differs from the extent.
class _Measure extends SingleChildRenderObjectWidget {
  const _Measure({super.key, required this.onHeight, required super.child});

  final ValueChanged<double> onHeight;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderMeasure(onHeight);

  @override
  void updateRenderObject(BuildContext context, _RenderMeasure renderObject) =>
      renderObject.onHeight = onHeight;
}

class _RenderMeasure extends RenderProxyBox {
  _RenderMeasure(this.onHeight);

  ValueChanged<double> onHeight;

  @override
  void performLayout() {
    final child = this.child!;
    child.layout(
      BoxConstraints.tightFor(width: constraints.maxWidth),
      parentUsesSize: true,
    );
    size = constraints.biggest;
    final height = child.size.height;
    if ((height - size.height).abs() > _tolerance) {
      onHeight(height);
    }
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    // Until its height is applied, a taller child stays in its extent.
    if (child!.size.height > size.height) {
      context.pushClipRect(
        needsCompositing,
        offset,
        Offset.zero & size,
        super.paint,
      );
    } else {
      super.paint(context, offset);
    }
  }
}
