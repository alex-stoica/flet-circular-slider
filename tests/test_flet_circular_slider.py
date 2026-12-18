import pathlib
import runpy
import sys
import unittest
from unittest.mock import Mock, patch

ROOT = pathlib.Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "flet_circular_slider" / "src"))

from flet_circular_slider import FletCircularSlider
from flet_circular_slider.flet_circular_slider import _canonical_key


def build(**kwargs):
    slider = FletCircularSlider(**kwargs)
    slider.before_update()
    return slider


class PrecisionTests(unittest.TestCase):
    def test_exact_endpoint_and_mutable_formatter(self):
        unit = "min"
        slider = build(min=0, max=1, value=0, divisions=49, label_formatter=lambda v: f"{v:g} {unit}")
        self.assertEqual(slider.label_map["1"], "1 min")
        unit = "sec"
        slider.before_update()
        self.assertEqual(slider.label_map["1"], "1 sec")

    def test_tiny_steps_do_not_collide(self):
        slider = build(min=0, max=1e-10, divisions=4, label_formatter=str)
        self.assertEqual(len(slider.label_map), 5)
        self.assertEqual([float(k) for k in slider.label_map], [0, 2.5e-11, 5e-11, 7.5e-11, 1e-10])

    def test_invalid_geometry(self):
        for options in ({"value": float("nan")}, {"size": float("inf")},
                        {"handler_size": True}, {"handler_size": float("nan")}, {"divisions": True},
                        {"divisions": 1.5}, {"min": -1e308, "max": 1e308},
                        {"min": 0.0, "max": 5e-324, "divisions": 2}):
            with self.subTest(options=options), self.assertRaises(ValueError):
                build(**options)


class DemoTests(unittest.TestCase):
    def example_controls(self, filename):
        page = Mock()
        with patch("flet.run", side_effect=lambda main: main(page)):
            runpy.run_path(str(ROOT / "examples" / filename))
        return page.add.call_args.args

    def test_continuous_examples_display_drag_values(self):
        for filename, template in [("basic.py", "Value: {}"), ("advanced.py", "Level: {}%")]:
            with self.subTest(filename=filename), patch("flet.Control.update"):
                slider, status = self.example_controls(filename)
                for value in ("25", "25.5"):
                    slider.on_change(Mock(data=value))
                    self.assertEqual(status.value, template.format(value))

    def test_controllers_forward_fractional_drag_values(self):
        for filename in ("main.py", "live_dashboard.py"):
            with self.subTest(filename=filename), patch("flet.Control.update"):
                _, slider, status, controller_row, *_ = self.example_controls(filename)
                controller = controller_row.controls[0].controls[0]
                slider.on_change(Mock(data="25.5"))
                self.assertEqual(status.value, "Dragged to 25.5")
                controller.on_change(Mock(data="37.125"))
                self.assertEqual(slider.value, 37.125)
                self.assertEqual(status.value, "Controller: 37.125")

    def test_demo_constructs_on_supported_flet(self):
        page = Mock()
        with patch("flet.run", side_effect=lambda main: main(page)):
            runpy.run_path(str(ROOT / "main.py"))
        page.add.assert_called_once()
        sliders = [control for control in page.add.call_args.args
                   if isinstance(control, FletCircularSlider)]
        self.assertEqual(len(sliders), 7)
        for slider in sliders:
            slider.before_update()
            slider.before_update()


class CanonicalKeyTests(unittest.TestCase):
    def test_integer_values_drop_decimal(self):
        self.assertEqual(_canonical_key(50.0), "50")
        self.assertEqual(_canonical_key(0.0), "0")

    def test_fractional_values_trim_trailing_zeros(self):
        self.assertEqual(_canonical_key(2.5), "2.5")
        self.assertEqual(_canonical_key(0.30000000000), "0.3")


