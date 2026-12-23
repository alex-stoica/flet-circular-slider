import 'dart:async';
import 'dart:convert';

import 'package:flet/flet.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:sleek_circular_slider/sleek_circular_slider.dart';

String _canonicalKey(double val) {
  if (val == 0) return '0';
  final text = val.toString();
  return text.endsWith('.0') ? text.substring(0, text.length - 2) : text;
}

class FletCircularSliderControl extends StatefulWidget {
  final Control control;

  const FletCircularSliderControl({
    super.key,
    required this.control,
  });

  @override
  State<FletCircularSliderControl> createState() => _FletCircularSliderControlState();
}

class _FletCircularSliderControlState extends State<FletCircularSliderControl> {
  Timer? _throttleTimer;
  String? _lastFiredKey;
  String? _pendingKey;
  double? _pendingValue;
  double? _dragInitialValue;
  int? _pointer;
  int _epoch = 0;
  Object? _geometry;
  int _throttleMs = 0;
  List<Object?>? _appearanceValues;
  CircularSliderAppearance? _appearance;

  void _cancelPending() {
    _throttleTimer?.cancel();
    _throttleTimer = null;
    _pendingKey = null;
    _pendingValue = null;
  }

  void _fireChange(double value, String key) {
    if (key == _lastFiredKey) return;
    _lastFiredKey = key;
    widget.control.triggerEvent("change", _canonicalKey(value));
  }

  void _flushPending() {
    _throttleTimer = null;
    if (!mounted) return;
    if (_pendingValue != null && _pendingKey != null) {
      _fireChange(_pendingValue!, _pendingKey!);
      _pendingValue = null;
      _pendingKey = null;
      _throttleTimer = Timer(Duration(milliseconds: _throttleMs), _flushPending);
    }
  }

  void _onChangeThrottled(double snapped, String key, int throttleMs) {
    _throttleMs = throttleMs;
    if (_throttleTimer == null || !_throttleTimer!.isActive) {
      _fireChange(snapped, key);
      _pendingValue = null;
      _pendingKey = null;
      _throttleTimer = Timer(Duration(milliseconds: throttleMs), _flushPending);
    } else {
      _pendingValue = snapped;
      _pendingKey = key;
    }
  }

