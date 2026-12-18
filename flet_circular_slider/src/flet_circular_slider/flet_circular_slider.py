import math
from dataclasses import field
from decimal import Decimal
from typing import Callable, Optional

import flet as ft
from flet.controls.control_event import ControlEventHandler


def _canonical_key(val: float) -> str:
    if not val:
        return "0"
    text = repr(float(val))
    if 1e-6 <= abs(val) < 1e21:
        return format(Decimal(text), "f").removesuffix(".0")
    return text.replace("e-0", "e-")


@ft.control("flet_circular_slider")
class FletCircularSlider(ft.LayoutControl):
    """A circular/radial slider control wrapping sleek_circular_slider Flutter package.

    Use as a duration picker, volume knob, or any value selector with a circular UI.
    """

    # Core values
    min: float = 0
    max: float = 100
    value: float = 50  # synced back automatically when the user finishes a drag
    divisions: Optional[int] = None  # None = continuous, int = snap to N steps (value + display only; knob tracks continuously)

    # Appearance
    size: float = 150
    start_angle: float = 150
    angle_range: float = 240
    counter_clockwise: bool = False
    animation_enabled: bool = True
    anim_duration_multiplier: float = 1.0  # speed multiplier for value change animations

    # Widths
    progress_bar_width: Optional[float] = None  # default: size / 10
    track_width: Optional[float] = None         # default: progress_bar_width / 4
    handler_size: Optional[float] = None         # default: progress_bar_width / 5
    shadow_width: Optional[float] = None         # default: progress_bar_width * 1.4

    # Colors
    track_color: Optional[ft.ColorValue] = None
    dot_color: Optional[ft.ColorValue] = None
    shadow_color: Optional[ft.ColorValue] = None
    hide_shadow: bool = False
    progress_bar_start_color: Optional[ft.ColorValue] = None
    progress_bar_end_color: Optional[ft.ColorValue] = None
    progress_bar_colors: Optional[list[ft.ColorValue]] = None

    # Interaction
    disabled: bool = False

    # Labels
    top_label: Optional[str] = None
    bottom_label: Optional[str] = None
    inner_text: Optional[str] = None
    inner_text_color: Optional[ft.ColorValue] = None
    inner_text_size: Optional[float] = None
    inner_text_font_weight: Optional[str] = None
    inner_text_font_family: Optional[str] = None
    top_label_color: Optional[ft.ColorValue] = None
    top_label_size: Optional[float] = None
    top_label_font_weight: Optional[str] = None
    top_label_font_family: Optional[str] = None
    bottom_label_color: Optional[ft.ColorValue] = None
    bottom_label_size: Optional[float] = None
    bottom_label_font_weight: Optional[str] = None
    bottom_label_font_family: Optional[str] = None
    label_formatter: Optional[Callable[[float], str]] = field(default=None, metadata={"skip": True})
    label_map: Optional[dict[str, str]] = None

    # Throttle
    change_throttle_ms: Optional[int] = None

    # Events
    on_change: Optional[ControlEventHandler["FletCircularSlider"]] = None
    on_change_start: Optional[ControlEventHandler["FletCircularSlider"]] = None
    cache_labels: bool = field(default=False, metadata={"skip": True})
    on_change_cancel: Optional[ControlEventHandler["FletCircularSlider"]] = None
    on_change_end: Optional[ControlEventHandler["FletCircularSlider"]] = None

    _valid_weights = frozenset({
        "w100", "w200", "w300", "w400", "w500", "w600", "w700", "w800", "w900",
        "thin", "extraLight", "light", "normal", "medium", "semiBold", "bold", "extraBold", "black",
    })

    def before_update(self):
        super().before_update()

        # --- Property validation ---
        for name in ("min", "max", "value", "size", "start_angle", "angle_range",
                     "anim_duration_multiplier"):
            value = getattr(self, name)
            if type(value) not in (int, float) or not math.isfinite(value):
                raise ValueError(f"{name} must be finite")
        if not math.isfinite(self.max - self.min) or self.min >= self.max:
            raise ValueError(f"min ({self.min}) must be less than max ({self.max})")
        self.value = max(self.min, min(self.max, self.value))

        if self.divisions is not None and (type(self.divisions) is not int or self.divisions <= 0):
            raise ValueError(f"divisions must be positive, got {self.divisions}")
        if self.divisions:
            step = (self.max - self.min) / self.divisions
            if not step or self.min + step == self.min or self.max - step == self.max:
                raise ValueError("divisions exceed floating-point precision")
        if self.size <= 0:
            raise ValueError(f"size must be positive, got {self.size}")
        if not (0 <= self.start_angle < 360):
            raise ValueError(f"start_angle must be 0-359, got {self.start_angle}")
        if not (1 <= self.angle_range <= 360):
            raise ValueError(f"angle_range must be 1-360, got {self.angle_range}")

        if self.anim_duration_multiplier <= 0:
            raise ValueError(f"anim_duration_multiplier must be positive, got {self.anim_duration_multiplier}")

        for attr in ("progress_bar_width", "track_width", "handler_size", "shadow_width",
                     "inner_text_size", "top_label_size", "bottom_label_size"):
            v = getattr(self, attr)
            if v is not None and (type(v) not in (int, float) or not math.isfinite(v) or v <= 0):
                raise ValueError(f"{attr} must be positive, got {v}")

        if self.change_throttle_ms is not None and (type(self.change_throttle_ms) is not int or self.change_throttle_ms <= 0):
            raise ValueError(f"change_throttle_ms must be positive, got {self.change_throttle_ms}")

        for attr in ("inner_text_font_weight", "top_label_font_weight", "bottom_label_font_weight"):
            v = getattr(self, attr)
            if v is not None and v not in self._valid_weights:
                raise ValueError(f"{attr} must be one of {sorted(self._valid_weights)}, got {v!r}")

        if self.progress_bar_colors is not None and len(self.progress_bar_colors) < 2:
            raise ValueError("progress_bar_colors requires at least 2 colors")

        # --- Label formatter ---
        generated = getattr(self, "_generated_label_map", None)
        if self.label_formatter is None:
            if generated is not None and self.label_map is generated:
                self.label_map = None
            self._generated_label_map = None
        if (self.label_formatter is not None and self.label_map is not None
                and self.label_map is not generated):
            raise ValueError(
                "label_formatter and label_map are mutually exclusive -- "
                "label_formatter generates label_map automatically"
            )
        if self.label_formatter is not None:
            if self.divisions is not None and self.divisions > 0:
                cache_key = (self.min, self.max, self.divisions)
                if (self.cache_labels and getattr(self, "_label_cache_key", None) == cache_key
                        and getattr(self, "_label_cache_fn", None) is self.label_formatter
                        and self.label_map is generated and generated is not None):
                    return
                step = (self.max - self.min) / self.divisions
                labels = {}
                for i in range(self.divisions + 1):
                    val = self.max if i == self.divisions else self.min + i * step
                    key = _canonical_key(val)
                    if key in labels:
                        raise ValueError("divisions produce duplicate labels")
                    try:
                        labels[key] = self.label_formatter(val)
                    except Exception as exc:
                        raise ValueError(
                            f"label_formatter raised {type(exc).__name__} for value {val}: {exc}"
                        ) from exc
                self.label_map = labels
                self._generated_label_map = self.label_map
                self._label_cache_key = cache_key
                self._label_cache_fn = self.label_formatter
            else:
                raise ValueError(
                    "label_formatter requires divisions to be set -- "
                    "it controls how many labels are pre-computed"
                )
