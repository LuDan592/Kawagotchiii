"""只读检测政策回归：位置像素容差、站立眼径及人工嘴唇边界。"""
import importlib.util
import json
from pathlib import Path
import unittest
from unittest.mock import patch

SPEC = importlib.util.spec_from_file_location(
    'hachi_face_check', Path(__file__).resolve().parents[1]/'tools/hachi_face_check.py')
F = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(F)


class FacePolicyTest(unittest.TestCase):
    def measure(self, width=100, **changes):
        features = dict(eye_diameter=.1, eye_gap=.3, eye_height=.2, face_x=0.,
                        blush_0=-.3, blush_1=.1, blush_2=.3, blush_3=.1,
                        highlight_fraction=.15, highlight_l_w=.3, highlight_l_h=.2,
                        highlight_r_w=.3, highlight_r_h=.2, lip_curve=.01,
                        lip_length=.05, mouth_width=.15, arc_count=2.)
        features.update(changes)
        return dict(features=features, geometry=dict(head_width=width, eye_d=10, lip=None),
                    eye_mode='open', expression='closed', outline=[0.]*33, path='hold_01.png')

    def check(self, candidate, reference=None):
        reference = reference or self.measure()
        standing = self.measure()
        limits = {k: .001 for k in reference['features']}
        cfg = dict(thresholds=limits, thresholds_per_clip={}, originals=[reference])
        with patch.object(F, 'extract', side_effect=[reference, candidate, standing]), \
                patch.object(Path, 'read_text', return_value=json.dumps(cfg)):
            return F.check('candidate.png', 'hold_01.png', 'standing.png', 'calibration.json')

    def test_three_percent_boundary_is_inclusive(self):
        self.assertTrue(self.check(self.measure(eye_gap=.33))['passed'])
        self.assertFalse(self.check(self.measure(eye_gap=.3301))['passed'])

    def test_two_pixels_is_wider_for_small_head(self):
        ref = self.measure(width=50)
        self.assertTrue(self.check(self.measure(width=50, eye_height=.24), ref)['passed'])
        self.assertFalse(self.check(self.measure(width=50, eye_height=.2401), ref)['passed'])

    def test_all_position_dimensions_use_current_tolerance(self):
        for key in ('face_x', 'blush_0', 'blush_1', 'blush_2', 'blush_3'):
            with self.subTest(key=key):
                value = self.measure()['features'][key]
                self.assertTrue(self.check(self.measure(**{key: value+.03}))['passed'])
                self.assertFalse(self.check(self.measure(**{key: value+.031}))['passed'])

    def test_eye_diameter_stays_seven_percent(self):
        self.assertTrue(self.check(self.measure(eye_diameter=.107))['passed'])
        self.assertTrue(self.check(self.measure(eye_diameter=.093))['passed'])
        self.assertFalse(self.check(self.measure(eye_diameter=.1071))['passed'])
        self.assertFalse(self.check(self.measure(eye_diameter=.0929))['passed'])

    def test_mouth_and_lip_measurements_do_not_decide_art(self):
        candidate = self.measure(arc_count=0., lip_curve=None, lip_length=None,
                                 mouth_width=.9, highlight_l_w=.9)
        candidate['expression'] = 'open'
        result = self.check(candidate)
        self.assertTrue(result['passed'])
        self.assertIn('短小居中略弯下唇', result['manual_required'])


if __name__ == '__main__':
    unittest.main()