  @override
  void didUpdateWidget(FletCircularSliderControl oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.control.disabled || oldWidget.control != widget.control) {
      _invalidateGesture(widget.control.disabled ? 'disabled' : 'replaced', oldWidget.control);
    }
  }

  void _cancelEvent(Control control, String reason, double value) {
    control.triggerEvent('change_cancel', jsonEncode({'reason': reason, 'value': value}));
  }

  void _invalidateGesture(String reason, Control control) {
    if (_dragInitialValue != null) {
      final restored = control.getDouble('value', _dragInitialValue)!;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _cancelEvent(control, reason, restored);
      });
    }
    _epoch++;
    _pointer = null;
    _cancelPending();
    _dragInitialValue = null;
  }

  @override
  void dispose() {
    _cancelPending();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    double min = widget.control.getDouble("min", 0)!;
    double max = widget.control.getDouble("max", 100)!;
    double sliderSize = widget.control.getDouble("size", 150)!;
    double startAngle = widget.control.getDouble("start_angle", 150)!;
    double angleRange = widget.control.getDouble("angle_range", 240)!;
    bool counterClockwise = widget.control.getBool("counter_clockwise", false)!;
    final divisions = widget.control.getInt("divisions");
    final geometry = (
      min, max, sliderSize, startAngle, angleRange, counterClockwise, divisions,
    );
    if (_geometry != null && geometry != _geometry) _invalidateGesture('geometry', widget.control);
    _geometry = geometry;
    final epoch = _epoch;
    final initialValue = _dragInitialValue ?? widget.control.getDouble("value", 50)!;
    bool animationEnabled = widget.control.getBool("animation_enabled", true)!;
    double animDurationMultiplier = widget.control.getDouble("anim_duration_multiplier", 1.0)!;

    // Label map (pre-computed by Python label_formatter, sent as native msgpack map)
    Map? labelMapRaw = widget.control.get("label_map");
    Map<String, String>? labelMap;
    if (labelMapRaw != null) {
      labelMap = labelMapRaw.map((k, v) => MapEntry(k.toString(), v.toString()));
    }

    // Track and bar widths
    double progressBarWidth = widget.control.getDouble("progress_bar_width", sliderSize / 10)!;
    double trackWidth = widget.control.getDouble("track_width", progressBarWidth / 4)!;
    double handlerSize = widget.control.getDouble("handler_size", progressBarWidth / 5)!;
    double shadowWidth = widget.control.getDouble("shadow_width", progressBarWidth * 1.4)!;

    // Colors
    Color trackColor = widget.control.getColor("track_color", context) ?? const Color(0xFFDCBEFB);
    Color dotColor = widget.control.getColor("dot_color", context) ?? Colors.white;
    Color shadowColor = widget.control.getColor("shadow_color", context) ?? const Color(0xFF2C57C0);
    bool hideShadow = widget.control.getBool("hide_shadow", false)!;

    // Disabled mode
    bool disabled = widget.control.disabled;

    // Gradient colors for progress bar -- multi-color list takes priority
    List<Color> progressBarColors;
    List? rawBarColors = widget.control.get("progress_bar_colors");
    if (rawBarColors != null && rawBarColors.isNotEmpty) {
      final colors = Control(
        id: widget.control.id,
        type: widget.control.type,
        backend: widget.control.backend,
        properties: {
          for (var i = 0; i < rawBarColors.length; i++)
            '$i': rawBarColors[i].toString(),
        },
      );
      progressBarColors = [
        for (var i = 0; i < rawBarColors.length; i++)
          colors.getColor('$i', context),
      ].whereType<Color>().toList();
      colors.dispose();
      if (progressBarColors.length < 2) {
        progressBarColors = [const Color(0xFF1E003B), const Color(0xFFEC008A), const Color(0xFF6285DA)];
      }
    } else {
      Color? sc = widget.control.getColor("progress_bar_start_color", context);
      Color? ec = widget.control.getColor("progress_bar_end_color", context);
      if (sc != null || ec != null) {
        progressBarColors = [sc ?? ec!, ec ?? sc!];
      } else {
        progressBarColors = [const Color(0xFF1E003B), const Color(0xFFEC008A), const Color(0xFF6285DA)];
      }
    }

    // Info properties
    String? topLabel = widget.control.getString("top_label");
    String? bottomLabel = widget.control.getString("bottom_label");

    // Text styling
    double? innerTextSize = widget.control.getDouble("inner_text_size");
    String? innerTextFontWeight = widget.control.getString("inner_text_font_weight");
    String? innerTextFontFamily = widget.control.getString("inner_text_font_family");
    Color? topLabelColor = widget.control.getColor("top_label_color", context);
    double? topLabelSize = widget.control.getDouble("top_label_size");
    String? topLabelFontWeight = widget.control.getString("top_label_font_weight");
    String? topLabelFontFamily = widget.control.getString("top_label_font_family");
    Color? bottomLabelColor = widget.control.getColor("bottom_label_color", context);
    double? bottomLabelSize = widget.control.getDouble("bottom_label_size");
    String? bottomLabelFontWeight = widget.control.getString("bottom_label_font_weight");
    String? bottomLabelFontFamily = widget.control.getString("bottom_label_font_family");

    // Hoist per-frame values out of closures
    Color innerTextColor = widget.control.getColor("inner_text_color", context) ?? progressBarColors.last;
    String? innerText = widget.control.getString("inner_text");
    int? throttleMs = widget.control.getInt("change_throttle_ms");

    // Local snap function -- replaces instance method, avoids re-reading control properties per frame
    double? step = (divisions != null && divisions > 0) ? (max - min) / divisions : null;

    double snapValue(double value) {
      if (step == null) return value;
      final index = ((value - min) / step).roundToDouble();
      return index == divisions ? max : index * step + min;
    }

    final appearanceValues = <Object?>[
      sliderSize, startAngle, angleRange, counterClockwise, animationEnabled,
      animDurationMultiplier, trackWidth, progressBarWidth, handlerSize,
      shadowWidth, trackColor, dotColor, shadowColor, hideShadow,
      ...progressBarColors,
    ];
    if (!listEquals(_appearanceValues, appearanceValues)) {
      _appearanceValues = appearanceValues;
      _appearance = CircularSliderAppearance(
        size: sliderSize,
        startAngle: startAngle,
        angleRange: angleRange,
        counterClockwise: counterClockwise,
        animationEnabled: animationEnabled,
        animDurationMultiplier: animDurationMultiplier,
        customWidths: CustomSliderWidths(
          trackWidth: trackWidth,
          progressBarWidth: progressBarWidth,
          handlerSize: handlerSize,
          shadowWidth: shadowWidth,
        ),
        customColors: CustomSliderColors(
          trackColor: trackColor,
          progressBarColors: progressBarColors,
          dotColor: dotColor,
          shadowColor: shadowColor,
          hideShadow: hideShadow,
        ),
      );
    }

    Widget myControl = SleekCircularSlider(
      key: ValueKey(epoch),
      min: min,
      max: max,
      initialValue: initialValue.clamp(min, max),
      appearance: _appearance!,
      onChange: disabled ? null : (double value) {
        if (!mounted || epoch != _epoch || _dragInitialValue == null) return;
        double snapped = snapValue(value);
        String key = _canonicalKey(snapped);
        if (throttleMs != null && throttleMs > 0) {
          _onChangeThrottled(snapped, key, throttleMs);
        } else {
          _fireChange(snapped, key);
        }
      },
      onChangeStart: disabled ? null : (double value) {
        if (!mounted || epoch != _epoch) return;
        _cancelPending();
        _dragInitialValue = widget.control.getDouble('value', initialValue)!;
        _lastFiredKey = null;
        widget.control.triggerEvent("change_start", _canonicalKey(snapValue(value)));
      },
      onChangeEnd: disabled ? null : (double value) {
        if (!mounted || epoch != _epoch || _dragInitialValue == null) return;
        double snapped = snapValue(value);
        _cancelPending();
        _fireChange(snapped, _canonicalKey(snapped));
        _dragInitialValue = null;
        // Commit after dragging; ignore backend echoes during the gesture.
        widget.control.updateProperties({"value": snapped});
        widget.control.triggerEvent("change_end", _canonicalKey(snapped));
      },
      innerWidget: (double value) {
        double snapped = snapValue(value);
        String key = _canonicalKey(snapped);

        // Resolve display text -- label_map > inner_text > raw key
        String displayText;
        double defaultFontSize;
        if (labelMap != null) {
          displayText = labelMap.containsKey(key) ? labelMap[key]! : key;
          defaultFontSize = sliderSize / 5;
        } else if (innerText != null) {
          displayText = innerText.replaceAll("{value}", key);
          defaultFontSize = sliderSize / 8;
        } else {
          displayText = key;
          defaultFontSize = sliderSize / 5;
        }

        Text mainText = Text(
          displayText,
          style: TextStyle(
            fontSize: innerTextSize ?? defaultFontSize,
            fontWeight: parseFontWeight(innerTextFontWeight, FontWeight.bold),
            fontFamily: innerTextFontFamily,
            color: innerTextColor,
          ),
        );

        List<Widget> children = [];

        if (topLabel != null && topLabel.isNotEmpty) {
          children.add(Text(
            topLabel,
            style: TextStyle(
              fontSize: topLabelSize ?? 12,
              fontWeight: parseFontWeight(topLabelFontWeight, FontWeight.w600),
              fontFamily: topLabelFontFamily,
              color: topLabelColor ?? Colors.white70,
            ),
          ));
        }

        children.add(mainText);

        if (bottomLabel != null && bottomLabel.isNotEmpty) {
          children.add(Text(
            bottomLabel,
            style: TextStyle(
              fontSize: bottomLabelSize ?? 12,
              fontWeight: parseFontWeight(bottomLabelFontWeight, FontWeight.w600),
              fontFamily: bottomLabelFontFamily,
              color: bottomLabelColor ?? Colors.white70,
            ),
          ));
        }

        return Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: children,
        );
      },
    );

    if (disabled) {
      myControl = Opacity(opacity: 0.5, child: myControl);
    }

    return LayoutControl(
      control: widget.control,
      child: Listener(
        onPointerDown: (event) => _pointer ??= event.pointer,
        onPointerUp: (event) {
          if (event.pointer == _pointer) _pointer = null;
        },
        onPointerCancel: (event) {
          if (event.pointer != _pointer) return;
          _pointer = null;
          final initial = _dragInitialValue;
          if (initial == null) return;
          _cancelPending();
          _dragInitialValue = null;
          final restored = initial;
          if (_lastFiredKey != null) _fireChange(restored, _canonicalKey(restored));
          widget.control.updateProperties({"value": restored});
          _cancelEvent(widget.control, 'pointer', restored);
          setState(() => _epoch++);
        },
        child: RepaintBoundary(child: myControl),
      ),
    );
  }
}