class ValidationTests(unittest.TestCase):
    def test_defaults_pass_validation(self):
        build()

    def test_min_must_be_less_than_max(self):
        with self.assertRaisesRegex(ValueError, "min"):
            build(min=10, max=10)

    def test_value_clamped_to_range(self):
        self.assertEqual(build(min=0, max=100, value=250).value, 100)
        self.assertEqual(build(min=0, max=100, value=-5).value, 0)

    def test_rejects_out_of_range_properties(self):
        bad = [
            {"divisions": 0},
            {"size": 0},
            {"start_angle": 360},
            {"angle_range": 0},
            {"angle_range": 361},
            {"anim_duration_multiplier": 0},
            {"change_throttle_ms": 0},
            {"progress_bar_width": -1},
            {"track_width": 0},
            {"handler_size": 0},
            {"shadow_width": 0},
            {"inner_text_size": 0},
        ]
        for kwargs in bad:
            with self.assertRaises(ValueError, msg=str(kwargs)):
                build(**kwargs)

    def test_font_weight_validation(self):
        build(inner_text_font_weight="w300", top_label_font_weight="bold")
        with self.assertRaisesRegex(ValueError, "inner_text_font_weight"):
            build(inner_text_font_weight="heavy")

    def test_progress_bar_colors_needs_at_least_two(self):
        build(progress_bar_colors=["red", "blue"])
        with self.assertRaisesRegex(ValueError, "at least 2"):
            build(progress_bar_colors=["red"])


class LabelFormatterTests(unittest.TestCase):
    def test_repeated_updates_reuse_generated_labels(self):
        calls = []
        def formatter(value):
            calls.append(value)
            return str(value)
        slider = build(min=0, max=10, divisions=2, label_formatter=formatter, cache_labels=True)
        labels = slider.label_map
        slider.value = 5
        slider.before_update()
        self.assertIs(slider.label_map, labels)
        self.assertEqual(len(calls), 3)

    def test_range_and_formatter_changes_refresh_labels(self):
        slider = build(min=0, max=10, divisions=2, label_formatter=lambda v: f"{v:g}m")
        slider.max = 20
        slider.before_update()
        self.assertEqual(slider.label_map, {"0": "0m", "10": "10m", "20": "20m"})
        slider.label_formatter = lambda v: f"{v:g}h"
        slider.before_update()
        self.assertEqual(slider.label_map["20"], "20h")

    def test_identical_refreshes_keep_generated_map(self):
        unit = "min"
        slider = build(min=0, max=10, divisions=2, label_formatter=lambda v: f"{v:g} {unit}")
        slider.before_update()
        slider.before_update()
        unit = "sec"
        slider.before_update()
        self.assertEqual(slider.label_map["5"], "5 sec")

    def test_manual_map_still_conflicts_after_generation(self):
        slider = build(divisions=2, label_formatter=str)
        slider.label_map = {"0": "manual"}
        with self.assertRaisesRegex(ValueError, "mutually exclusive"):
            slider.before_update()

    def test_removing_formatter_clears_generated_labels(self):
        slider = build(divisions=2, label_formatter=str)
        slider.label_formatter = None
        slider.before_update()
        self.assertIsNone(slider.label_map)

    def test_requires_divisions(self):
        with self.assertRaisesRegex(ValueError, "divisions"):
            build(label_formatter=str)

    def test_mutually_exclusive_with_label_map(self):
        with self.assertRaisesRegex(ValueError, "mutually exclusive"):
            build(divisions=2, label_formatter=str, label_map={"0": "zero"})

    def test_builds_label_map_with_canonical_keys(self):
        slider = build(min=0, max=10, divisions=2, label_formatter=lambda v: f"{v:g}u")
        self.assertEqual(slider.label_map, {"0": "0u", "5": "5u", "10": "10u"})

    def test_formatter_errors_are_wrapped(self):
        def boom(_v):
            raise KeyError("missing")

        with self.assertRaisesRegex(ValueError, "label_formatter raised KeyError"):
            build(min=0, max=10, divisions=2, label_formatter=boom)


if __name__ == "__main__":
    unittest.main()
