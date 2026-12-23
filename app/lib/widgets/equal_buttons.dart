import 'dart:math';

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Buttons as wide as each other: side by side if each fits into its share of
/// the width on one line, otherwise below each other, each over the whole
/// width. So no label is ever shortened, whatever the font size and the
/// language are.
class EqualButtons extends MultiChildRenderObjectWidget {
  const EqualButtons({super.key, required super.children, this.gap = 8});

  /// Between two buttons, in either direction.
  final double gap;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderEqualButtons(gap);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderEqualButtons).gap = gap;
}

class _ButtonData extends ContainerBoxParentData<RenderBox> {}

class _RenderEqualButtons extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _ButtonData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _ButtonData> {
  _RenderEqualButtons(this._gap);

  double _gap;
  set gap(double value) {
    if (value == _gap) return;
    _gap = value;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _ButtonData) child.parentData = _ButtonData();
  }

  double get _gaps => _gap * max(0, childCount - 1);

  /// The width of each button, and whether they are side by side.
  ({double width, bool inRow}) _arrange(double maxWidth) {
    if (childCount == 0) return (width: 0, inRow: true);
    final share = (maxWidth - _gaps) / childCount;
    return _widest((child) => child.getMaxIntrinsicWidth(double.infinity)) <=
            share
        ? (width: share, inRow: true)
        : (width: maxWidth, inRow: false);
  }

  double _widest(double Function(RenderBox child) widthOf) =>
      getChildrenAsList().map(widthOf).fold(0, max);

  double _height(double maxWidth) {
    final (:width, :inRow) = _arrange(maxWidth);
    final heights = [
      for (final child in getChildrenAsList())
        child.getMaxIntrinsicHeight(width),
    ];
    return inRow
        ? heights.fold(0, max)
        : heights.fold(_gaps, (sum, height) => sum + height);
  }

  @override
  double computeMinIntrinsicWidth(double height) =>
      _widest((child) => child.getMinIntrinsicWidth(double.infinity));

  @override
  double computeMaxIntrinsicWidth(double height) =>
      _widest((child) => child.getMaxIntrinsicWidth(double.infinity)) *
          childCount +
      _gaps;

  @override
  double computeMinIntrinsicHeight(double width) => _height(width);

  @override
  double computeMaxIntrinsicHeight(double width) => _height(width);

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.constrain(
    Size(constraints.maxWidth, _height(constraints.maxWidth)),
  );

  @override
  void performLayout() {
    final (:width, :inRow) = _arrange(constraints.maxWidth);
    final height = inRow ? _height(constraints.maxWidth) : null;
    var offset = Offset.zero;
    for (final child in getChildrenAsList()) {
      child.layout(
        BoxConstraints.tightFor(width: width, height: height),
        parentUsesSize: true,
      );
      (child.parentData! as _ButtonData).offset = offset;
      offset += inRow
          ? Offset(width + _gap, 0)
          : Offset(0, child.size.height + _gap);
    }
    size = constraints.constrain(
      Size(constraints.maxWidth, height ?? max(0, offset.dy - _gap)),
    );
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);
}
